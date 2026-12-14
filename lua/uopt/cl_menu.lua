-- Settings page: Spawn menu > Utilities > Performance > Ultimate Optimization.
-- Everything is on by default; this page exists only to switch things off.

local function build(p)
	p:ClearControls()
	p:Help("Everything here is on by default and changes nothing you can see. Untick a box only if you suspect it of causing a problem.")

	p:CheckBox("Enable (this PC)", "uopt_cl_enable")
	p:CheckBox("Multicore rendering", "uopt_cl_mcore")
	p:ControlHelp("Uses GMod's multicore renderer. Switched off automatically if the game crashes twice in a row with it on.")
	p:CheckBox("Threaded bone setup", "uopt_cl_bones")
	p:ControlHelp("Animates NPCs and players on several CPU cores (+29% fps in a 50-NPC fight). Paused while an addon uses Lua bone callbacks, switched off automatically if the game crashes twice in a row with it on.")
	p:CheckBox("Raised LuaJIT limits", "uopt_cl_jit")
	p:ControlHelp("Keeps addon code compiled instead of re-compiling it over and over.")
	local gc = p:ComboBox("Garbage collector", "uopt_cl_gc")
	gc:AddChoice("Frame-paced (smoothest)", "2")
	gc:AddChoice("Engine default", "0")
	p:ControlHelp("Frame-paced collects Lua garbage between frames, so bursts (explosions, gibs, crowds) don't cause stutter.")

	local ram = p:ComboBox("Lua memory headroom", "uopt_cl_gcpause")
	ram:AddChoice("Recommended (150%, smoothest)", "0")
	ram:AddChoice("More RAM (300%): higher average, longer rare hitches", "300")
	ram:AddChoice("Maximum RAM (400%)", "400")
	ram:AddChoice("Stock Garry's Mod (200%)", "200")
	ram:AddChoice("Minimum (110%): no long hitches, lower average", "110")
	p:ControlHelp("How far Lua memory may grow before it is cleaned up. More headroom means fewer clean-ups (less CPU), but each one "
		.. "takes longer, because its last step cannot be split. Measured: 150% gave the best worst-frame and 1% low; 300% about 7% more "
		.. "average fps with longer occasional hitches. Lua typically uses 50-300 MB, so any choice fits easily in a 64-bit game.")

	if game.SinglePlayer() or (IsValid(LocalPlayer()) and (LocalPlayer():IsListenServerHost() or LocalPlayer():IsSuperAdmin())) then
		p:Help("")
		p:Help("Server (host / admin)")
		p:CheckBox("Enable (server)", "uopt_sv_enable")
		p:CheckBox("Raised LuaJIT limits (server)", "uopt_sv_jit")
		p:CheckBox("Engine threading (server)", "uopt_sv_engine")
		p:NumSlider("Max weapons dropped by NPCs", "uopt_sv_droplimit", 0, 200, 0)
		p:ControlHelp("Guns and ammo dropped by dead NPCs pile up and slow long fights down more and more. The oldest ones are removed "
			.. "beyond this number (default 40, 0 = no limit). Weapons you spawn, map items and anything picked up are never removed.")
		local sram = p:ComboBox("Lua memory (server)", "uopt_sv_gcpause")
		sram:AddChoice("Recommended (150%)", "0")
		sram:AddChoice("More RAM (300%)", "300")
		sram:AddChoice("Maximum RAM (400%)", "400")
		sram:AddChoice("Stock (200%)", "200")
		sram:AddChoice("Minimum (110%)", "110")
		local sgc = p:ComboBox("Garbage collector (server)", "uopt_sv_gc")
		sgc:AddChoice("Frame-paced (smoothest)", "2")
		sgc:AddChoice("Engine default", "0")
	end

	p:Help("")
	p:Button("Print status to console", "uopt_status")
end
UOpt.BuildMenu = build

hook.Add("PopulateToolMenu", "UOpt_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "Performance", "UOpt_Settings", "Ultimate Optimization", "", "", build)
end)
