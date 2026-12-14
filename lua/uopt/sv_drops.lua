-- NPC drop limit (server).
--
-- Every NPC that dies drops its gun (and Combine soldiers often an ammo crate or health vial). Nothing ever
-- cleans them up, so in a long fight hundreds of physics objects pile up and the frame rate sinks minute by
-- minute (measured: a 50-NPC fight fell from 53 to 12 fps in three minutes). This keeps the newest
-- uopt_sv_droplimit of them and removes the oldest. Only things dropped by a dying NPC are counted: weapons
-- and items spawned from the spawn menu, placed by the map, or picked up by a player are never touched.

local UOpt = UOpt
local D = UOpt.Drops or {}
UOpt.Drops = D

D.queue = D.queue or {}
D.removed = D.removed or 0
local queue = D.queue

-- drop entries that are gone or were picked up; remove the oldest while more than `limit` are left
function D.Trim(limit)
	local n = 0
	for i = 1, #queue do
		local e = queue[i]
		if IsValid(e) and not IsValid(e:GetOwner()) then
			n = n + 1
			queue[n] = e
		end
	end
	for i = #queue, n + 1, -1 do queue[i] = nil end
	if not limit or limit <= 0 or n <= limit then return end
	local extra = n - limit
	for i = 1, extra do
		queue[i]:Remove()
		D.removed = D.removed + 1
	end
	for i = 1, n - extra do queue[i] = queue[i + extra] end
	for i = n, n - extra + 1, -1 do queue[i] = nil end
end

local function track(e)
	if e.UOptDrop then return end
	e.UOptDrop = true
	queue[#queue + 1] = e
end

local function itemFromDeath(e, now)
	local c = e:GetClass()
	return string.sub(c, 1, 5) == "item_" and not e.UOptDrop and not e:CreatedByMap() and not IsValid(e:GetOwner())
		and now - e:GetCreationTime() < 0.5
end

hook.Add("OnNPCKilled", "UOpt_Drops", function(npc)
	if not IsValid(npc) then return end
	local w = npc.GetActiveWeapon and npc:GetActiveWeapon() or NULL
	local pos = npc:GetPos()
	timer.Simple(0, function()
		if IsValid(w) and not IsValid(w:GetOwner()) then track(w) end
		local now = CurTime()
		for _, e in ipairs(ents.FindInSphere(pos, 128)) do
			if itemFromDeath(e, now) then track(e) end
		end
		D.Trim(UOpt.Int("droplimit"))
	end)
	-- some NPCs let go of the gun a moment later (death animation): look once more
	timer.Simple(1, function()
		if IsValid(w) and not w.UOptDrop and not IsValid(w:GetOwner()) then
			track(w)
			D.Trim(UOpt.Int("droplimit"))
		end
	end)
end)

UOpt.Watch({ "droplimit" }, "Drops", function() timer.Simple(0, function() D.Trim(UOpt.Int("droplimit")) end) end)

UOpt.AddStatus("drops", function()
	local lim = UOpt.Int("droplimit")
	return string.format("NPC drops: %s, %d on the ground, %d removed so far",
		lim > 0 and ("keep newest " .. lim) or "no limit", #queue, D.removed)
end)
