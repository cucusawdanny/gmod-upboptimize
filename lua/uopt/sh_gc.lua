-- Lua garbage collector control (client and server, each Lua state on its own).
--
-- LuaJIT's collector is incremental, but it runs wherever memory happens to be allocated: in the middle of
-- an NPC's think, a draw hook or an effect burst. A burst frame (explosions, gibs, a crowd spawning) pays
-- for all of its garbage in that same frame, and that is where frame-time spikes (bad 1% lows) come from.
--
-- Mode 2, "frame-paced": the collector is held between frames and this module pays the collection debt
-- itself at the end of every frame (client) / tick (server), spreading bursts over the next few frames.
-- The total work matches LuaJIT's own (same step multiplier, same pause between cycles), it is only moved
-- to a quiet point of the frame and smoothed. Safety nets: pacing only starts once the game is running;
-- guard hooks during the frame hand control back to the stock collector if one frame allocates a lot;
-- any other addon calling collectgarbage("stop") / ("restart") is respected; idle time (pause menu, game
-- in the background, empty server) is used to finish collection cycles early.
--
-- Mode 1, "tuned": stock incremental collector, only with tuned pause / step multiplier.

local UOpt = UOpt
local rawgc = UOpt.RawGC or collectgarbage
UOpt.RawGC = rawgc
local SysTime = SysTime
local mmax, mmin, mfloor = math.max, math.min, math.floor

local GC = UOpt.GC or {}
UOpt.GC = GC

-- the engine's own settings, read once per Lua state (setpause/setstepmul return the previous value)
if not GC.origPause then
	GC.origPause = rawgc("setpause", 200)   rawgc("setpause", GC.origPause)
	GC.origStepmul = rawgc("setstepmul", 200) rawgc("setstepmul", GC.origStepmul)
end

-- tuning (KB unless noted)
-- pause = heap growth (in % of the live heap) before the next cycle starts (stock 200: the heap doubles).
-- Measured in game (64-bit, tools/bench.ps1 "gcx", heavy synthetic Lua load and a 30-bot fight):
--   paced 150: worst frame 38 ms / 0.1% low 33 fps (stock 200: 67 ms / 23 fps), average within 3% of stock
--   paced 300: 7% higher average, but the collector's final (atomic) step grows with the garbage left
--              lying around, to ~47 ms: longer occasional hitches. 110: smoothest, but 24% lower average.
-- So more RAM is not free smoothness; 150 is the default on both builds, more headroom is a choice.
-- uopt_*_gcpause: 0 = auto, otherwise the pause in %.
GC.IS64 = (jit and jit.arch == "x64") or false
GC.AUTO_PAUSE = 150
function GC.Pause()
	local cv = UOpt.ConVars.gcpause
	local v = cv and cv:GetInt() or 0
	if v <= 0 then return GC.AUTO_PAUSE end
	return math.Clamp(v, 110, 1000)
end
GC.TUNED_STEPMUL = 200    -- mode 1: collector speed relative to allocation (stock 200)
GC.PAY_FRAC = 0.35        -- mode 2: share of the outstanding debt aimed for each frame (bursts spread over ~6 frames)
GC.PAY_MIN = 96           -- mode 2: debts below this are paid in full
GC.CHUNK = 64             -- mode 2: KB of debt paid per collector step (fine-grained, like the stock per-KB steps)
GC.BUDGET = 0.0008        -- mode 2: seconds of collection per frame at a small debt...
GC.BUDGET_DEBT = 8192     -- ...plus one more BUDGET for every 8 MB still owed...
GC.BUDGET_MAX = 0.006     -- ...up to 6 ms (a heavy burst is caught up over a few frames, never in one)
GC.BUDGET_IDLE = 0.004    -- mode 2: per frame while idle (pause menu, background, empty server)
GC.GUARD = 49152          -- mode 2: 48 MB allocated inside one frame -> stock collector for the rest of it
GC.IDLE_PAY = 2048        -- mode 2: extra work per frame while the game is idle
GC.WARMUP = 4             -- mode 2: seconds after the game starts before pacing begins

GC.stats = GC.stats or {}
local st = GC.stats
function GC.ResetStats()
	st.steps, st.stepTime, st.maxStep, st.maxFrame, st.cycles, st.guards, st.paid, st.since = 0, 0, 0, 0, 0, 0, 0, SysTime()
end
if not st.since then GC.ResetStats() end

local mode = -1           -- applied mode
local pacing = false      -- mode 2 is holding the collector
local warm = GC.warm or false
local extStop = false     -- another addon stopped the collector itself
local last = 0            -- heap size (KB) right after our last step
local debt = 0            -- KB allocated since the collector was due, not yet paid
local waitUntil = 0       -- KB: heap size at which the next cycle is due (stock "pause")
local inCycle = true      -- a collection cycle is under way (unknown at start: assume so)
local idleFn

-- other addons' collectgarbage calls: "stop" / "restart" switch pacing off / on again, a full "collect"
-- re-bases the pause target; everything else passes straight through
local function onExternal(opt)
	if opt == "stop" then
		extStop = true
	elseif opt == "restart" then
		extStop = false
		if pacing then last = rawgc("count") end
	elseif opt == "collect" then
		if pacing then
			last = rawgc("count")
			waitUntil = last * GC.Pause() / 100
			debt = 0
			inCycle = false
			rawgc("stop")
		end
	end
end
if not UOpt.GCWrapped then
	UOpt.GCWrapped = true
	local wrapped = function(opt, arg)
		if opt == "count" then return rawgc(opt, arg) end
		local a, b = rawgc(opt, arg)
		if UOpt.GC and UOpt.GC.OnExternal then UOpt.GC.OnExternal(opt or "collect") end
		return a, b
	end
	collectgarbage = wrapped
end
GC.OnExternal = onExternal

local function hold()
	rawgc("stop")
	last = rawgc("count")
end

local function release()
	if pacing then
		pacing = false
		rawgc("restart")
	end
end

-- end of frame / tick: pay the debt
local function pace()
	if not pacing then
		if mode == 2 and warm and not extStop then
			pacing = true
			inCycle = true
			last = rawgc("count")
			waitUntil = last * GC.Pause() / 100
			debt = 0
			rawgc("stop")
		end
		return
	end
	if extStop then return end

	local now = rawgc("count")
	local grown = now - last
	local idle = idleFn and idleFn()
	-- a cycle is due once the heap passed the pause target; until then nothing is owed (stock behaviour).
	-- Once a cycle runs it is paid for until it finishes (sweeping shrinks the heap below the target).
	if inCycle or now >= waitUntil then
		inCycle = true
		if grown > 0 then debt = debt + grown end
	elseif idle and now > waitUntil * 0.75 then
		inCycle = true
		debt = debt + mmax(grown, 0)
	else
		-- still in the pause between cycles
		rawgc("stop")
		last = now
		return
	end

	local pay
	if debt <= GC.PAY_MIN then
		pay = debt
	else
		pay = mmax(GC.PAY_MIN, debt * GC.PAY_FRAC)
	end
	if idle then pay = mmax(pay, GC.IDLE_PAY) end

	if pay >= 1 then
		-- work in small chunks against a time budget, so one frame never pays for a whole burst. The budget
		-- grows with the outstanding debt (a fight that out-allocates the budget is still caught up within a
		-- few frames) and while the game is idle.
		local budget = GC.BUDGET * (1 + debt / GC.BUDGET_DEBT)
		if idle then budget = mmax(budget, GC.BUDGET_IDLE) end
		if budget > GC.BUDGET_MAX then budget = GC.BUDGET_MAX end
		local t0 = SysTime()
		local paid = 0
		local chunk = GC.CHUNK
		repeat
			local c = pay - paid
			if c > chunk then c = chunk end
			if c < 1 then c = 1 end
			local ts = SysTime()
			local done = rawgc("step", mfloor(c))
			local dt = SysTime() - ts
			if dt > st.maxStep then st.maxStep = dt end
			paid = paid + c
			if done then
				st.cycles = st.cycles + 1
				debt = 0
				paid = 0
				inCycle = false
				waitUntil = rawgc("count") * GC.Pause() / 100
				break
			end
		until paid >= pay or SysTime() - t0 >= budget
		local ft = SysTime() - t0
		st.steps = st.steps + 1
		st.stepTime = st.stepTime + ft
		if ft > st.maxFrame then st.maxFrame = ft end
		st.paid = st.paid + paid
		debt = mmax(0, debt - paid)
	end
	hold()
end

-- during the frame: one frame allocating very much gets the stock collector back until its end
local function guard()
	if pacing and not extStop and rawgc("count") - last > GC.GUARD then
		st.guards = st.guards + 1
		debt = 0
		rawgc("restart")
		last = rawgc("count")
		-- (pace() at the end of the frame stops it again)
	end
end

local PACE_HOOK = CLIENT and "Think" or "Tick"
local GUARD_HOOKS = CLIENT and { "PreRender", "PostRender", "HUDPaint" } or { "Think" }

local appliedPause
function GC.Apply()
	local want = UOpt.Int("gc")
	if want == mode and appliedPause == GC.Pause() then return end
	appliedPause = GC.Pause()
	-- leave the old mode
	release()
	hook.Remove(PACE_HOOK, "UOpt_GCPace")
	for _, h in ipairs(GUARD_HOOKS) do hook.Remove(h, "UOpt_GCGuard") end
	rawgc("setpause", GC.origPause)
	rawgc("setstepmul", GC.origStepmul)

	mode = want
	if mode == 1 then
		rawgc("setpause", GC.Pause())
		rawgc("setstepmul", GC.TUNED_STEPMUL)
	elseif mode == 2 then
		rawgc("setpause", GC.Pause())  -- (used while the stock collector is in charge: warm-up, guards)
		hook.Add(PACE_HOOK, "UOpt_GCPace", pace)
		for _, h in ipairs(GUARD_HOOKS) do hook.Add(h, "UOpt_GCGuard", guard) end
	end
	GC.ResetStats()
	UOpt.DPrint("garbage collector mode %d", mode)
end

function GC.Mode() return mode end
function GC.Pacing() return pacing end
function GC.Debt() return debt end

-- idle: the pause menu or a background window (client), nobody connected (server)
if CLIENT then
	idleFn = function() return gui.IsGameUIVisible() or not system.HasFocus() end
else
	idleFn = function() return player.GetCount() == 0 end
end

hook.Add("InitPostEntity", "UOpt_GCWarm", function()
	timer.Simple(GC.WARMUP, function() warm = true GC.warm = true end)
end)
hook.Add("ShutDown", "UOpt_GCShutDown", function() release() end)

UOpt.Watch({ "gc", "gcpause" }, "GC", GC.Apply)
-- (a Lua refresh of this file keeps the warm state; a fresh state applies once the convars exist)
mode = -1
GC.Apply()

UOpt.AddStatus("gc", function()
	local names = { [0] = "engine default", [1] = "tuned", [2] = "frame-paced" }
	local s = st
	local secs = mmax(0.001, SysTime() - s.since)
	return string.format("garbage collector: %s%s, pause %d%%, heap %.1f MB, %d cycles, %.2f ms/s collecting, longest frame share %.2f ms (longest single step %.2f ms), %d guard hand-overs",
		names[mode] or tostring(mode), (mode == 2 and not pacing) and " (waiting for warm-up)" or "", mode == 0 and GC.origPause or GC.Pause(),
		rawgc("count") / 1024, s.cycles, s.stepTime * 1000 / secs, (s.maxFrame or 0) * 1000, s.maxStep * 1000, s.guards)
end)
