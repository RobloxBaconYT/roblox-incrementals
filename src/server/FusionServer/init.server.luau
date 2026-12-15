-- FusionServer: server entry point. Owns all game state; clients only send requests.
-- Child modules:
--   Rules  spawning, merging, auto fuser, shop
--   Store  DataStore load/save with session lock
-- This file: remotes, join/leave, request validation and rate limits, main loop.
-- Shared numbers and formulas: ReplicatedStorage.Shared.Config
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Rules = require(script:WaitForChild("Rules"))
local Store = require(script:WaitForChild("Store"))
local claim, write, reconcile = Store.claim, Store.write, Store.reconcile
local stageStats, invalidateStats, findOrb = Rules.stageStats, Rules.invalidateStats, Rules.findOrb
local trySpawn, doMerge, autoFuse, doBuy = Rules.trySpawn, Rules.doMerge, Rules.autoFuse, Rules.doBuy

-- Remotes
local remotes = Instance.new("Folder")
remotes.Name = "FusionRemotes"
local StateEvent = Instance.new("RemoteEvent")
StateEvent.Name = "State" -- server -> client snapshots
StateEvent.Parent = remotes
local FxEvent = Instance.new("RemoteEvent")
FxEvent.Name = "Fx" -- server -> client fusion effects
FxEvent.Parent = remotes
local ActionEvent = Instance.new("RemoteEvent")
ActionEvent.Name = "Action" -- client -> server requests
ActionEvent.Parent = remotes
remotes.Parent = ReplicatedStorage
Rules.init(FxEvent)

local SAVE_INTERVAL = 60
local MERGE_BURST = 6 -- manual merges allowed back to back (leaves room for lag bunching them up)
local MERGE_RATE = 6 -- manual merges refilled per second (faster than a person can drag)
local NUM_STAGES = #Config.Stages

local profiles = {} -- [Player] = profile
local clientReady = {} -- [Player] = true once the client asked for state
local leaving = {} -- [userId] = true while that user's final save is running
local loading = {} -- [userId] = true while that user's profile is being loaded
local pending = 0 -- loads and final saves still in flight (BindToClose waits on this)

local function isInt(x)
	return type(x) == "number" and x % 1 == 0
end

local function isCoord(x)
	return type(x) == "number" and x == x and math.abs(x) < 1e6
end

local function sendFull(player, pr)
	StateEvent:FireClient(player, "full", pr.data)
end

-- Player lifecycle -----------------------------------------------------
local function loadPlayer(player)
	local userId = player.UserId
	while leaving[userId] do task.wait(0.2) end

	local status, saved = claim(userId)
	local tries = 0
	while status == "locked" and tries < 5 and player.Parent == Players do
		tries += 1
		task.wait(6)
		status, saved = claim(userId)
	end

	if status ~= "ok" then
		-- In Studio without API access, keep playing (unsaved). Live, never risk overwriting a save.
		if not (status == "error" and RunService:IsStudio()) then
			player:Kick("Your data couldn't load safely. Please rejoin in a minute.")
			return
		end
		warn("[Fusion] playing without saving this session")
	end

	local rt = {}
	for i = 1, NUM_STAGES do rt[i] = { spawn = 0, auto = 0 } end
	local pr = {
		data = reconcile(saved),
		rt = rt,
		dirty = {},
		metaDirty = false,
		stats = {}, -- cached Config.stats per stage
		canSave = status == "ok",
		bucket = 30,
		last = os.clock(),
		merges = MERGE_BURST,
		mergeLast = os.clock(),
		nextSave = os.clock() + SAVE_INTERVAL,
	}
	if player.Parent ~= Players then
		write(userId, pr, true) -- left while loading: just release the lock
		return
	end
	profiles[player] = pr
	if clientReady[player] then sendFull(player, pr) end
end

local function onPlayerAdded(player)
	-- one load per user at a time, so a quick leave + rejoin can't run two loads over each other
	local userId = player.UserId
	while loading[userId] do task.wait(0.2) end
	loading[userId] = true
	pending += 1
	local ok, err = pcall(loadPlayer, player)
	pending -= 1
	loading[userId] = nil
	if not ok then warn("[Fusion] " .. tostring(err)) end
end

-- Take the profile out of play first, so it can only ever be final-saved once.
local function finish(player)
	local pr = profiles[player]
	if not pr then return end
	profiles[player] = nil
	local userId = player.UserId
	leaving[userId] = true
	pending += 1
	write(userId, pr, true)
	pending -= 1
	leaving[userId] = nil
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(onPlayerAdded, player)
end)
Players.PlayerRemoving:Connect(function(player)
	clientReady[player] = nil
	finish(player)
end)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

game:BindToClose(function()
	for player in profiles do
		task.spawn(finish, player)
	end
	local deadline = os.clock() + 25
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
end)

-- Client requests ------------------------------------------------------
ActionEvent.OnServerEvent:Connect(function(player, action, a1, a2, a3, a4)
	if type(action) ~= "string" then return end

	if action == "ready" then
		-- only the first one counts: a full snapshot is expensive, so repeats are ignored
		if clientReady[player] then return end
		clientReady[player] = true
		local pr = profiles[player]
		if pr then sendFull(player, pr) end
		return
	end

	local pr = profiles[player]
	if not pr then return end

	-- simple rate limit (burst 30, 20/sec)
	local now = os.clock()
	pr.bucket = math.min(30, pr.bucket + (now - pr.last) * 20)
	pr.last = now
	if pr.bucket < 1 then return end
	pr.bucket -= 1

	if not isInt(a1) or a1 < 1 or a1 > pr.data.unlocked then return end

	if action == "grab" then
		if isInt(a2) then
			pr.held = { stage = a1, id = a2, expires = now + 8 }
		end
	elseif action == "merge" then
		if isInt(a2) and isInt(a3) then
			pr.held = nil
			pr.merges = math.min(MERGE_BURST, pr.merges + (now - pr.mergeLast) * MERGE_RATE)
			pr.mergeLast = now
			if pr.merges >= 1 and doMerge(player, pr, a1, a2, a3, false) then
				pr.merges -= 1
			else
				pr.dirty[a1] = true -- refused: resync the client
			end
		end
	elseif action == "move" then
		if isInt(a2) and isCoord(a3) and isCoord(a4) then
			pr.held = nil
			local orb = findOrb(pr.data.stages[a1], a2)
			if orb then
				orb.x = math.clamp(a3, 0.04, 0.96)
				orb.y = math.clamp(a4, 0.06, 0.9)
				pr.dirty[a1] = true
			end
		end
	elseif action == "buy" then
		if type(a2) == "string" then
			doBuy(pr, a1, a2)
		end
	end
end)

-- Main loop ------------------------------------------------------------
local flushTimer = 0
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for player, pr in profiles do
		for i = 1, pr.data.unlocked do
			local st = pr.data.stages[i]
			local rt = pr.rt[i]
			local stats = stageStats(pr, i)

			rt.spawn += dt
			if rt.spawn >= stats.spawnInterval then
				local bestBefore = st.best
				if trySpawn(st, stats) then
					if st.best ~= bestBefore then invalidateStats(pr) end
					rt.spawn -= stats.spawnInterval
					pr.dirty[i] = true
				else
					rt.spawn = stats.spawnInterval -- field full: spawn as soon as there's room
				end
			end

			if stats.autoInterval then
				rt.auto += dt
				if rt.auto >= stats.autoInterval then
					if autoFuse(player, pr, i, st) then
						rt.auto = 0
					else
						rt.auto = stats.autoInterval
					end
				end
			end
		end

		if now >= pr.nextSave then
			pr.nextSave = now + SAVE_INTERVAL
			task.spawn(write, player.UserId, pr, false)
		end
	end

	-- send changed stages ~10x/sec
	flushTimer += dt
	if flushTimer >= 0.1 then
		flushTimer = 0
		for player, pr in profiles do
			if clientReady[player] then
				if pr.metaDirty then
					pr.metaDirty = false
					StateEvent:FireClient(player, "meta", pr.data.unlocked)
				end
				for i in pr.dirty do
					StateEvent:FireClient(player, "stage", i, pr.data.stages[i])
					pr.dirty[i] = nil
				end
			end
		end
	end
end)
