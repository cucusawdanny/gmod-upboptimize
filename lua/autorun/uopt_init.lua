-- Ultimate Optimization: seamless, no-visual-change performance for Garry's Mod.
-- Loads shared (sh_), client (cl_) and server (sv_) modules from lua/uopt/.

UOpt = UOpt or {}
UOpt.Version = "1.0.0"

local files = {
	"sh_core.lua",
	"sh_gc.lua",
	"sh_jit.lua",
	"sv_engine.lua",
	"sv_drops.lua",
	"cl_mcore.lua",
	"cl_bones.lua",
	"cl_menu.lua",
	"sh_status.lua",
}

for _, f in ipairs(files) do
	local path = "uopt/" .. f
	local prefix = string.sub(f, 1, 3)
	if prefix == "sh_" then
		if SERVER then AddCSLuaFile(path) end
		include(path)
	elseif prefix == "cl_" then
		if SERVER then AddCSLuaFile(path) else include(path) end
	elseif prefix == "sv_" then
		if SERVER then include(path) end
	end
end
