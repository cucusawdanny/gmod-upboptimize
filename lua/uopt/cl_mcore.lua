-- Multicore rendering (client).
--
-- Garry's Mod ships with its multicore renderer switched off (gmod_mcore_test 0, not saved between
-- launches). Switching it on moves material-system work, bone setup and particle simulation off the main
-- thread: the picture is the same, frames come faster, most of all with many models on screen.
--
-- Crash guard: the setting is only applied while it has not been involved in crashes. If the game crashes
-- twice in a row with multicore on (a new crash dump in GarrysMod/crashes after a session that never shut
-- down), it is switched off for good on this PC and the player is told once. A clean session resets the count.

local UOpt = UOpt
local MC = UOpt.MCore or {}
UOpt.MCore = MC

local GUARD_FILE = "uopt/mcore_guard.json"
local STRIKES_TO_DISABLE = 2

local function readGuard()
	local raw = file.Read(GUARD_FILE, "DATA")
	local t = raw and util.JSONToTable(raw) or nil
	return istable(t) and t or {}
end

local function writeGuard(t)
	if not file.IsDir("uopt", "DATA") then file.CreateDir("uopt") end
	file.Write(GUARD_FILE, util.TableToJSON(t))
end

-- newest crash dump time (os.time) written by the game, or nil if none can be seen
local function newestCrash()
	local ok, files = pcall(file.Find, "crashes/gmod_*.mdmp", "BASE_PATH")
	if not ok or not files then return nil end
	local newest
	for _, f in ipairs(files) do
		local y, mo, d, h, mi, s = string.match(f, "^gmod_(%d%d%d%d)(%d%d)(%d%d)_(%d%d)(%d%d)(%d%d)")
		if y then
			local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
			if t and (not newest or t > newest) then newest = t end
		end
	end
	return newest
end

local guard = readGuard()
MC.guard = guard

-- judge the previous session once per game launch (the client Lua state restarts on every map change,
-- and a map change is a clean shutdown, so this runs harmlessly each time)
local function judgePrevious()
	if guard.running and guard.mcore then
		local crash = newestCrash()
		local crashed = crash and guard.since and crash >= guard.since - 5
		if crashed then
			guard.strikes = (guard.strikes or 0) + 1
		end
	elseif guard.clean then
		guard.strikes = 0
	end
	if (guard.strikes or 0) >= STRIKES_TO_DISABLE and not guard.disabled then
		guard.disabled = true
		guard.disabledAt = os.time()
		MC.justDisabled = true
	end
	guard.running, guard.clean = false, false
end
judgePrevious()

MC.weEnabled = MC.weEnabled or false

local function otherAddonSaysOff()
	-- the Quake III NPC pack has its own multicore switch: an explicit "off" there is respected
	local q3 = GetConVar("q3npc_cl_mcore")
	return q3 ~= nil and not q3:GetBool()
end

function MC.Apply(changed)
	local gm = GetConVar("gmod_mcore_test")
	if not gm then return end
	local want = UOpt.On("mcore") and not guard.disabled and not otherAddonSaysOff()
	if want then
		if not gm:GetBool() then
			RunConsoleCommand("gmod_mcore_test", "1")
			MC.weEnabled = true
		end
	elseif changed and gm:GetBool() then
		-- switched off here (or crash guard): turn it off, unless the Quake III pack's own switch asks for it
		local q3 = GetConVar("q3npc_cl_mcore")
		if MC.weEnabled or not (q3 and q3:GetBool()) then
			RunConsoleCommand("gmod_mcore_test", "0")
		end
		MC.weEnabled = false
	end
	guard.running = true
	guard.since = os.time()
	timer.Simple(1, function()
		local cv = GetConVar("gmod_mcore_test")
		guard.mcore = cv and cv:GetBool() or false
		writeGuard(guard)
	end)
end

hook.Add("InitPostEntity", "UOpt_MCore", function()
	timer.Simple(2, MC.Apply)
	if MC.justDisabled then
		timer.Simple(8, function()
			chat.AddText(Color(90, 200, 255), "[Ultimate Optimization] ", color_white,
				"The game crashed twice in a row with multicore rendering on, so it has been switched off on this PC. ",
				"Re-enable it with uopt_mcore_reset in the console.")
		end)
	end
end)

hook.Add("ShutDown", "UOpt_MCoreClean", function()
	guard.running = false
	guard.clean = true
	writeGuard(guard)
end)

UOpt.Watch({ "mcore" }, "MCore", function() if IsValid(LocalPlayer()) then MC.Apply(true) end end)
cvars.AddChangeCallback("q3npc_cl_mcore", function() timer.Simple(0.2, function() MC.Apply(false) end) end, "UOpt_MCoreQ3")

concommand.Add("uopt_mcore_reset", function()
	guard.strikes, guard.disabled = 0, false
	writeGuard(guard)
	MC.Apply()
	UOpt.Print("multicore crash guard reset")
end)

UOpt.AddStatus("mcore", function()
	local gm = GetConVar("gmod_mcore_test")
	local mq = GetConVar("mat_queue_mode")
	return string.format("multicore rendering: gmod_mcore_test %s, mat_queue_mode %s, crash guard %s (%d strike%s)",
		gm and gm:GetString() or "?", mq and mq:GetString() or "?",
		guard.disabled and "DISABLED it" or "ok", guard.strikes or 0, (guard.strikes or 0) == 1 and "" or "s")
end)
