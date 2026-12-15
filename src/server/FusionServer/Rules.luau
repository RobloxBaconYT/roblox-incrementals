-- Rules: the game logic for one player's profile: stats cache, spawning, merging, auto fuser, shop.
-- Call Rules.init(FxEvent) once before use.
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local MAX = Config.MAX_TIER
local NUM_STAGES = #Config.Stages
local FxEvent -- set by init

-- Orbs below the current starting tier could never find a partner again, so lift them.
local function liftOrbs(st)
	local floor = 1 + st.lv.tier
	for _, o in st.orbs do
		if o.t < floor then o.t = floor end
	end
	if #st.orbs > 0 and st.best < floor then st.best = floor end
end

-- Stats only change when a shop level, the best unit or a stage clear changes, so cache them
-- instead of rebuilding a table for every stage every frame.
local function stageStats(pr, i)
	local s = pr.stats[i]
	if not s then
		s = Config.stats(i, pr.data.stages[i], Config.globalMult(pr.data))
		pr.stats[i] = s
	end
	return s
end

local function invalidateStats(pr)
	table.clear(pr.stats)
end

-- Orb helpers ----------------------------------------------------------
local function findOrb(st, id)
	for _, o in st.orbs do
		if o.id == id then return o end
	end
	return nil
end

local function removeOrb(st, orb)
	local idx = table.find(st.orbs, orb)
	if idx then table.remove(st.orbs, idx) end
end

-- Try a few random spots and keep the one furthest from the existing orbs, so spawns don't stack up.
local function pickSpot(st)
	local bx, by, bestGap = 0.5, 0.5, -1
	for _ = 1, 6 do
		local x = 0.07 + math.random() * 0.86
		local y = 0.12 + math.random() * 0.74
		local gap = math.huge
		for _, o in st.orbs do
			local dx, dy = (o.x - x) * 1.8, o.y - y -- the field is wider than it is tall
			gap = math.min(gap, dx * dx + dy * dy)
		end
		if gap > bestGap then bx, by, bestGap = x, y, gap end
	end
	return bx, by
end

local function trySpawn(st, stats)
	if #st.orbs >= stats.capacity then return false end
	local count = (math.random() < stats.dupChance) and 2 or 1
	for _ = 1, count do
		if #st.orbs >= stats.capacity then break end
		st.nextId += 1
		local spotX, spotY = pickSpot(st)
		table.insert(st.orbs, {
			id = st.nextId,
			t = stats.spawnTier,
			x = spotX,
			y = spotY,
		})
		if stats.spawnTier > st.best then st.best = stats.spawnTier end
	end
	return true
end

-- Merging ---------------------------------------------------------------
-- The dragged orb (a) is absorbed by the target orb (b), which keeps its id.
local function doMerge(player, pr, i, idA, idB, auto)
	local st = pr.data.stages[i]
	if idA == idB then return false end
	local oa, ob = findOrb(st, idA), findOrb(st, idB)
	if not oa or not ob or oa.t ~= ob.t then return false end

	local stats = stageStats(pr, i)
	local bonus = (oa.t + 1 < MAX and stats.catalyst > 0 and math.random() < stats.catalyst) and 1 or 0
	local nt = math.min(oa.t + 1 + bonus, MAX)
	local x, y = ob.x, ob.y
	local discovered = nt > st.best
	local justCleared = false

	removeOrb(st, oa)
	if nt >= MAX then
		removeOrb(st, ob) -- top unit gets collected
		st.tops += 1
		if not st.cleared and st.tops >= Config.Stages[i].clearTops then
			st.cleared = true
			justCleared = true
			if pr.data.unlocked < NUM_STAGES and pr.data.unlocked <= i then
				pr.data.unlocked = i + 1
				pr.metaDirty = true
			end
		end
	else
		ob.t = nt
	end

	local reward = Config.reward(nt) * stats.yield
	st.currency += reward
	st.fusions += 1
	if discovered then st.best = nt end
	if discovered or justCleared then invalidateStats(pr) end

	FxEvent:FireClient(player, i, x, y, nt, reward, {
		auto = auto, bonus = bonus > 0, discovered = discovered, cleared = justCleared, tops = st.tops,
		ox = oa.x, oy = oa.y, -- where the absorbed unit was (the client animates it for auto fusions)
	})
	pr.dirty[i] = true
	return true
end

-- Auto Fuser: merges the lowest-tier matching pair (never the orb the player is holding).
local function autoFuse(player, pr, i, st)
	local held = pr.held
	local heldId = held and held.stage == i and os.clock() < held.expires and held.id or nil
	local firstOfTier = {}
	local bestTier, bestA, bestB
	for _, o in st.orbs do
		if o.id == heldId then continue end
		local seen = firstOfTier[o.t]
		if seen then
			if not bestTier or o.t < bestTier then
				bestTier, bestA, bestB = o.t, seen.id, o.id
			end
		else
			firstOfTier[o.t] = o
		end
	end
	if bestTier then
		return doMerge(player, pr, i, bestA, bestB, true)
	end
	return false
end

-- Shop -----------------------------------------------------------------
local function doBuy(pr, i, id)
	local def = Config.ShopById[id]
	if not def then return end
	local st = pr.data.stages[i]
	local lvl = st.lv[id]
	if lvl >= def.max then return end
	local cost = Config.cost(i, def, lvl)
	if st.currency < cost then return end
	st.currency -= cost
	st.lv[id] = lvl + 1
	if id == "tier" then liftOrbs(st) end
	invalidateStats(pr)
	pr.dirty[i] = true
end

return {
	init = function(event) FxEvent = event end,
	liftOrbs = liftOrbs, stageStats = stageStats, invalidateStats = invalidateStats,
	findOrb = findOrb, trySpawn = trySpawn, doMerge = doMerge, autoFuse = autoFuse, doBuy = doBuy,
}
