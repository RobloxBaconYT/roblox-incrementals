-- Layout: builds the whole static UI once and returns references to the parts other modules update.
-- Call: require(Layout)(playerGui) -> ui
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local TextChatService = game:GetService("TextChatService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Effects = require(script.Parent:WaitForChild("Effects"))
local Backdrop = require(script.Parent:WaitForChild("Backdrop"))
local Halftone = require(script.Parent:WaitForChild("Halftone"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local make, corner, stroke, tween, hoverable = Theme.make, Theme.corner, Theme.stroke, Theme.tween, Theme.hoverable
local FONT, FONT_BLACK, FONT_REG, WHITE = Theme.FONT, Theme.FONT_BLACK, Theme.FONT_REG, Theme.WHITE
local BG, PANEL, CARD, EDGE, MUTED = Theme.BG, Theme.PANEL, Theme.CARD, Theme.EDGE, Theme.MUTED
local GOOD, BAD, MAXED, CAT_COLORS = Theme.GOOD, Theme.BAD, Theme.MAXED, Theme.CAT_COLORS

return function(playerGui)
	local tabButtons, catButtons, codexOrbs = {}, {}, {}
	local function accent()
		return Config.Stages[1].accent
	end

	for _, name in { "FusionBG", "FusionUI", "FusionOverlay" } do
		local old = playerGui:FindFirstChild(name)
		if old then old:Destroy() end
	end

	-- This is a full-screen UI game: hide what would cover it or steal touches.
	playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	GuiService.TouchControlsEnabled = false
	task.spawn(function()
		for _, kind in { Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu } do
			-- SetCoreGuiEnabled throws if the core scripts aren't registered yet, so retry
			for _ = 1, 8 do
				if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, kind, false) then break end
				task.wait(0.5)
			end
		end
		local chatWindow = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
		if chatWindow then chatWindow.Enabled = false end
	end)

	local function screen(name, order, fullBleed)
		return make("ScreenGui", { Name = name, ResetOnSpawn = false, IgnoreGuiInset = fullBleed, DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
	end
	local bgGui = screen("FusionBG", 1, true)
	local gui = screen("FusionUI", 2, false)
	local overlayGui = screen("FusionOverlay", 3, true)
	local root = make("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)
	local overlay = make("Frame", { Name = "Overlay", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, overlayGui)

	local bg = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BG, BorderSizePixel = 0, ClipsDescendants = true }, bgGui)
	make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 150, 165)) }, bg)

	-- soft nebula blobs tinted with the stage accent
	local blobs = {}
	for _, spec in { { 0.15, 0.2, 0.9 }, { 0.85, 0.75, 0.8 }, { 0.5, 1.0, 0.7 } } do
		local blob = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(spec[1], spec[2]), Size = UDim2.fromScale(spec[3], spec[3]), BackgroundColor3 = accent(), BackgroundTransparency = 0.93, BorderSizePixel = 0 }, bg)
		make("UIAspectRatioConstraint", { AspectRatio = 1 }, blob)
		corner(blob, 1)
		table.insert(blobs, blob)
	end

	-- twinkling stars
	local rng = Random.new(7)
	for _ = 1, 60 do
		local size = rng:NextInteger(2, 4)
		local star = make("Frame", { Size = UDim2.fromOffset(size, size), Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber()), BackgroundColor3 = WHITE, BackgroundTransparency = rng:NextNumber(0.5, 0.85), BorderSizePixel = 0 }, bg)
		corner(star, 1)
		TweenService:Create(star, TweenInfo.new(rng:NextNumber(1.5, 4), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.95 }):Play()
	end

	local sceneHolder = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, bg)
	local backdrop = Backdrop.new(sceneHolder)

	-- subtle halftone fades, re-tinted with the stage accent in applyTheme
	local textures = {}
	local function texture(parent, atX, atY, reach, step, transparency)
		table.insert(textures, Halftone.corner(parent, Vector2.new(atX, atY), accent(), transparency, reach, step))
	end
	texture(bg, 0, 0, 260, 18, 0.92)
	texture(bg, 1, 1, 260, 18, 0.92)

	-- stage tabs
	local tabsBar = make("Frame", { Size = UDim2.fromScale(1, 0.085), BackgroundTransparency = 1 }, root)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0.008, 0), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, tabsBar)
	for i, cfg in Config.Stages do
		local btn = make("TextButton", { Name = "Stage" .. i, LayoutOrder = i, Size = UDim2.fromScale(0.14, 0.72), BackgroundColor3 = PANEL, AutoButtonColor = false, Font = FONT, Text = cfg.name, TextScaled = true, TextColor3 = WHITE }, tabsBar)
		corner(btn, 0.5)
		make("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 8 }, btn)
		make("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0), PaddingLeft = UDim.new(0.1, 0), PaddingRight = UDim.new(0.1, 0) }, btn)
		hoverable(btn, 1.04)
		tabButtons[i] = { btn = btn, stroke = stroke(btn, cfg.accent, 2) }
	end

	-- header card: currency, income rate, bonuses, progress
	local header = make("Frame", { Position = UDim2.fromScale(0.02, 0.094), Size = UDim2.fromScale(0.595, 0.158), BackgroundColor3 = PANEL, BackgroundTransparency = 0.2 }, root)
	corner(header, 0.14)
	stroke(header, EDGE, 1, 0.3)
	texture(header, 1, 0, 120, 12, 0.93)
	local nameLabel = make("TextLabel", { Position = UDim2.fromScale(0.025, 0.06), Size = UDim2.fromScale(0.4, 0.17), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = accent(), Text = "" }, header)
	local amountLabel = make("TextLabel", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0.025, 0.43), Size = UDim2.fromScale(0.42, 0.44), BackgroundTransparency = 1, Font = FONT_BLACK, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = WHITE, Text = "0" }, header)
	local amountScale = make("UIScale", {}, amountLabel) -- bumps a little on every fusion
	local rateLabel = make("TextLabel", { Position = UDim2.fromScale(0.47, 0.32), Size = UDim2.fromScale(0.2, 0.23), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOOD, Text = "" }, header)
	local bonusLabel = make("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0.975, 0.4), Size = UDim2.fromScale(0.3, 0.2), BackgroundTransparency = 1, Font = FONT_REG, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = MUTED, Text = "" }, header)
	local progressLabel = make("TextLabel", { Position = UDim2.fromScale(0.025, 0.65), Size = UDim2.fromScale(0.95, 0.19), BackgroundTransparency = 1, Font = FONT_REG, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(200, 207, 230), Text = "" }, header)
	local progressBack = make("Frame", { Position = UDim2.fromScale(0.025, 0.86), Size = UDim2.fromScale(0.95, 0.085), BackgroundColor3 = BG, BorderSizePixel = 0 }, header)
	corner(progressBack, 1)
	stroke(progressBack, EDGE, 1, 0.3)
	local progressFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = accent(), BorderSizePixel = 0 }, progressBack)
	corner(progressFill, 1)

	-- the open fusion pane
	local pane = make("Frame", { Position = UDim2.fromScale(0.02, 0.262), Size = UDim2.fromScale(0.595, 0.6), BackgroundColor3 = Color3.fromRGB(6, 8, 17), BackgroundTransparency = 0.32, ClipsDescendants = true }, root)
	corner(pane, 0.03)
	local paneStroke = stroke(pane, accent(), 2, 0.25)
	local paneScale = make("UIScale", {}, pane)

	texture(pane, 1, 0, 200, 15, 0.93)
	texture(pane, 0, 1, 200, 15, 0.93)

	local fusionsLabel = make("TextLabel", { Position = UDim2.fromScale(0.015, 0.02), Size = UDim2.fromScale(0.3, 0.05), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = MUTED, Text = "", ZIndex = 5 }, pane)
	local capLabel = make("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0.985, 0.02), Size = UDim2.fromScale(0.3, 0.05), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = MUTED, Text = "", ZIndex = 5 }, pane)
	local infoLabel = make("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.985), Size = UDim2.fromScale(0.9, 0.05), BackgroundTransparency = 1, Font = FONT_REG, TextScaled = true, TextColor3 = MUTED, Text = "", ZIndex = 5 }, pane)

	-- codex strip
	local codexFrame = make("Frame", { Position = UDim2.fromScale(0.02, 0.875), Size = UDim2.fromScale(0.595, 0.09), BackgroundColor3 = PANEL, BackgroundTransparency = 0.2 }, root)
	corner(codexFrame, 0.2)
	stroke(codexFrame, EDGE, 1, 0.3)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0.018, 0), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, codexFrame)
	for i = 1, Config.MAX_TIER do
		local c = make("Frame", { LayoutOrder = i, Size = UDim2.fromScale(0.11, 0.78), BackgroundColor3 = CARD }, codexFrame)
		make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, c)
		corner(c, 1)
		local s = stroke(c, EDGE, 2)
		local art = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.68, 0.68), BackgroundTransparency = 1 }, c)
		local lbl = make("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = FONT_BLACK, TextScaled = true, TextColor3 = WHITE, Text = "?", ZIndex = 8 }, c)
		make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 6 }, lbl)
		make("UIPadding", { PaddingTop = UDim.new(0.24, 0), PaddingBottom = UDim.new(0.24, 0), PaddingLeft = UDim.new(0.1, 0), PaddingRight = UDim.new(0.1, 0) }, lbl)
		stroke(lbl, Color3.new(0, 0, 0), 1.5, 0.4).ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		codexOrbs[i] = { frame = c, stroke = s, label = lbl, art = art }
	end

	-- shop panel
	local shop = make("Frame", { Position = UDim2.fromScale(0.628, 0.098), Size = UDim2.fromScale(0.352, 0.867), BackgroundColor3 = PANEL, BackgroundTransparency = 0.1 }, root)
	corner(shop, 0.03)
	local shopStroke = stroke(shop, accent(), 2, 0.25)
	texture(shop, 1, 1, 170, 13, 0.92)

	local catBar = make("Frame", { Position = UDim2.fromScale(0.03, 0.02), Size = UDim2.fromScale(0.94, 0.07), BackgroundTransparency = 1 }, shop)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0.02, 0), HorizontalAlignment = Enum.HorizontalAlignment.Center }, catBar)
	for i, cat in Config.Categories do
		local b = make("TextButton", { LayoutOrder = i, Size = UDim2.fromScale(0.31, 1), BackgroundColor3 = CARD, AutoButtonColor = false, Font = FONT, Text = cat, TextScaled = true, TextColor3 = WHITE }, catBar)
		corner(b, 0.5)
		make("UIPadding", { PaddingTop = UDim.new(0.22, 0), PaddingBottom = UDim.new(0.22, 0) }, b)
		make("UITextSizeConstraint", { MaxTextSize = 18, MinTextSize = 8 }, b)
		hoverable(b, 1.04)
		catButtons[cat] = b
	end

	local list = make("ScrollingFrame", { Position = UDim2.fromScale(0.03, 0.11), Size = UDim2.fromScale(0.94, 0.88), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, shop)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	local loading = make("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BG, Font = FONT, Text = "Loading...", TextSize = 32, TextColor3 = WHITE, ZIndex = 200 }, root)
	local dragLayer = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 100, Active = false }, root)

	local fx = Effects.new(pane, overlay, root)
	local muteButton = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0.975, 0.08), Size = UDim2.fromScale(0.18, 0.27), BackgroundColor3 = CARD, AutoButtonColor = false, Font = FONT, TextScaled = true, TextColor3 = MUTED, Text = "Sound: On" }, header)
	corner(muteButton, 0.5)
	hoverable(muteButton, 1.06)
	make("UIPadding", { PaddingTop = UDim.new(0.15, 0), PaddingBottom = UDim.new(0.15, 0) }, muteButton)
	muteButton.Activated:Connect(function()
		fx.muted = not fx.muted
		muteButton.Text = fx.muted and "Sound: Off" or "Sound: On"
	end)

	return {
		blobs = blobs, textures = textures, backdrop = backdrop, tabButtons = tabButtons,
		nameLabel = nameLabel, amountLabel = amountLabel, amountScale = amountScale, rateLabel = rateLabel,
		bonusLabel = bonusLabel, progressLabel = progressLabel, progressFill = progressFill,
		pane = pane, paneStroke = paneStroke, paneScale = paneScale, fusionsLabel = fusionsLabel,
		capLabel = capLabel, infoLabel = infoLabel, codexOrbs = codexOrbs, shopStroke = shopStroke,
		catButtons = catButtons, list = list, loading = loading, dragLayer = dragLayer, fx = fx,
	}
end
