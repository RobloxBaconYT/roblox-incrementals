-- Store: DataStore loading and saving with a session lock, and cleanup of saved data.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local liftOrbs = require(script.Parent:WaitForChild("Rules")).liftOrbs

local store = DataStoreService:GetDataStore("FusionIncremental_v2") -- renaming this wipes every save
local LOCK_TIMEOUT = 180 -- a lock older than this belongs to a dead server
local SERVER_ID = HttpService:GenerateGUID(false)
local NUM_STAGES = #Config.Stages
local MAX = Config.MAX_TIER

-- Turn whatever came out of the DataStore into a clean, valid profile.
local function reconcile(saved)
	local p = Config.newProfile()
	if type(saved) ~= "table" then return p end
	p.unlocked = math.clamp(math.floor(tonumber(saved.unlocked) or 1), 1, NUM_STAGES)
	for i = 1, NUM_STAGES do
		local s = type(saved.stages) == "table" and saved.stages[i]
		if type(s) == "table" then
			local d = p.stages[i]
			d.currency = math.max(tonumber(s.currency) or 0, 0)
			d.tops = math.max(math.floor(tonumber(s.tops) or 0), 0)
			d.fusions = math.max(math.floor(tonumber(s.fusions) or 0), 0)
			d.best = math.clamp(math.floor(tonumber(s.best) or 1), 1, MAX)
			d.cleared = s.cleared == true
			if type(s.lv) == "table" then
				for id in d.lv do
					d.lv[id] = math.clamp(math.floor(tonumber(s.lv[id]) or 0), 0, Config.ShopById[id].max)
				end
			end
			local maxId = 0
			if type(s.orbs) == "table" then
				for _, o in s.orbs do
					if type(o) == "table" and #d.orbs < Config.HARD_CAP then
						local id = math.max(math.floor(tonumber(o.id) or 0), 0)
						table.insert(d.orbs, {
							id = id,
							t = math.clamp(math.floor(tonumber(o.t) or 1), 1, MAX - 1),
							x = math.clamp(tonumber(o.x) or 0.5, 0.04, 0.96),
							y = math.clamp(tonumber(o.y) or 0.5, 0.06, 0.9),
						})
						maxId = math.max(maxId, id)
					end
				end
			end
			d.nextId = math.max(math.floor(tonumber(s.nextId) or 0), maxId)
			liftOrbs(d)
		end
	end
	return p
end

-- Saving ----------------------------------------------------------------
local function keyFor(userId)
	return "User_" .. userId
end

local function withRetry(fn)
	local lastErr
	for attempt = 1, 4 do
		local ok, err = pcall(fn)
		if ok then return true end
		lastErr = err
		if attempt < 4 then task.wait(2 ^ (attempt - 1)) end
	end
	return false, lastErr
end

-- Atomically lock and read a profile. Returns "ok" | "locked" | "error", savedData
local function claim(userId)
	local saved, locked
	local ok, err = withRetry(function()
		store:UpdateAsync(keyFor(userId), function(old)
			saved, locked = old, false
			local lock = type(old) == "table" and old.lock
			if type(lock) == "table" and lock.id ~= SERVER_ID and os.time() - (tonumber(lock.t) or 0) < LOCK_TIMEOUT then
				locked = true
				return nil -- another server still owns it: write nothing
			end
			local new = type(old) == "table" and old or Config.newProfile()
			new.lock = { id = SERVER_ID, t = os.time() }
			return new, { userId }
		end)
	end)
	if not ok then
		warn("[Fusion] load failed: " .. tostring(err))
		return "error"
	end
	if locked then return "locked" end
	return "ok", saved
end

-- Write a profile. `release` also gives up the session lock (leave / shutdown).
local function write(userId, pr, release)
	if not pr.canSave then return end
	while pr.saving do task.wait() end
	if pr.released or not pr.canSave then return end
	pr.saving = true
	local stolen = false
	local ok, err = withRetry(function()
		store:UpdateAsync(keyFor(userId), function(old)
			local lock = type(old) == "table" and old.lock
			if type(lock) == "table" and lock.id ~= SERVER_ID then
				stolen = true
				return nil
			end
			stolen = false
			local out = table.clone(pr.data)
			out.lock = if release then nil else { id = SERVER_ID, t = os.time() }
			return out, { userId }
		end)
	end)
	pr.saving = false
	if stolen then
		pr.canSave = false
		warn("[Fusion] another server owns " .. userId .. "; not overwriting its save")
	elseif not ok then
		warn("[Fusion] save failed for " .. userId .. ": " .. tostring(err))
	elseif release then
		pr.released = true
	end
end

return { claim = claim, write = write, reconcile = reconcile }
