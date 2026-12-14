-- uopt_status: what is switched on and how it is doing, for both realms.

local UOpt = UOpt

function UOpt.StatusLines()
	local lines = { string.format("Ultimate Optimization %s (%s), master switch %s", UOpt.Version, UOpt.Realm,
		UOpt.ConVars.enable:GetBool() and "on" or "OFF") }
	for _, id in ipairs({ "gc", "jit", "mcore", "bones", "engine", "drops" }) do
		local fn = UOpt.StatusFns[id]
		if fn then
			local ok, s = pcall(fn)
			lines[#lines + 1] = "  " .. (ok and s or ("error: " .. tostring(s)))
		end
	end
	return lines
end

if SERVER then
	util.AddNetworkString("uopt_status")
	net.Receive("uopt_status", function(_, ply)
		if not (IsValid(ply) and (ply:IsListenServerHost() or ply:IsSuperAdmin() or game.SinglePlayer())) then return end
		net.Start("uopt_status")
		net.WriteString(table.concat(UOpt.StatusLines(), "\n"))
		net.Send(ply)
	end)
	concommand.Add("uopt_status_sv", function(ply)
		if IsValid(ply) then return end
		for _, l in ipairs(UOpt.StatusLines()) do print(l) end
	end)
else
	net.Receive("uopt_status", function()
		for l in string.gmatch(net.ReadString(), "[^\n]+") do MsgN(l) end
	end)
	concommand.Add("uopt_status", function()
		for _, l in ipairs(UOpt.StatusLines()) do MsgN(l) end
		net.Start("uopt_status")
		net.SendToServer()
	end)
end
