-- Core: settings and helpers shared by every module.
-- Client settings are uopt_cl_*, server settings are uopt_sv_* (a listen-server host has both).

UOpt = UOpt or {}
local UOpt = UOpt

UOpt.Realm = SERVER and "sv" or "cl"

local FLAGS = SERVER and { FCVAR_ARCHIVE } or { FCVAR_ARCHIVE }

local defs = {
	-- name, default, help
	{ "enable", "1", "Master switch for Ultimate Optimization in this realm (0 = everything back to engine defaults)" },
	{ "gc", "2", "Lua garbage collector: 0 = engine default, 1 = tuned incremental, 2 = frame-paced (no mid-frame collection spikes)" },
	{ "gcpause", "0", "Lua heap growth before each collection cycle in % (0 = auto = 150; stock GMod 200). Higher = more RAM, less collection CPU, but longer occasional collection pauses" },
	{ "jit", "1", "Raise LuaJIT trace and machine-code limits so big addon sets stay compiled instead of re-tracing" },
}
if CLIENT then
	defs[#defs + 1] = { "mcore", "1", "Turn on Garry's Mod multicore rendering when you join (switched off automatically if the game ever crashes with it on twice in a row)" }
	defs[#defs + 1] = { "bones", "1", "Threaded bone setup: animate NPCs and players on several cores (paused while Lua bone callbacks exist; switched off automatically after two crashes in a row)" }
else
	defs[#defs + 1] = { "engine", "1", "Server engine threading (parallel entity packing / snapshot sending)" }
	defs[#defs + 1] = { "droplimit", "40", "Keep at most this many weapons and items dropped by dead NPCs; the oldest are removed (0 = no limit). Spawned, map-placed and picked-up weapons are never removed" }
end

UOpt.ConVars = UOpt.ConVars or {}
for _, d in ipairs(defs) do
	local name = "uopt_" .. UOpt.Realm .. "_" .. d[1]
	UOpt.ConVars[d[1]] = CreateConVar(name, d[2], SERVER and { FCVAR_ARCHIVE, FCVAR_REPLICATED } or FLAGS, d[3])
end
-- server settings are replicated, so the host's settings page can show them
if CLIENT then
	local svDefaults = { enable = "1", gc = "2", gcpause = "0", jit = "1", engine = "1", droplimit = "40" }
	for k, v in pairs(svDefaults) do
		CreateConVar("uopt_sv_" .. k, v, { FCVAR_REPLICATED }, "Server setting (see the server's help text)")
	end
end
UOpt.Debug = CreateConVar("uopt_debug_" .. UOpt.Realm, "0", { FCVAR_DONTRECORD }, "Print Ultimate Optimization diagnostics")

-- is a module switched on? (master switch and the module's own setting)
function UOpt.On(key)
	local master = UOpt.ConVars.enable
	if master and not master:GetBool() then return false end
	local cv = UOpt.ConVars[key]
	return cv == nil or cv:GetBool()
end

function UOpt.Int(key)
	local master = UOpt.ConVars.enable
	if master and not master:GetBool() then return 0 end
	local cv = UOpt.ConVars[key]
	return cv and cv:GetInt() or 0
end

-- call fn whenever any of the listed settings (or the master switch) changes
function UOpt.Watch(keys, id, fn)
	local names = { "uopt_" .. UOpt.Realm .. "_enable" }
	for _, k in ipairs(keys) do names[#names + 1] = "uopt_" .. UOpt.Realm .. "_" .. k end
	for _, n in ipairs(names) do
		cvars.AddChangeCallback(n, function() fn() end, "UOpt_" .. id)
	end
end

function UOpt.Print(fmt, ...)
	MsgC(Color(90, 200, 255), "[UOpt " .. UOpt.Realm .. "] ", color_white, string.format(fmt, ...) .. "\n")
end

function UOpt.DPrint(fmt, ...)
	if UOpt.Debug:GetBool() then UOpt.Print(fmt, ...) end
end

-- status lines collected by modules for uopt_status
UOpt.StatusFns = UOpt.StatusFns or {}
function UOpt.AddStatus(id, fn) UOpt.StatusFns[id] = fn end
