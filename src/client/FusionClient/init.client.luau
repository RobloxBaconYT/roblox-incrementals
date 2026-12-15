-- FusionClient: client entry point. Wires the modules together and handles server messages.
-- Child modules:
--   Layout    builds the static UI          OrbField  orbs, dragging, merging
--   Hud       tabs, currency, codex         Shop      upgrade cards
--   Theme     colours and UI helpers        Effects   VFX and sound
--   OrbArt    draws each unit               Backdrop  animated background per stage
--   Halftone  dot textures
-- Shared numbers and formulas: ReplicatedStorage.Shared.Config
-- Server (owns all game state): ServerScriptService.FusionServer
-- Remotes: State ("full" | "stage" | "meta"), Fx (fusion happened), Action ("ready" | "grab" | "merge" | "move" | "buy")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local remotes = ReplicatedStorage:WaitForChild("FusionRemotes")
local StateEvent = remotes:WaitForChild("State")
local FxEvent = remotes:WaitForChild("Fx")
local ActionEvent = remotes:WaitForChild("Action")

local Theme = require(script:WaitForChild("Theme"))
local Halftone = require(script:WaitForChild("Halftone"))
local tween, WHITE = Theme.tween, Theme.WHITE

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local state = { data = nil, viewStage = 1 } -- data = latest profile from the server
local ui = require(script:WaitForChild("Layout"))(playerGui)
local fx = ui.fx

local ctx = { state = state, ui = ui, fx = fx, action = ActionEvent }
local field = require(script:WaitForChild("OrbField"))(ctx)
ctx.buildArt = field.buildArt
local hud = require(script:WaitForChild("Hud"))(ctx)
local shop = require(script:WaitForChild("Shop"))(ctx)

local function applyTheme(animated)
	local stage = Config.Stages[state.viewStage]
	local a = stage.accent
	ui.nameLabel.TextColor3 = a
	ui.progressFill.BackgroundColor3 = a
	for _, holder in ui.textures do
		Halftone.tint(holder, a)
	end
	ui.backdrop.set(stage.art, a)
	if animated then
		for _, blob in ui.blobs do tween(blob, 0.6, { BackgroundColor3 = a }) end
		tween(ui.paneStroke, 0.4, { Color = a })
		tween(ui.shopStroke, 0.4, { Color = a })
	else
		for _, blob in ui.blobs do blob.BackgroundColor3 = a end
		ui.paneStroke.Color = a
		ui.shopStroke.Color = a
	end
end

local function refreshAll(silent)
	hud.tabs()
	hud.update()
	shop.update()
	field.render(silent)
end

local function switchStage(i)
	local data = state.data
	if data and i > data.unlocked then
		-- locked stage: a little shake instead of nothing
		local b = ui.tabButtons[i].btn
		fx:sound("pop", 0.6, 0.25)
		tween(b, 0.05, { Rotation = 4 }).Completed:Once(function()
			tween(b, 0.25, { Rotation = 0 }, Enum.EasingStyle.Elastic)
		end)
		return
	end
	if not data or i == state.viewStage then return end
	state.viewStage = i
	field.clear()
	hud.reset()
	fx:clear()
	fx:flash(Config.Stages[i].accent, 0.7, 0.45)
	fx:sound("whoosh", 1, 0.4)
	ui.paneScale.Scale = 0.93
	tween(ui.paneScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	applyTheme(true)
	shop.build()
	refreshAll(true)
end

for i, tab in ui.tabButtons do
	tab.btn.Activated:Connect(function()
		switchStage(i)
	end)
end

local t0 = os.clock()
RunService.RenderStepped:Connect(function(dt)
	local t = os.clock() - t0
	ui.backdrop.update(t)
	if not state.data then return end
	hud.tick(t, dt)
	field.tick(t, dt)
end)

FxEvent.OnClientEvent:Connect(function(stageIdx, x, y, tier, reward, extra)
	if stageIdx ~= state.viewStage or not state.data then return end
	hud.addIncome(reward)

	local cfg = Config.Stages[stageIdx]
	local col = Config.tierColor(stageIdx, tier)
	local d = field.diameter(tier)
	if extra.auto and extra.ox then fx:streak(extra.ox, extra.oy, x, y, d, col) end
	fx:fusion(x, y, d, col, {
		tier = tier, reward = "+" .. Config.format(reward), auto = extra.auto, bonus = extra.bonus,
		discovered = extra.discovered and cfg.units[tier].name or nil,
	})

	if tier >= Config.MAX_TIER then
		fx:supernova(x, y, d, col, extra.auto)
		local unit = string.upper(cfg.units[tier].name)
		if not extra.cleared then
			local progress = extra.tops < cfg.clearTops and ("%d / %d"):format(extra.tops, cfg.clearTops) or ("Total: %d"):format(extra.tops)
			if not extra.auto then fx:banner(unit .. " FORGED!", progress, col:Lerp(WHITE, 0.4)) end
		elseif not Config.Stages[stageIdx + 1] then
			fx:banner(string.upper(cfg.name) .. " COMPLETE!", "You finished every stage", col:Lerp(WHITE, 0.4))
		end
	end
end)

StateEvent.OnClientEvent:Connect(function(kind, a, b)
	if kind == "full" then
		state.data = a
		hud.reset()
		ui.loading.Visible = false
		shop.build()
		applyTheme(false)
		refreshAll(true)
	elseif not state.data then
		return
	elseif kind == "stage" then
		state.data.stages[a] = b
		if a == state.viewStage then
			hud.update()
			shop.update()
			field.render()
		end
	elseif kind == "meta" then
		if a > state.data.unlocked then
			local col = Config.Stages[a].accent:Lerp(WHITE, 0.3)
			fx:flash(col, 0.3, 0.9)
			fx:banner(string.upper(Config.Stages[a].name) .. " UNLOCKED!", Config.Stages[a - 1].name .. " complete", col)
			fx:shake(14, 0.6)
			fx:sound("boom", 1.2, 0.7)
		end
		state.data.unlocked = a
		hud.tabs()
		hud.update()
	end
end)

ActionEvent:FireServer("ready")
