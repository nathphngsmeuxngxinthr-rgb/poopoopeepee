--[[
	POOP / PEE / DIARRHEA LAUNCHER (F3X)
	Three modes:
	  POOP:      Arc throw with tumbling, splat on landing, brown + decay
	  PEE:       Rapid yellow stream forward while holding, yellow on hit
	  DIARRHEA:  Rapid-fire poop spray while holding, big splat radius, brown + decay

	Left click / P / touch button = fire (hold for pee/diarrhea)e
	GUI: mode cycle, DROP, CLEAR, stink toggle
	Mobile: big touch fire button at bottom center
	API: getgenv().Poop.Drop() / Clear() / Destroy() / SetMode("POOP"/"PEE"/"DIARRHEA")
]]

----------------------------------------------------------------
-- SETTINGSeeeeee
----------------------------------------------------------------
local SIZE          = 1.6
local BEHIND        = 1.5
local STINK         = true
local STINK_LIFE    = 2.5
local DROP_KEY      = Enum.KeyCode.P
local POOL_SIZE     = 10
local PARK          = CFrame.new(0, 3000, 0)
local BATCH_CHUNK   = 60

local LAUNCH_UP     = 70
local LAUNCH_FWD    = 30
local GRAVITY       = 120
local TUMBLE_SPEED  = 14

local SPLAT_RADIUS  = 14
local SPLAT_COUNT   = 8
local SPLAT_POOL_SZ = 64      -- bigger so persistent poop bits don't recycle too fast
local SPLAT_SIZE    = 0.3
local POOP_SPLAT_COUNT = 18   -- normal poop: more bits
local POOP_SPLAT_MUL   = 2.2  -- normal poop: bigger bits
local POOP_SPLAT_STAY  = true -- normal poop: bits stay on the ground
local SPLAT_UP      = 20
local SPLAT_OUT     = 18eee
local BROWN         = Color3.fromRGB(94, 61, 33)
local YELLOW        = Color3.fromRGB(220, 200, 50)
local DARK_BROWN    = Color3.fromRGB(70, 45, 20)
local DECAY_TIME    = 8
local TINY          = 0.001

-- pee settings
local PEE_POOL_SZ   = 256
local PEE_SIZE       = 0.25
local PEE_FWD        = 40
local PEE_UP         = 12
local PEE_SPREAD     = 4
local PEE_RATE       = 0.06  -- seconds between pee droplets
local PEE_RADIUS     = 8

-- diarrhea settings
local DIA_RATE       = 0.15  -- seconds between diarrhea shots
local DIA_LAUNCH_UP  = 50
local DIA_LAUNCH_FWD = 25
local DIA_SPLAT_COUNT = 14
local DIA_SPLAT_RADIUS = 20

-- chasing poop
local CHASER_POOL    = 4      -- how many chasers can be alive at once
local CHASER_SIZE    = 2.6
local CHASE_SPEED    = 42     -- studs/s
local CHASE_TURN     = 6      -- homing steer rate
local CHASE_EAT_RAD  = 6      -- radius it deletes builds in its path
local CHASE_CATCH    = 7      -- distance to the target to "paint" and finish
local CHASE_TIME     = 25     -- max seconds before it gives up
local CHASE_DECAY_T  = 2      -- how fast path builds rust away

-- blast shockwave (white ForceField sphere that expands on landing)
local BLAST_POOL_SZ  = 10
local BLAST_TIME     = 0.4    -- seconds to expand
local BLAST_WHITE    = Color3.fromRGB(255, 255, 255)

-- spill (flat puddle on the ground where a shot lands)
local SPILL_POOL_SZ  = 40
local SPILL_RADIUS   = 4      -- poop/diarrhea puddle radius (studs)
local SPILL_PEE_RAD  = 2.5    -- pee puddle radius
local SPILL_FLAT     = 0.12   -- puddle thickness
local SPILL_LIFE     = 12     -- seconds before it fades away

----------------------------------------------------------------
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local plr = Players.LocalPlayer
local V = Vector3.new
local CF = CFrame.new
local POINT_R6      = "rbxassetid://128853357"
local POINT_R15     = "rbxassetid://507770453"

local function getEndpoint()
	local char = plr.Character
	local tool = plr.Backpack:FindFirstChild("Building Tools") or (char and char:FindFirstChild("Building Tools"))
	if not tool then return nil, "You need F3X Building Tools" end
	local sync = tool:FindFirstChild("SyncAPI")
	local ep = sync and sync:FindFirstChild("ServerEndpoint")
	if not ep then return nil, "Building Tools has no ServerEndpoint" end
	return ep
end

local function noShadow(parts)
	local pc = RS:FindFirstChild("RemoteEvents") and RS.RemoteEvents:FindFirstChild("PropertyChanged")
	if not pc then return end
	for _, p in ipairs(parts) do
		pcall(function() pc:FireServer(p, "CastShadow", false) end)
	end
end

local function claimOwnership(parts)
	local rr = RS:FindFirstChild("raidRoleplay")
	if not rr then return end
	pcall(function() rr.Events.EscalateEvent:FireServer(rr.Modules.PartOwnership, parts) end)
	local tc = os.clock()
	for _, p in ipairs(parts) do
		while p.Parent and not p:FindFirstChild("RRPartOwner") and os.clock() - tc < 3 do task.wait() end
	end
end

local function parallel(jobs, limit)
	local running, done = 0, 0
	for _, job in ipairs(jobs) do
		while running >= limit do task.wait() end
		running = running + 1
		task.spawn(function()
			pcall(job)
			running = running - 1
			done = done + 1
		end)
	ende
	while done < #jobs do task.wait() end
end
e
local function send(ep, name, list)
	local jobs2 = {}
	for i = 1, #list, BATCH_CHUNK do
		local chunk = {}
		for k = i, math.min(#list, i + BATCH_CHUNK - 1) do table.insert(chunk, list[k]) end
		table.insert(jobs2, function() ep:InvokeServer(name, chunk) end)
	end
	parallel(jobs2, #jobs2)
ende

local function fire(ep, name, list)
	task.spawn(function() pcall(function() ep:InvokeServer(name, list) end) end)
end

local ENV = (getgenv and getgenv()) or _G
local old = ENV.Poop
if old then pcall(old.Destroy) end

local P = {enabled = true, stinkOn = STINK, mode = "POOP", slots = {}, next = 1, splatParts = {}, splatNext = 1, peeParts = {}, peeNext = 1, spillParts = {}, spillNext = 1, blastParts = {}, blastNext = 1, chasers = {}, holding = false}
ENV.Poop = P
local function setStatus(s) if P.onStatus then P.onStatus(s) end end

local function modeColor()
	if P.mode == "PEE" then return YELLOW end
	if P.mode == "DIARRHEA" then return DARK_BROWN end
	return BROWN
end

local LUMPS = {
	{y = 0.18, r = 0.62, dx = 0.1, dz = -0.05},
	{y = 0.5, r = 0.46, dx = -0.12, dz = 0.08},
	{y = 0.78, r = 0.32, dx = 0.05, dz = -0.1},
}

----------------------------------------------------------------
-- build the pool (poop slots + splat particles + pee droplets)
----------------------------------------------------------------
local function buildPool()
	local ep, err = getEndpoint()
	if not ep then setStatus(err) return false end

	local descs = {}
	for i = 1, POOL_SIZE do
		for _, l in ipairs(LUMPS) do
			table.insert(descs, {slot = i, role = "poop", rel = CF(l.dx * SIZE, l.y * SIZE, l.dz * SIZE), r = l.r, wantSize = V(l.r, l.r, l.r) * 2 * SIZE})
		end
		for _, side in ipairs({1, -1}) do
			table.insert(descs, {slot = i, role = "eye", rel = CF(side * 0.13 * SIZE, (LUMPS[3].y + 0.05) * SIZE, (LUMPS[3].dz - 0.22) * SIZE), r = 0.05, wantSize = V(0.05, 0.05, 0.05) * 2 * SIZE})
		end
		for si = 1, 3 do
			table.insert(descs, {slot = i, role = "stink", angle = (si - 1) * (math.pi * 2 / 3), wantSize = V(0.08, 0.5, 0.08) * SIZE})
		end
	end

	local splatDescs = {}
	for i = 1, SPLAT_POOL_SZ do
		table.insert(splatDescs, {idx = i, wantSize = V(SPLAT_SIZE, SPLAT_SIZE, SPLAT_SIZE)})
	end

	local peeDescs = {}
	for i = 1, PEE_POOL_SZ do
		table.insert(peeDescs, {idx = i, wantSize = V(PEE_SIZE, PEE_SIZE, PEE_SIZE)})
	end

	local spillDescs = {}
	for i = 1, SPILL_POOL_SZ do
		table.insert(spillDescs, {idx = i, wantSize = V(1, 1, 1)})
	end

	local blastDescs = {}
	for i = 1, BLAST_POOL_SZ do
		table.insert(blastDescs, {idx = i, wantSize = V(1, 1, 1)})
	end

	setStatus("Creating parts...")
	local jobs = {}
	for _, d in ipairs(descs) do
		table.insert(jobs, function() d.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	for _, sd in ipairs(splatDescs) do
		table.insert(jobs, function() sd.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	for _, pd in ipairs(peeDescs) do
		table.insert(jobs, function() pd.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	for _, spd in ipairs(spillDescs) do
		table.insert(jobs, function() spd.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	for _, bd in ipairs(blastDescs) do
		table.insert(jobs, function() bd.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	parallel(jobs, #jobs)

	local allParts = {}
	for _, d in ipairs(descs) do if d.part then table.insert(allParts, d.part) end end
	for _, sd in ipairs(splatDescs) do if sd.part then table.insert(allParts, sd.part) end end
	for _, pd in ipairs(peeDescs) do if pd.part then table.insert(allParts, pd.part) end end
	for _, spd in ipairs(spillDescs) do if spd.part then table.insert(allParts, spd.part) end end
	for _, bd in ipairs(blastDescs) do if bd.part then table.insert(allParts, bd.part) end end
	if #allParts == 0 then setStatus("F3X made no parts") return false end

	setStatus("Claiming ownership...")
	claimOwnership(allParts)
	noShadow(allParts)

	setStatus("Styling...")
	local resizes, colors, mats, anchors, cols = {}, {}, {}, {}, {}
	local meshCreate, meshScale = {}, {}

	for _, d in ipairs(descs) do
		if d.part then
			table.insert(resizes, {Part = d.part, Size = d.wantSize, CFrame = PARK})
			if d.role == "stink" then
				table.insert(colors, {Part = d.part, Color = Color3.fromRGB(130, 200, 90)})
				table.insert(mats, {Part = d.part, Material = Enum.Material.ForceField, Transparency = 1})
			elseif d.role == "eye" then
				table.insert(colors, {Part = d.part, Color = Color3.new(0, 0, 0)})
				table.insert(mats, {Part = d.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			else
				table.insert(colors, {Part = d.part, Color = BROWN})
				table.insert(mats, {Part = d.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			end
			table.insert(anchors, {Part = d.part, Anchored = true})
			table.insert(cols, {Part = d.part, CanCollide = d.role ~= "stink"})
			if d.role ~= "stink" then
				table.insert(meshCreate, {Part = d.part})
				table.insert(meshScale, {Part = d.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
			end
		end
	end

	for _, sd in ipairs(splatDescs) do
		if sd.part then
			table.insert(resizes, {Part = sd.part, Size = sd.wantSize, CFrame = PARK})
			table.insert(colors, {Part = sd.part, Color = BROWN})
			table.insert(mats, {Part = sd.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			table.insert(anchors, {Part = sd.part, Anchored = true})
			table.insert(cols, {Part = sd.part, CanCollide = false})
			table.insert(meshCreate, {Part = sd.part})
			table.insert(meshScale, {Part = sd.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
		end
	end

	for _, pd in ipairs(peeDescs) do
		if pd.part then
			table.insert(resizes, {Part = pd.part, Size = pd.wantSize, CFrame = PARK})
			table.insert(colors, {Part = pd.part, Color = YELLOW})
			table.insert(mats, {Part = pd.part, Material = Enum.Material.Neon, Transparency = 1})
			table.insert(anchors, {Part = pd.part, Anchored = true})
			table.insert(cols, {Part = pd.part, CanCollide = false})
			table.insert(meshCreate, {Part = pd.part})
			table.insert(meshScale, {Part = pd.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
		end
	end

	for _, spd in ipairs(spillDescs) do
		if spd.part then
			table.insert(resizes, {Part = spd.part, Size = spd.wantSize, CFrame = PARK})
			table.insert(colors, {Part = spd.part, Color = BROWN})
			table.insert(mats, {Part = spd.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			table.insert(anchors, {Part = spd.part, Anchored = true})
			table.insert(cols, {Part = spd.part, CanCollide = false})
			table.insert(meshCreate, {Part = spd.part})
			-- flattened sphere = round puddle disc
			table.insert(meshScale, {Part = spd.part, MeshType = Enum.MeshType.Sphere, Scale = V(SPILL_RADIUS, SPILL_FLAT, SPILL_RADIUS)})
		end
	end

	for _, bd in ipairs(blastDescs) do
		if bd.part then
			table.insert(resizes, {Part = bd.part, Size = bd.wantSize, CFrame = PARK})
			table.insert(colors, {Part = bd.part, Color = BLAST_WHITE})
			table.insert(mats, {Part = bd.part, Material = Enum.Material.ForceField, Transparency = 1})
			table.insert(anchors, {Part = bd.part, Anchored = true})
			table.insert(cols, {Part = bd.part, CanCollide = false})
			table.insert(meshCreate, {Part = bd.part})
			table.insert(meshScale, {Part = bd.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
		end
	end

	parallel({
		function() send(ep, "SyncResize", resizes) end,
		function() send(ep, "SyncColor", colors) end,
		function() send(ep, "SyncMaterial", mats) end,
		function() send(ep, "SyncAnchor", anchors) end,
		function() send(ep, "SyncCollision", cols) end,
		function()
			if #meshCreate > 0 then
				send(ep, "CreateMeshes", meshCreate)
				send(ep, "SyncMesh", meshScale)
			end
		end,
	}, 6)

	for i = 1, POOL_SIZE do P.slots[i] = {poop = {}, stink = {}} end
	for _, d in ipairs(descs) do
		if d.part then
			if d.role == "stink" then
				table.insert(P.slots[d.slot].stink, {part = d.part, angle = d.angle})
			else
				table.insert(P.slots[d.slot].poop, {part = d.part, rel = d.rel, r = d.r, eye = d.role == "eye"})
			end
		end
	end

	P.splatParts = {}
	for _, sd in ipairs(splatDescs) do
		if sd.part then table.insert(P.splatParts, {part = sd.part}) end
	end

	P.peeParts = {}
	for _, pd in ipairs(peeDescs) do
		if pd.part then table.insert(P.peeParts, {part = pd.part}) end
	end

	P.spillParts = {}
	for _, spd in ipairs(spillDescs) do
		if spd.part then table.insert(P.spillParts, {part = spd.part}) end
	end

	P.blastParts = {}
	for _, bd in ipairs(blastDescs) do
		if bd.part then table.insert(P.blastParts, {part = bd.part}) end
	end

	setStatus("Ready. Press P, click, or tap.")
	return true
end

----------------------------------------------------------------
local function hideSlot(ep, slot)
	local mats = {}
	for _, pc in ipairs(slot.poop) do table.insert(mats, {Part = pc.part, Material = Enum.Material.SmoothPlastic, Transparency = 1}) end
	for _, sc in ipairs(slot.stink) do table.insert(mats, {Part = sc.part, Material = Enum.Material.ForceField, Transparency = 1}) end
	pcall(function() ep:InvokeServer("SyncMaterial", mats) end)
	slot.active = false
end

local function animateStink(ep, slot, facing)
	task.spawn(function()
		local gen = (slot.stinkGen or 0) + 1
		slot.stinkGen = gen
		local t = 0
		while t < STINK_LIFE and slot.stinkGen == gen do
			local dt = task.wait(1 / 20)
			t = t + dt
			local k = t / STINK_LIFE
			local moves = {}
			for i, sc in ipairs(slot.stink) do
				local base = facing * CF(math.cos(sc.angle) * 0.3 * SIZE, 0.8 * SIZE, math.sin(sc.angle) * 0.3 * SIZE)
				local wob = math.sin(t * 4 + i) * 0.15 * SIZE
				local rise = k * 1.2 * SIZE
				table.insert(moves, {Part = sc.part, CFrame = base * CF(wob, rise, 0) * CFrame.Angles(0, t * 1.5, 0)})
			end
			fire(ep, "SyncMove", moves)
		end
		if slot.stinkGen == gen then
			local mats = {}
			for _, sc in ipairs(slot.stink) do table.insert(mats, {Part = sc.part, Material = Enum.Material.ForceField, Transparency = 1}) end
			pcall(function() ep:InvokeServer("SyncMaterial", mats) end)
		end
	end)
end

----------------------------------------------------------------
-- build a single replacement slot (for unlimited pool)
----------------------------------------------------------------
local function buildOneSlot(ep)
	local slot = {poop = {}, stink = {}}
	local descs = {}
	for _, l in ipairs(LUMPS) do
		table.insert(descs, {role = "poop", rel = CF(l.dx * SIZE, l.y * SIZE, l.dz * SIZE), r = l.r, wantSize = V(l.r, l.r, l.r) * 2 * SIZE})
	end
	for _, side in ipairs({1, -1}) do
		table.insert(descs, {role = "eye", rel = CF(side * 0.13 * SIZE, (LUMPS[3].y + 0.05) * SIZE, (LUMPS[3].dz - 0.22) * SIZE), r = 0.05, wantSize = V(0.05, 0.05, 0.05) * 2 * SIZE})
	end
	for si = 1, 3 do
		table.insert(descs, {role = "stink", angle = (si - 1) * (math.pi * 2 / 3), wantSize = V(0.08, 0.5, 0.08) * SIZE})
	end
	local jobs = {}
	for _, d in ipairs(descs) do
		table.insert(jobs, function() d.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
	end
	parallel(jobs, #jobs)
	local allParts = {}
	for _, d in ipairs(descs) do if d.part then table.insert(allParts, d.part) end end
	if #allParts == 0 then return nil end
	claimOwnership(allParts)
	noShadow(allParts)
	local resizes, colors, mats, anchors, cols = {}, {}, {}, {}, {}
	local meshCreate, meshScale = {}, {}
	for _, d in ipairs(descs) do
		if d.part then
			table.insert(resizes, {Part = d.part, Size = d.wantSize, CFrame = PARK})
			if d.role == "stink" then
				table.insert(colors, {Part = d.part, Color = Color3.fromRGB(130, 200, 90)})
				table.insert(mats, {Part = d.part, Material = Enum.Material.ForceField, Transparency = 1})
			elseif d.role == "eye" then
				table.insert(colors, {Part = d.part, Color = Color3.new(0, 0, 0)})
				table.insert(mats, {Part = d.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			else
				table.insert(colors, {Part = d.part, Color = BROWN})
				table.insert(mats, {Part = d.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			end
			table.insert(anchors, {Part = d.part, Anchored = true})
			table.insert(cols, {Part = d.part, CanCollide = d.role ~= "stink"})
			if d.role ~= "stink" then
				table.insert(meshCreate, {Part = d.part})
				table.insert(meshScale, {Part = d.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
			end
		end
	end
	parallel({
		function() send(ep, "SyncResize", resizes) end,
		function() send(ep, "SyncColor", colors) end,
		function() send(ep, "SyncMaterial", mats) end,
		function() send(ep, "SyncAnchor", anchors) end,
		function() send(ep, "SyncCollision", cols) end,
		function()
			if #meshCreate > 0 then
				send(ep, "CreateMeshes", meshCreate)
				send(ep, "SyncMesh", meshScale)
			end
		end,
	}, 6)
	for _, d in ipairs(descs) do
		if d.part then
			if d.role == "stink" then
				table.insert(slot.stink, {part = d.part, angle = d.angle})
			else
				table.insert(slot.poop, {part = d.part, rel = d.rel, r = d.r, eye = d.role == "eye"})
			end
		end
	end
	return slot
end

----------------------------------------------------------------
-- SPLAT: scatter small particles outward on impact
----------------------------------------------------------------
local function scatterSplats(ep, landPos, rayParams, count, stay, sizeMul)
	if #P.splatParts == 0 then return end
	count = count or SPLAT_COUNT
	sizeMul = sizeMul or 1
	local col = modeColor()
	local active = {}
	for i = 1, count do
		local idx = P.splatNext
		P.splatNext = P.splatNext % #P.splatParts + 1
		local sp = P.splatParts[idx]
		if sp then
			local angle = math.random() * math.pi * 2
			local spd = SPLAT_OUT * (0.6 + math.random() * 0.8)
			table.insert(active, {
				part = sp.part,
				pos = landPos + V(0, 0.3, 0),
				vel = V(math.cos(angle) * spd, SPLAT_UP * (0.7 + math.random() * 0.6), math.sin(angle) * spd),
				landed = false,
				landT = 0,
			})
		end
	end
	if #active == 0 then return end

	local showMats, showCols, showMesh = {}, {}, {}
	for _, a in ipairs(active) do
		table.insert(showMats, {Part = a.part, Material = Enum.Material.SmoothPlastic, Transparency = 0})
		table.insert(showCols, {Part = a.part, Color = col})
		table.insert(showMesh, {Part = a.part, MeshType = Enum.MeshType.Sphere, Scale = V(sizeMul, sizeMul, sizeMul)})
	end
	fire(ep, "SyncColor", showCols)
	fire(ep, "SyncMaterial", showMats)
	fire(ep, "SyncMesh", showMesh)

	local t = 0
	while t < 3 do
		local dt = task.wait()
		t = t + dt
		local moves = {}
		local allDone = true
		for _, a in ipairs(active) do
			if not a.landed then
				a.vel = a.vel - V(0, GRAVITY * dt, 0)
				local prev = a.pos
				a.pos = prev + a.vel * dt
				local ray = workspace:Raycast(prev, a.pos - prev, rayParams)
				if ray then
					-- flatten onto the ground where it lands so it reads as a splat, not a ball
					a.pos = ray.Position + V(0, SPLAT_SIZE * 0.5, 0)
					a.landed = true
					a.landT = t
					fire(ep, "SyncMesh", {{Part = a.part, MeshType = Enum.MeshType.Sphere, Scale = V(sizeMul * 1.6, sizeMul * 0.4, sizeMul * 1.6)}})
				end
				table.insert(moves, {Part = a.part, CFrame = CF(a.pos)})
				allDone = false
			elseif t - a.landT < 1.5 then
				allDone = false
			end
		end
		if #moves > 0 then fire(ep, "SyncMove", moves) end
		if allDone then break end
	end

	-- stay = leave the bits lying where they fell (the pool recycles them as new shots land)
	if stay then return end

	local parkMoves, hideMats = {}, {}
	for _, a in ipairs(active) do
		table.insert(parkMoves, {Part = a.part, CFrame = PARK})
		table.insert(hideMats, {Part = a.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
	end
	pcall(function()
		ep:InvokeServer("SyncMove", parkMoves)
		ep:InvokeServer("SyncMaterial", hideMats)
	end)
end

----------------------------------------------------------------
-- SPILL: flat puddle on the ground where a shot lands
----------------------------------------------------------------
local function makeSpill(ep, landPos, normal)
	if #P.spillParts == 0 then return end
	local idx = P.spillNext
	P.spillNext = P.spillNext % #P.spillParts + 1
	local sp = P.spillParts[idx]
	if not sp then return end
	local part = sp.part
	local col = modeColor()
	local rad = SPILL_RADIUS
	if P.mode == "PEE" then rad = SPILL_PEE_RAD
	elseif P.mode == "POOP" then rad = SPILL_RADIUS * 1.7 end
	-- lay flat on the surface (align the part's up axis with the surface normal)
	normal = normal or V(0, 1, 0)
	local up = normal.Magnitude > 1e-3 and normal.Unit or V(0, 1, 0)
	local fwd = math.abs(up.Y) > 0.99 and V(1, 0, 0) or up:Cross(V(0, 1, 0)).Unit
	local rightv = up:Cross(fwd).Unit
	fwd = rightv:Cross(up).Unit
	local cf = CFrame.fromMatrix(landPos + up * (SPILL_FLAT * 0.5 + 0.05), rightv, up, -fwd)

	fire(ep, "SyncColor", {{Part = part, Color = col}})
	fire(ep, "SyncMove", {{Part = part, CFrame = cf}})
	fire(ep, "SyncMaterial", {{Part = part, Material = Enum.Material.SmoothPlastic, Transparency = 0}})

	task.spawn(function()
		-- quick grow
		local gsteps = 6
		for i = 1, gsteps do
			local k = i / gsteps
			fire(ep, "SyncMesh", {{Part = part, MeshType = Enum.MeshType.Sphere, Scale = V(rad * k, SPILL_FLAT, rad * k)}})
			task.wait(0.03)
		end
		task.wait(SPILL_LIFE)
		-- fade out
		local fsteps = 10
		for i = 1, fsteps do
			fire(ep, "SyncMaterial", {{Part = part, Material = Enum.Material.SmoothPlastic, Transparency = i / fsteps}})
			task.wait(0.08)
		end
		pcall(function()
			ep:InvokeServer("SyncMove", {{Part = part, CFrame = PARK}})
			ep:InvokeServer("SyncMaterial", {{Part = part, Material = Enum.Material.SmoothPlastic, Transparency = 1}})
		end)
	end)
end

-- white ForceField shockwave sphere that expands from the landing point
local function makeBlast(ep, landPos, radius)
	if #P.blastParts == 0 then return end
	local idx = P.blastNext
	P.blastNext = P.blastNext % #P.blastParts + 1
	local bp = P.blastParts[idx]
	if not bp then return end
	local part = bp.part
	radius = radius or SPLAT_RADIUS
	local center = landPos + V(0, radius * 0.4, 0)
	fire(ep, "SyncMove", {{Part = part, CFrame = CF(center)}})
	fire(ep, "SyncMesh", {{Part = part, MeshType = Enum.MeshType.Sphere, Scale = V(0.2, 0.2, 0.2)}})
	fire(ep, "SyncMaterial", {{Part = part, Material = Enum.Material.ForceField, Transparency = 0.2}})

	task.spawn(function()
		local t = 0
		while t < BLAST_TIME do
			local dt = task.wait()
			t = t + dt
			local k = math.min(t / BLAST_TIME, 1)
			local dia = 2 * radius * k
			fire(ep, "SyncMesh", {{Part = part, MeshType = Enum.MeshType.Sphere, Scale = V(dia, dia, dia)}})
			fire(ep, "SyncMaterial", {{Part = part, Material = Enum.Material.ForceField, Transparency = 0.2 + 0.8 * k}})
		end
		pcall(function()
			ep:InvokeServer("SyncMove", {{Part = part, CFrame = PARK}})
			ep:InvokeServer("SyncMaterial", {{Part = part, Material = Enum.Material.ForceField, Transparency = 1}})
		end)
	end)
end

----------------------------------------------------------------
-- DECAY: your own builds only
----------------------------------------------------------------
ENV.PoopPainted = ENV.PoopPainted or setmetatable({}, {__mode = "k"})
local painted = ENV.PoopPainted
local decaying = {}

local function isMine(p)
	local tag = p:FindFirstChild("RRPartOwner")
	return tag ~= nil and tag.Value == plr.Name and not painted[p] and p.Color:ToHex() ~= BROWN:ToHex()
end

local function decayParts(ep, parts, decayTime)
	decayTime = decayTime or DECAY_TIME
	local anchors, resizes, meshCreate, meshes, colors = {}, {}, {}, {}, {}
	for _, p in ipairs(parts) do
		decaying[p] = true
		table.insert(anchors, {Part = p, Anchored = true})
		table.insert(resizes, {Part = p, Size = p.Size * TINY, CFrame = p.CFrame})
		if not p:FindFirstChildWhichIsA("DataModelMesh") then table.insert(meshCreate, {Part = p}) end
		table.insert(meshes, {Part = p, MeshType = Enum.MeshType.Brick, Scale = Vector3.one / TINY})
		table.insert(colors, {Part = p, Color = modeColor()})
	end
	noShadow(parts)
	send(ep, "SyncAnchor", anchors)
	send(ep, "SyncResize", resizes)
	if #meshCreate > 0 then send(ep, "CreateMeshes", meshCreate) end
	send(ep, "SyncMesh", meshes)
	send(ep, "SyncColor", colors)
	local steps = 20
	for i = 0, steps do
		local mats = {}
		for _, p in ipairs(parts) do
			if p.Parent then table.insert(mats, {Part = p, Material = Enum.Material.CorrodedMetal, Transparency = i / steps}) end
		end
		if #mats > 0 then fire(ep, "SyncMaterial", mats) end
		task.wait(decayTime / steps)
	end
	local left = {}
	for _, p in ipairs(parts) do
		decaying[p] = nil
		if p.Parent then table.insert(left, p) end
	end
	if #left > 0 then fire(ep, "Remove", left) end
end

----------------------------------------------------------------
-- COLOR NEARBY
----------------------------------------------------------------
local function colorNearby(ep, landPos, radius)
	radius = radius or SPLAT_RADIUS
	local col = modeColor()
	local ok, found = pcall(function() return workspace:GetPartBoundsInRadius(landPos, radius) end)
	if not ok or not found then return end

	local ownSet = {}
	for _, slot in ipairs(P.slots) do
		for _, pc in ipairs(slot.poop) do ownSet[pc.part] = true end
		for _, sc in ipairs(slot.stink) do ownSet[sc.part] = true end
	end
	for _, sp in ipairs(P.splatParts) do ownSet[sp.part] = true end
	for _, pp in ipairs(P.peeParts) do ownSet[pp.part] = true end
	for _, sp in ipairs(P.spillParts) do ownSet[sp.part] = true end
	for _, bp in ipairs(P.blastParts) do ownSet[bp.part] = true end
	for _, c in ipairs(P.chasers) do for _, p in ipairs(c.parts) do ownSet[p] = true end end

	local worldParts, mine = {}, {}
	local charLimbs = {}
	local myChar = plr.Character

	for _, p in ipairs(found) do
		if not p:IsA("BasePart") then continue end
		if ownSet[p] or decaying[p] then continue end
		if p == workspace.Terrain then continue end
		if p:IsDescendantOf(workspace.Terrain) then continue end

		local ancestor = p.Parent
		local char = nil
		while ancestor and ancestor ~= workspace do
			if ancestor:FindFirstChildOfClass("Humanoid") then
				char = ancestor
				break
			end
			ancestor = ancestor.Parent
		end

		if char then
			if char == myChar then continue end
			if p.Name == "HumanoidRootPart" then continue end
			if not charLimbs[char] then charLimbs[char] = {} end
			table.insert(charLimbs[char], p)
		elseif isMine(p) then
			table.insert(mine, p)
		else
			painted[p] = true
			table.insert(worldParts, p)
		end
	end

	if #mine > 0 then task.spawn(decayParts, ep, mine) end

	if #worldParts > 0 then
		task.spawn(function()
			pcall(function()
				local group = ep:InvokeServer("CreateGroup", worldParts, "Splat", workspace)
				if group and group.Parent then
					ep:InvokeServer("Ungroup", {group})
				end
				claimOwnership(worldParts)
				decayParts(ep, worldParts)
			end)
		end)
	end

	for char, limbs in pairs(charLimbs) do
		pcall(function()
			ep:InvokeServer("CreateGroup", limbs, "Pooped", char)
			task.wait(0.1)
			claimOwnership(limbs)
			noShadow(limbs)
			local clrs = {}
			for _, p in ipairs(limbs) do
				table.insert(clrs, {Part = p, Color = col})
			end
			send(ep, "SyncColor", clrs)
		end)
	end
end

----------------------------------------------------------------
-- LAUNCH: throw poop upward with tumbling, detect landing
----------------------------------------------------------------
local function playPoint()
	pcall(function()
		local char = plr.Character
		if not char then return end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		local animator = hum:FindFirstChildOfClass("Animator")
		if not animator then return end
		local anim = Instance.new("Animation")
		anim.AnimationId = hum.RigType == Enum.HumanoidRigType.R15 and POINT_R15 or POINT_R6
		local track = animator:LoadAnimation(anim)
		track.Priority = Enum.AnimationPriority.Action
		track:Play()
		task.delay(1.2, function() pcall(function() track:Stop() end) end)
	end)
end

-- every pool part, so projectiles never raycast-hit their own kind midair
local function allPoolParts()
	local t = {}
	for _, slot in ipairs(P.slots) do
		for _, pc in ipairs(slot.poop) do table.insert(t, pc.part) end
		for _, sc in ipairs(slot.stink) do table.insert(t, sc.part) end
	end
	for _, sp in ipairs(P.splatParts) do table.insert(t, sp.part) end
	for _, pp in ipairs(P.peeParts) do table.insert(t, pp.part) end
	for _, sp in ipairs(P.spillParts) do table.insert(t, sp.part) end
	for _, bp in ipairs(P.blastParts) do table.insert(t, bp.part) end
	for _, c in ipairs(P.chasers) do for _, p in ipairs(c.parts) do table.insert(t, p) end end
	return t
end

local summonChaser  -- defined below; forward-declared so dropOne can spawn goblins

local function dropOne()
	local ep, err = getEndpoint()
	if not ep then setStatus(err) return end
	if #P.slots == 0 then
		setStatus("Setting up...")
		if not buildPool() then return end
	end
	local char = plr.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then setStatus("No character") return end
	task.spawn(playPoint)

	local look = hrp.CFrame.LookVector
	look = V(look.X, 0, look.Z)
	look = (look.Magnitude > 1e-3 and look.Unit or V(0, 0, -1))
	local startPos = hrp.Position - look * BEHIND + V(0, 1, 0)

	local launchUp = P.mode == "DIARRHEA" and DIA_LAUNCH_UP or LAUNCH_UP
	local launchFwd = P.mode == "DIARRHEA" and DIA_LAUNCH_FWD or LAUNCH_FWD
	local spread = P.mode == "DIARRHEA" and 6 or 0
	local spreadOff = V((math.random() - 0.5) * spread, 0, (math.random() - 0.5) * spread)
	local vel = look * launchFwd + V(0, launchUp, 0) + spreadOff

	local slot = P.slots[P.next]
	P.next = P.next + 1

	local showMats = {}
	for _, pc in ipairs(slot.poop) do
		table.insert(showMats, {Part = pc.part, Material = Enum.Material.SmoothPlastic, Transparency = 0})
	end
	fire(ep, "SyncMaterial", showMats)
	slot.active = true

	task.spawn(function()
		local pos = startPos
		local t = 0
		local spinAngle = math.random() * math.pi * 2
		local ax = V(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5)
		ax = ax.Magnitude > 1e-3 and ax.Unit or V(1, 0, 0)

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		local exclude = allPoolParts()
		if plr.Character then table.insert(exclude, plr.Character) end
		rayParams.FilterDescendantsInstances = exclude

		while true do
			local dt = task.wait()
			t = t + dt
			vel = vel - V(0, GRAVITY * dt, 0)
			local prev = pos
			pos = prev + vel * dt
			spinAngle = spinAngle + TUMBLE_SPEED * dt

			local ray = workspace:Raycast(prev, pos - prev, rayParams)

			local tumble = CFrame.fromAxisAngle(ax, spinAngle)
			local center = CF(pos) * tumble
			local moves = {}
			for _, pc in ipairs(slot.poop) do
				table.insert(moves, {Part = pc.part, CFrame = center * pc.rel})
			end
			fire(ep, "SyncMove", moves)

			if ray then
				local landPos = ray.Position
				local landCF = CF(landPos)
				local finalMoves = {}
				for _, pc in ipairs(slot.poop) do
					table.insert(finalMoves, {Part = pc.part, CFrame = landCF * pc.rel})
				end
				fire(ep, "SyncMove", finalMoves)

				if P.stinkOn and P.mode ~= "PEE" then animateStink(ep, slot, landCF) end
				if P.mode == "DIARRHEA" then
					task.spawn(function() scatterSplats(ep, landPos, rayParams, DIA_SPLAT_COUNT) end)
					task.spawn(function() colorNearby(ep, landPos, DIA_SPLAT_RADIUS) end)
					-- rarely a small poop goblin crawls out and chases someone
					if math.random() < 0.12 then
						task.spawn(function() summonChaser({fromPos = landPos, size = CHASER_SIZE * 0.55, speed = CHASE_SPEED * 0.8}) end)
					end
				else
					-- normal poop: more, bigger bits that stay
					task.spawn(function() scatterSplats(ep, landPos, rayParams, POOP_SPLAT_COUNT, POOP_SPLAT_STAY, POOP_SPLAT_MUL) end)
					task.spawn(function() colorNearby(ep, landPos, SPLAT_RADIUS) end)
				end
				local blastRad = P.mode == "DIARRHEA" and DIA_SPLAT_RADIUS or SPLAT_RADIUS
				task.spawn(function() makeBlast(ep, landPos, blastRad) end)
				task.spawn(function() makeSpill(ep, landPos, ray.Normal) end)
				break
			end

			if t > 5 then break end
		end
	end)

	task.spawn(function()
		local newSlot = buildOneSlot(ep)
		if newSlot then table.insert(P.slots, newSlot) end
	end)
end

----------------------------------------------------------------
-- PEE: rapid yellow stream forward
----------------------------------------------------------------
local function firePeeDrop()
	local ep, err = getEndpoint()
	if not ep then return end
	if #P.peeParts == 0 then
		if #P.slots == 0 then
			setStatus("Setting up...")
			if not buildPool() then return end
		end
	end
	if #P.peeParts == 0 then return end

	local char = plr.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end

	local look = hrp.CFrame.LookVector
	look = V(look.X, 0, look.Z)
	look = (look.Magnitude > 1e-3 and look.Unit or V(0, 0, -1))
	local right = V(-look.Z, 0, look.X)
	-- HRP center sits at chest height; drop ~1.2 studs so pee leaves from the waist/crotch
	local startPos = hrp.Position + look * 0.8 + V(0, -1.2, 0)

	local idx = P.peeNext
	P.peeNext = P.peeNext % #P.peeParts + 1
	local pp = P.peeParts[idx]
	if not pp then return end

	local spreadX = (math.random() - 0.5) * PEE_SPREAD
	local spreadY = (math.random() - 0.5) * PEE_SPREAD * 0.3
	local vel = look * PEE_FWD + V(0, PEE_UP + spreadY, 0) + right * spreadX

	fire(ep, "SyncMaterial", {{Part = pp.part, Material = Enum.Material.Neon, Transparency = 0}})

	task.spawn(function()
		local pos = startPos
		local t = 0

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		local exclude = allPoolParts()
		if plr.Character then table.insert(exclude, plr.Character) end
		rayParams.FilterDescendantsInstances = exclude

		while t < 3 do
			local dt = task.wait()
			t = t + dt
			vel = vel - V(0, GRAVITY * 0.6 * dt, 0)
			local prev = pos
			pos = prev + vel * dt
			local ray = workspace:Raycast(prev, pos - prev, rayParams)
			fire(ep, "SyncMove", {{Part = pp.part, CFrame = CF(pos)}})

			if ray then
				local landPos = ray.Position
				fire(ep, "SyncMove", {{Part = pp.part, CFrame = CF(landPos)}})
				task.spawn(function() colorNearby(ep, landPos, PEE_RADIUS) end)
				task.spawn(function() makeSpill(ep, landPos, ray.Normal) end)
				task.wait(0.3)
				break
			end
		end

		pcall(function()
			ep:InvokeServer("SyncMove", {{Part = pp.part, CFrame = PARK}})
			ep:InvokeServer("SyncMaterial", {{Part = pp.part, Material = Enum.Material.Neon, Transparency = 1}})
		end)
	end)
end

----------------------------------------------------------------
-- CHASING POOP: rolls toward the nearest player, deletes builds in
-- its path, and brown-paints the target's limbs when it reaches them.
-- Visual/cosmetic only: it never grabs, flings, or moves a player.
----------------------------------------------------------------
-- a chaser = one brown body sphere + two eyes (a little "poop goblin")
local function buildChasers(ep)
	if #P.chasers > 0 then return true end
	local descs = {}
	for i = 1, CHASER_POOL do
		descs[i] = {}
		descs[i].body = nil
		descs[i].e1 = nil
		descs[i].e2 = nil
	end
	local jobs, flat = {}, {}
	for i = 1, CHASER_POOL do
		for _, role in ipairs({"body", "e1", "e2"}) do
			local entry = {ci = i, role = role}
			table.insert(flat, entry)
			table.insert(jobs, function() entry.part = ep:InvokeServer("CreatePart", "Normal", PARK, workspace) end)
		end
	end
	parallel(jobs, #jobs)
	local allParts = {}
	for _, e in ipairs(flat) do if e.part then table.insert(allParts, e.part) end end
	if #allParts == 0 then return false end
	claimOwnership(allParts)
	local resizes, colors, mats, anchors, cols, meshC, meshS = {}, {}, {}, {}, {}, {}, {}
	for _, e in ipairs(flat) do
		if e.part then
			local body = e.role == "body"
			local sz = body and CHASER_SIZE or CHASER_SIZE * 0.22
			table.insert(resizes, {Part = e.part, Size = V(sz, sz, sz), CFrame = PARK})
			table.insert(colors, {Part = e.part, Color = body and BROWN or Color3.new(0, 0, 0)})
			table.insert(mats, {Part = e.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
			table.insert(anchors, {Part = e.part, Anchored = true})
			table.insert(cols, {Part = e.part, CanCollide = false})
			table.insert(meshC, {Part = e.part})
			table.insert(meshS, {Part = e.part, MeshType = Enum.MeshType.Sphere, Scale = Vector3.one})
		end
	end
	parallel({
		function() send(ep, "SyncResize", resizes) end,
		function() send(ep, "SyncColor", colors) end,
		function() send(ep, "SyncMaterial", mats) end,
		function() send(ep, "SyncAnchor", anchors) end,
		function() send(ep, "SyncCollision", cols) end,
		function() send(ep, "CreateMeshes", meshC); send(ep, "SyncMesh", meshS) end,
	}, 6)
	noShadow(allParts)
	P.chasers = {}
	for i = 1, CHASER_POOL do P.chasers[i] = {parts = {}, active = false} end
	for _, e in ipairs(flat) do
		if e.part then
			local c = P.chasers[e.ci]
			c[e.role] = e.part
			table.insert(c.parts, e.part)
		end
	end
	return true
end

local function chaserPartsSet()
	local s = {}
	for _, c in ipairs(P.chasers) do
		for _, p in ipairs(c.parts) do s[p] = true end
	end
	return s
end

-- nearest OTHER player's character + HRP
local function nearestTarget(fromPos)
	local best, bestD = nil, math.huge
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= plr and other.Character then
			local hrp = other.Character:FindFirstChild("HumanoidRootPart")
			local hum = other.Character:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 then
				local d = (hrp.Position - fromPos).Magnitude
				if d < bestD then best, bestD = other, d end
			end
		end
	end
	return best
end

-- paint a character's limbs brown (never HRP), cosmetic only
local function paintTarget(ep, char)
	local limbs = {}
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then table.insert(limbs, p) end
	end
	if #limbs == 0 then return end
	pcall(function()
		ep:InvokeServer("CreateGroup", limbs, "Pooped", char)
		task.wait(0.1)
		claimOwnership(limbs)
		noShadow(limbs)
		local clrs = {}
		for _, p in ipairs(limbs) do table.insert(clrs, {Part = p, Color = BROWN}) end
		send(ep, "SyncColor", clrs)
	end)
end

function summonChaser(opts)
	opts = opts or {}
	local ep, err = getEndpoint()
	if not ep then setStatus(err) return end
	if #P.slots == 0 then
		setStatus("Setting up...")
		if not buildPool() then return end
	end
	if not buildChasers(ep) then setStatus("No chaser parts") return end

	local char = plr.Character
	local myHrp = char and char:FindFirstChild("HumanoidRootPart")
	local origin = opts.fromPos or (myHrp and myHrp.Position) or V(0, 10, 0)

	local target = nearestTarget(origin)
	if not target then setStatus("No one to chase") return end

	-- grab a free chaser
	local c
	for _, cc in ipairs(P.chasers) do if not cc.active then c = cc break end end
	if not c then setStatus("All chasers are out") return end
	c.active = true

	local size = opts.size or CHASER_SIZE
	local speed = opts.speed or CHASE_SPEED
	local scale = size / CHASER_SIZE

	-- resize for this run (goblins are smaller) + show
	local showMats, showMesh = {}, {}
	for _, p in ipairs(c.parts) do
		table.insert(showMats, {Part = p, Material = Enum.Material.SmoothPlastic, Transparency = 0})
		local body = (p == c.body)
		table.insert(showMesh, {Part = p, MeshType = Enum.MeshType.Sphere, Scale = V(scale, scale, scale) * (body and 1 or 0.22)})
	end
	fire(ep, "SyncMaterial", showMats)
	fire(ep, "SyncMesh", showMesh)

	setStatus("Chasing " .. target.Name .. "!")

	task.spawn(function()
		local pos = origin + V(0, size * 0.5, 0)
		local dir = V(0, 0, -1)
		local eaten = setmetatable({}, {__mode = "k"})
		local chaserSet = chaserPartsSet()
		local t = 0
		while t < CHASE_TIME and c.active do
			local dt = task.wait()
			t = t + dt
			local tc = target.Character
			local hrp = tc and tc:FindFirstChild("HumanoidRootPart")
			local hum = tc and tc:FindFirstChildOfClass("Humanoid")
			if not hrp or not hum or hum.Health <= 0 then break end

			local want = (hrp.Position - pos)
			local dist = want.Magnitude
			if dist < CHASE_CATCH then
				paintTarget(ep, tc)
				break
			end
			-- home toward target (smooth turn)
			local wantDir = want.Unit
			dir = (dir + (wantDir - dir) * math.clamp(CHASE_TURN * dt, 0, 1))
			dir = dir.Magnitude > 1e-3 and dir.Unit or wantDir
			pos = pos + dir * speed * dt

			-- move the goblin (eyes face travel direction)
			local faceCF = CFrame.lookAt(pos, pos + dir)
			local moves = { {Part = c.body, CFrame = CF(pos)} }
			if c.e1 then table.insert(moves, {Part = c.e1, CFrame = faceCF * CF(-0.28 * size, 0.12 * size, -0.42 * size)}) end
			if c.e2 then table.insert(moves, {Part = c.e2, CFrame = faceCF * CF(0.28 * size, 0.12 * size, -0.42 * size)}) end
			fire(ep, "SyncMove", moves)

			-- eat builds in its path
			local ok, found = pcall(function() return workspace:GetPartBoundsInRadius(pos, CHASE_EAT_RAD) end)
			if ok and found then
				local batch = {}
				for _, bp in ipairs(found) do
					if bp:IsA("BasePart") and not eaten[bp] and not decaying[bp]
						and bp ~= workspace.Terrain and not bp:IsDescendantOf(workspace.Terrain)
						and not chaserSet[bp] then
						-- skip our own pool parts
						local ours = false
						for _, c2 in ipairs(P.chasers) do for _, pp in ipairs(c2.parts) do if pp == bp then ours = true end end end
						-- skip any character (bodies are only painted at the end, never deleted)
						local inChar = bp:FindFirstAncestorOfClass("Model") and bp:FindFirstAncestorOfClass("Model"):FindFirstChildOfClass("Humanoid")
						if not ours and not inChar then
							eaten[bp] = true
							table.insert(batch, bp)
						end
					end
				end
				if #batch > 0 then
					task.spawn(function()
						pcall(function()
							local g = ep:InvokeServer("CreateGroup", batch, "Eaten", workspace)
							if g and g.Parent then ep:InvokeServer("Ungroup", {g}) end
							claimOwnership(batch)
							decayParts(ep, batch, CHASE_DECAY_T)
						end)
					end)
				end
			end
		end

		-- despawn
		c.active = false
		pcall(function()
			local hide = {}
			for _, p in ipairs(c.parts) do table.insert(hide, {Part = p, Material = Enum.Material.SmoothPlastic, Transparency = 1}) end
			ep:InvokeServer("SyncMaterial", hide)
			local park = {}
			for _, p in ipairs(c.parts) do table.insert(park, {Part = p, CFrame = PARK}) end
			ep:InvokeServer("SyncMove", park)
		end)
		if P.onStatus then setStatus("Ready. Press P, click, or tap.") end
	end)
end

----------------------------------------------------------------
-- HOLD-TO-FIRE loop
----------------------------------------------------------------
local holdThread = nil
local function startHold()
	if not P.enabled then return end
	if P.holding then return end
	P.holding = true
	holdThread = task.spawn(function()
		while P.holding do
			if P.mode == "PEE" then
				firePeeDrop()
				task.wait(PEE_RATE)
			elseif P.mode == "DIARRHEA" then
				dropOne()
				task.wait(DIA_RATE)
			else
				dropOne()
				P.holding = false
				break
			end
		end
	end)
end

local function stopHold()
	P.holding = false
end

----------------------------------------------------------------
-- PUBLIC API
----------------------------------------------------------------
function P.Drop() dropOne() end
function P.Fire()
	if P.mode == "PEE" then firePeeDrop() else dropOne() end
end
function P.HitAt(pos)
	local ep = getEndpoint()
	if ep then colorNearby(ep, pos) end
end
function P.Summon(opts) summonChaser(opts) end
function P.SetMode(m)
	m = string.upper(m or "POOP")
	if m == "PEE" or m == "DIARRHEA" or m == "POOP" then
		P.mode = m
		if P.onModeChange then P.onModeChange(m) end
	end
end
function P.SetEnabled(v)
	P.enabled = v and true or false
	if not P.enabled then P.holding = false end
	if P.onEnableChange then P.onEnableChange() end
end
function P.Clear()
	local ep = getEndpoint()
	if ep then
		local moves, mats = {}, {}
		for _, slot in ipairs(P.slots) do
			if slot.active then
				for _, pc in ipairs(slot.poop) do
					table.insert(moves, {Part = pc.part, CFrame = PARK})
					table.insert(mats, {Part = pc.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
				end
				for _, sc in ipairs(slot.stink) do
					table.insert(moves, {Part = sc.part, CFrame = PARK})
					table.insert(mats, {Part = sc.part, Material = Enum.Material.ForceField, Transparency = 1})
				end
				slot.active = false
				slot.stinkGen = (slot.stinkGen or 0) + 1
			end
		end
		for _, pp in ipairs(P.peeParts) do
			table.insert(moves, {Part = pp.part, CFrame = PARK})
			table.insert(mats, {Part = pp.part, Material = Enum.Material.Neon, Transparency = 1})
		end
		for _, sp in ipairs(P.spillParts) do
			table.insert(moves, {Part = sp.part, CFrame = PARK})
			table.insert(mats, {Part = sp.part, Material = Enum.Material.SmoothPlastic, Transparency = 1})
		end
		for _, bp in ipairs(P.blastParts) do
			table.insert(moves, {Part = bp.part, CFrame = PARK})
			table.insert(mats, {Part = bp.part, Material = Enum.Material.ForceField, Transparency = 1})
		end
		if #moves > 0 then
			pcall(function()
				ep:InvokeServer("SyncMove", moves)
				ep:InvokeServer("SyncMaterial", mats)
			end)
		end
	end
	setStatus("Cleared.")
end
function P.Destroy()
	P.holding = false
	local ep = getEndpoint()
	if ep then
		local all = {}
		for _, slot in ipairs(P.slots) do
			for _, pc in ipairs(slot.poop) do table.insert(all, pc.part) end
			for _, sc in ipairs(slot.stink) do table.insert(all, sc.part) end
		end
		for _, sp in ipairs(P.splatParts) do table.insert(all, sp.part) end
		for _, pp in ipairs(P.peeParts) do table.insert(all, pp.part) end
		for _, sp in ipairs(P.spillParts) do table.insert(all, sp.part) end
		for _, bp in ipairs(P.blastParts) do table.insert(all, bp.part) end
		for _, c in ipairs(P.chasers) do for _, p in ipairs(c.parts) do table.insert(all, p) end end
		if #all > 0 then pcall(function() ep:InvokeServer("Remove", all) end) end
	end
	P.slots = {}
	P.splatParts = {}
	P.peeParts = {}
	P.spillParts = {}
	P.blastParts = {}
	for _, c in ipairs(P.chasers) do c.active = false end
	P.chasers = {}
	if P.gui then pcall(function() P.gui:Destroy() end) end
	if P.conn then P.conn:Disconnect() end
	if P.touchConn then P.touchConn:Disconnect() end
end
P.Remove = P.Destroy

----------------------------------------------------------------
-- GUI
----------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn = "PoopGui", false
pcall(function() gui.Parent = gethui and gethui() or game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = plr:WaitForChild("PlayerGui") end
P.gui = gui

local frame = Instance.new("Frame")
frame.Size, frame.Position = UDim2.fromOffset(170, 248), UDim2.new(0, 20, 0.5, -124)
frame.BackgroundColor3, frame.BorderSizePixel, frame.Active, frame.Draggable = Color3.fromRGB(24, 26, 30), 0, true, true
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size, title.Position, title.BackgroundTransparency = UDim2.new(1, -20, 0, 24), UDim2.fromOffset(10, 6), 1
title.Font, title.TextSize, title.TextColor3, title.TextXAlignment = Enum.Font.GothamBlack, 16, Color3.fromRGB(150, 110, 60), Enum.TextXAlignment.Left
title.Text = "POOP"
title.Parent = frame

local statusLbl = Instance.new("TextLabel")
statusLbl.Size, statusLbl.Position, statusLbl.BackgroundTransparency = UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 214), 1
statusLbl.Font, statusLbl.TextSize, statusLbl.TextColor3 = Enum.Font.Code, 11, Color3.fromRGB(180, 180, 190)
statusLbl.TextWrapped, statusLbl.TextXAlignment = true, Enum.TextXAlignment.Left
statusLbl.Text = "Press P, click, or tap."
statusLbl.Parent = frame
P.onStatus = function(s) statusLbl.Text = s end

local MODES = {"POOP", "PEE", "DIARRHEA"}
local MODE_COLORS = {
	POOP = Color3.fromRGB(110, 75, 40),
	PEE = Color3.fromRGB(180, 170, 40),
	DIARRHEA = Color3.fromRGB(70, 45, 20),
}

-- button() uses Activated (fires for mouse click AND touch tap; more reliable than MouseButton1Click)
local function button(text, x, y, w, color, fn)
	local b = Instance.new("TextButton")
	b.Size, b.Position = UDim2.fromOffset(w, 32), UDim2.fromOffset(x, y)
	b.BackgroundColor3, b.Text, b.Font, b.TextSize, b.TextColor3 = color, text, Enum.Font.GothamBold, 13, Color3.new(1, 1, 1)
	b.AutoButtonColor = true
	b.Active = true
	b.Parent = frame
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
	b.Activated:Connect(fn)
	b.MouseButton1Click:Connect(fn)  -- belt and suspenders
	return b
end

local modeBtn, touchBtn

-- single source of truth: set the mode everywhere
local function applyMode(m)
	m = string.upper(m or "POOP")
	if m ~= "POOP" and m ~= "PEE" and m ~= "DIARRHEA" then return end
	P.mode = m
	if modeBtn then
		modeBtn.Text = "MODE: " .. m
		modeBtn.BackgroundColor3 = MODE_COLORS[m]
	end
	if touchBtn then touchBtn.BackgroundColor3 = MODE_COLORS[m] end
	title.Text = m
	title.TextColor3 = MODE_COLORS[m]
end
P.onModeChange = applyMode

local function cycleMode()
	local idx = 1
	for i, v in ipairs(MODES) do if v == P.mode then idx = i break end end
	applyMode(MODES[idx % #MODES + 1])
end

modeBtn = button("MODE: POOP", 10, 36, 150, MODE_COLORS.POOP, cycleMode)

button("DROP", 10, 72, 150, Color3.fromRGB(90, 70, 50), function()
	if not P.enabled then return end
	if P.mode == "PEE" then firePeeDrop() else task.spawn(dropOne) end
end)
button("CLEAR", 10, 108, 72, Color3.fromRGB(150, 50, 50), function() P.Clear() end)
local stinkBtn
stinkBtn = button("STINK: ON", 88, 108, 72, Color3.fromRGB(90, 130, 70), function()
	P.stinkOn = not P.stinkOn
	stinkBtn.Text = P.stinkOn and "STINK: ON" or "STINK: OFF"
end)
stinkBtn.TextSize = 10

local enableBtn
enableBtn = button("ENABLED: ON", 10, 144, 150, Color3.fromRGB(70, 140, 70), function()
	P.enabled = not P.enabled
	if not P.enabled then P.holding = false end
	enableBtn.Text = P.enabled and "ENABLED: ON" or "ENABLED: OFF"
	enableBtn.BackgroundColor3 = P.enabled and Color3.fromRGB(70, 140, 70) or Color3.fromRGB(110, 60, 60)
end)
P.onEnableChange = function()
	if not enableBtn then return end
	enableBtn.Text = P.enabled and "ENABLED: ON" or "ENABLED: OFF"
	enableBtn.BackgroundColor3 = P.enabled and Color3.fromRGB(70, 140, 70) or Color3.fromRGB(110, 60, 60)
end

button("SUMMON CHASER (G)", 10, 180, 150, Color3.fromRGB(120, 80, 150), function()
	task.spawn(function() summonChaser() end)
end).TextSize = 11

----------------------------------------------------------------
-- MOBILE TOUCH BUTTONS (fire + mode)
----------------------------------------------------------------
local isMobile = UIS.TouchEnabled
if isMobile then
	touchBtn = Instance.new("TextButton")
	touchBtn.Size = UDim2.fromOffset(120, 120)
	touchBtn.Position = UDim2.new(0.5, -60, 1, -150)
	touchBtn.BackgroundColor3 = MODE_COLORS[P.mode]
	touchBtn.BackgroundTransparency = 0.3
	touchBtn.Text = "FIRE"
	touchBtn.Font = Enum.Font.GothamBlack
	touchBtn.TextSize = 24
	touchBtn.TextColor3 = Color3.new(1, 1, 1)
	touchBtn.Active = true
	touchBtn.Parent = gui
	Instance.new("UICorner", touchBtn).CornerRadius = UDim.new(0.5, 0)
	touchBtn.MouseButton1Down:Connect(function() startHold() end)
	touchBtn.MouseButton1Up:Connect(function() stopHold() end)

	-- mode switch button for mobile (above the fire button)
	local mTouch = Instance.new("TextButton")
	mTouch.Size = UDim2.fromOffset(120, 40)
	mTouch.Position = UDim2.new(0.5, -60, 1, -200)
	mTouch.BackgroundColor3 = MODE_COLORS[P.mode]
	mTouch.BackgroundTransparency = 0.3
	mTouch.Text = "MODE"
	mTouch.Font = Enum.Font.GothamBold
	mTouch.TextSize = 16
	mTouch.TextColor3 = Color3.new(1, 1, 1)
	mTouch.Active = true
	mTouch.Parent = gui
	Instance.new("UICorner", mTouch).CornerRadius = UDim.new(0, 10)
	mTouch.Activated:Connect(cycleMode)
	mTouch.MouseButton1Click:Connect(cycleMode)
end

----------------------------------------------------------------
-- INPUT: P or left click = fire (hold for pee/diarrhea), M = cycle mode
----------------------------------------------------------------
P.conn = UIS.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.M then
		cycleMode()
		return
	end
	if input.KeyCode == Enum.KeyCode.N then
		P.SetEnabled(not P.enabled)
		return
	end
	if input.KeyCode == Enum.KeyCode.G then
		task.spawn(function() summonChaser() end)
		return
	end
	if input.KeyCode == DROP_KEY or input.UserInputType == Enum.UserInputType.MouseButton1 then
		startHold()
	end
end)

local endConn = UIS.InputEnded:Connect(function(input, gp)
	if input.KeyCode == DROP_KEY or input.UserInputType == Enum.UserInputType.MouseButton1 then
		stopHold()
	end
end)

local oldDestroy = P.Destroy
P.Destroy = function()
	P.holding = false
	if endConn then endConn:Disconnect() end
	oldDestroy()
end
P.Remove = P.Destroy

applyMode(P.mode)
