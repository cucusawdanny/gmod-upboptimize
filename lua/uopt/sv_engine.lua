-- Server engine threading.
--
-- The Source engine can pack entity state and build client snapshots on worker threads
-- (sv_parallel_packentities / sv_parallel_sendsnapshot). The data sent is identical; only the work is
-- spread across CPU cores, which matters with many networked entities (props, NPCs, projectiles).
-- Only settings that exist in this build and are switched off are touched, and only those are restored.

local UOpt = UOpt
local EN = UOpt.Engine or {}
UOpt.Engine = EN

EN.SETTINGS = {
	sv_parallel_packentities = "1",
	sv_parallel_sendsnapshot = "1",
}
EN.saved = EN.saved or {}

function EN.Apply()
	local want = UOpt.On("engine")
	for name, val in pairs(EN.SETTINGS) do
		local cv = GetConVar(name)
		if cv then
			if want then
				if cv:GetString() ~= val and EN.saved[name] == nil then
					EN.saved[name] = cv:GetString()
					RunConsoleCommand(name, val)
				end
			elseif EN.saved[name] ~= nil then
				RunConsoleCommand(name, EN.saved[name])
				EN.saved[name] = nil
			end
		end
	end
end

UOpt.Watch({ "engine" }, "Engine", EN.Apply)
hook.Add("Initialize", "UOpt_Engine", function() timer.Simple(0, EN.Apply) end)
if GAMEMODE then EN.Apply() end

UOpt.AddStatus("engine", function()
	local parts = {}
	for name in SortedPairs(EN.SETTINGS) do
		local cv = GetConVar(name)
		parts[#parts + 1] = name .. " " .. (cv and cv:GetString() or "n/a")
	end
	return "server threading: " .. table.concat(parts, ", ")
end)
