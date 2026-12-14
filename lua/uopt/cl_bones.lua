-- Threaded bone setup (client).
--
-- cl_threaded_bone_setup 1 computes the bones of animated models (NPCs, players, ragdolls) in parallel on worker
-- threads instead of one by one on the main thread. Measured in a 25 vs 25 NPC fight: +29% average fps,
-- +21% 1% low (2026-11-13). The engine ships it off because of two known problems, handled here:
--  * first-person weapon flicker (Facepunch issue #4496, multiplayer): the viewmodel's bones can be computed early
--    from a stale position. In multiplayer the viewmodel and hands drop their bone cache right before they are drawn,
--    so they are set up again on the main thread from the current view.
--  * crashes: GMod's Lua is single-threaded, and a Lua BuildBonePositions callback must never run on a worker.
--    While any entity has such a callback (PAC3, some player models and SENTs use them), threading is paused.
-- Crash guard as for multicore: two crashes in a row with it on switch it off on this PC (uopt_bones_reset).

local UOpt = UOpt
local BN = UOpt.Bones or {}
UOpt.Bones = BN

local GUARD_FILE = "uopt/bones_guard.json"
local STRIKES_TO_DISABLE = 2
local CHECK_EVERY = 2 -- seconds between scans for Lua bone callbacks

BN.vmfix = CreateConVar("uopt_cl_bones_vmfix", "1", { FCVAR_DONTRECORD },
	"Recompute the first-person weapon's bones right before drawing while threaded bone setup is on (fixes the flicker)")

-- crash guard -----------------------------------------------------------------------------------------------------
local function readGuard()
	local raw = file.Read(GUARD_FILE, "DATA")
	local t = raw and util.JSONToTable(raw) or nil
	return istable(t) and t or {}
end

local function writeGuard(t)
	if not file.IsDir("uopt", "DATA") then file.CreateDir("uopt") end
	file.Write(GUARD_FILE, util.TableToJSON(t))
end

local function newestCrash()
	local ok, files = pcall(file.Find, "crashes/gmod_*.mdmp", "BASE_PATH")
	if not ok or not files then return nil end
	local newest
	for _, f in ipairs(files) do
		local y, mo, d, h, mi, s = string.match(f, "_(%d%d%d%d)(%d%d)(%d%d)_(%d%d)(%d%d)(%d%d)")
		if y then
			local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
			if t and (not newest or t > newest) then newest = t end
		end
	end
	return newest
end

local guard = readGuard()
BN.guard = guard
do
	if guard.running and guard.bones then
		local crash = newestCrash()
		if crash and guard.since and crash >= guard.since - 5 then guard.strikes = (guard.strikes or 0) + 1 end
	elseif guard.clean then
		guard.strikes = 0
	end
	if (guard.strikes or 0) >= STRIKES_TO_DISABLE and not guard.disabled then
		guard.disabled = true
		guard.disabledAt = os.time()
		BN.justDisabled = true
	end
	guard.running, guard.clean = false, false
end

-- Lua bone callbacks ------------------------------------------------------------------------------------------------
-- an entity with a BuildBonePositions callback must not be set up on a worker thread: pause threading while any exist
BN.luaBones = 0
local function countLuaBoneCallbacks()
	local n = 0
	for _, e in ents.Iterator() do
		local ok, cbs = pcall(e.GetCallbacks, e, "BuildBonePositions")
		if ok and cbs and next(cbs) ~= nil then n = n + 1 end
	end
	return n
end

local cvBones = GetConVar("cl_threaded_bone_setup")
BN.weEnabled = BN.weEnabled or false

function BN.Want()
	return UOpt.On("bones") and not guard.disabled and BN.luaBones == 0
end

function BN.Apply(changed)
	cvBones = cvBones or GetConVar("cl_threaded_bone_setup")
	if not cvBones then return end
	if BN.Want() then
		if not cvBones:GetBool() then
			RunConsoleCommand("cl_threaded_bone_setup", "1")
			BN.weEnabled = true
		end
	elseif BN.weEnabled and cvBones:GetBool() then
		RunConsoleCommand("cl_threaded_bone_setup", "0")
		BN.weEnabled = false
	end
	guard.running = true
	guard.since = os.time()
	timer.Simple(1, function()
		guard.bones = cvBones and cvBones:GetBool() or false
		writeGuard(guard)
	end)
end

-- adding a callback switches threading off at once (no waiting for the next scan)
local ENT = FindMetaTable("Entity")
if ENT and ENT.AddCallback and not BN.wrappedAddCallback then
	BN.wrappedAddCallback = true
	local orig = ENT.AddCallback
	ENT.AddCallback = function(self, name, ...)
		local r = orig(self, name, ...)
		if name == "BuildBonePositions" and BN.weEnabled then
			BN.luaBones = math.max(BN.luaBones, 1)
			BN.Apply(true)
		end
		return r
	end
end

timer.Create("UOpt_BonesScan", CHECK_EVERY, 0, function()
	if not UOpt.On("bones") then return end
	local n = countLuaBoneCallbacks()
	if (n == 0) ~= (BN.luaBones == 0) then
		BN.luaBones = n
		BN.Apply(true)
	else
		BN.luaBones = n
	end
end)

-- first-person weapon flicker fix --------------------------------------------------------------------------------
-- Multiplayer only: the flicker was never seen in single player (0 jumps in ~10,000 frames with aim punch and weapon
-- switches, 2026-11-13), and the fix costs ~4% fps there (115.9 vs 120.3 in a 50-NPC fight).
local multiplayer = not game.SinglePlayer()
local function freshBones(ent)
	if multiplayer and cvBones and cvBones:GetBool() and BN.vmfix:GetBool() and IsValid(ent) then ent:InvalidateBoneCache() end
end
hook.Add("PreDrawViewModel", "UOpt_BonesVM", function(vm) freshBones(vm) end)
hook.Add("PreDrawPlayerHands", "UOpt_BonesHands", function(hands) freshBones(hands) end)

hook.Add("InitPostEntity", "UOpt_Bones", function()
	cvBones = GetConVar("cl_threaded_bone_setup")
	timer.Simple(2, function() BN.luaBones = countLuaBoneCallbacks() BN.Apply() end)
	if BN.justDisabled then
		timer.Simple(9, function()
			chat.AddText(Color(90, 200, 255), "[Ultimate Optimization] ", color_white,
				"The game crashed twice in a row with threaded bone setup on, so it has been switched off on this PC. ",
				"Re-enable it with uopt_bones_reset in the console.")
		end)
	end
end)

hook.Add("ShutDown", "UOpt_BonesClean", function()
	guard.running = false
	guard.clean = true
	writeGuard(guard)
end)

UOpt.Watch({ "bones" }, "Bones", function() if IsValid(LocalPlayer()) then BN.Apply(true) end end)

concommand.Add("uopt_bones_reset", function()
	guard.strikes, guard.disabled = 0, false
	writeGuard(guard)
	BN.Apply()
	UOpt.Print("threaded bone setup crash guard reset")
end)

UOpt.AddStatus("bones", function()
	return string.format("threaded bone setup: cl_threaded_bone_setup %s, %d entit%s with Lua bone callbacks%s, crash guard %s (%d strike%s)",
		cvBones and cvBones:GetString() or "?", BN.luaBones, BN.luaBones == 1 and "y" or "ies", BN.luaBones > 0 and " (paused)" or "",
		guard.disabled and "DISABLED it" or "ok", guard.strikes or 0, (guard.strikes or 0) == 1 and "" or "s")
end)
