-- LuaJIT limits (client and server, each Lua state on its own).
--
-- LuaJIT's stock limits were sized for small embedded scripts: 1000 traces and 512 KB of machine code.
-- A Garry's Mod session with a few dozen addons (NPC packs, weapon bases, HUDs) fills that quickly; when
-- the machine-code area is full LuaJIT throws away EVERY compiled trace and starts recording again, and
-- hot code runs in the interpreter (several times slower) in the meantime. Raising the limits keeps hot
-- code compiled. Nothing about what the code does changes, only how fast it runs.

local UOpt = UOpt
local JIT = UOpt.JIT or {}
UOpt.JIT = JIT

-- LuaJIT 2.1 defaults (restored when switched off)
JIT.DEFAULTS = { maxtrace = 1000, maxrecord = 4000, maxirconst = 500, maxside = 100, maxsnap = 500, maxmcode = 512 }
JIT.TUNED = { maxtrace = 6000, maxrecord = 8000, maxirconst = 1000, maxside = 200, maxsnap = 1000, maxmcode = 16384 }

JIT.applied = JIT.applied or false
JIT.err = JIT.err or nil

local function start(t)
	if not (jit and jit.opt and jit.opt.start) then return false, "jit.opt not available" end
	local args = {}
	for k, v in pairs(t) do args[#args + 1] = k .. "=" .. v end
	table.sort(args)
	return pcall(jit.opt.start, unpack(args))
end

function JIT.Apply()
	local want = UOpt.On("jit")
	if want == JIT.applied then return end
	local ok, err = start(want and JIT.TUNED or JIT.DEFAULTS)
	if ok then
		JIT.applied = want
		JIT.err = nil
	else
		JIT.err = tostring(err)
		UOpt.DPrint("jit limits not applied: %s", JIT.err)
	end
end

UOpt.Watch({ "jit" }, "JIT", JIT.Apply)
JIT.Apply()

UOpt.AddStatus("jit", function()
	local on = jit and jit.status and jit.status()
	return string.format("LuaJIT: %s (%s, %s), compiler %s, raised limits %s%s",
		jit and jit.version or "?", jit and jit.arch or "?", jit and jit.os or "?",
		on and "on" or "off", JIT.applied and "on" or "off", JIT.err and (" (" .. JIT.err .. ")") or "")
end)
