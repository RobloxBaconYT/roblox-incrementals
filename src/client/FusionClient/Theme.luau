-- Theme: colours, fonts and small UI helpers shared by every client module.
local TweenService = game:GetService("TweenService")

local FONT = Enum.Font.GothamBold
local FONT_BLACK = Enum.Font.GothamBlack
local FONT_REG = Enum.Font.Gotham
local WHITE = Color3.new(1, 1, 1)

-- Neutral deep-space palette; each stage only contributes an accent colour.
local BG = Color3.fromRGB(7, 10, 20)
local PANEL = Color3.fromRGB(14, 18, 34)
local CARD = Color3.fromRGB(21, 27, 49)
local EDGE = Color3.fromRGB(40, 50, 86)
local MUTED = Color3.fromRGB(140, 152, 188)
local GOOD = Color3.fromRGB(58, 180, 105)
local BAD = Color3.fromRGB(112, 58, 70)
local MAXED = Color3.fromRGB(62, 68, 96)
local CAT_COLORS = {
	Upgrades = Color3.fromRGB(90, 160, 255),
	Modules = Color3.fromRGB(180, 120, 255),
	Parts = Color3.fromRGB(60, 210, 170),
}

local function make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent, r)
	return make("UICorner", { CornerRadius = UDim.new(r, 0) }, parent)
end

local function stroke(parent, color, thickness, transparency)
	return make("UIStroke", { Color = color, Thickness = thickness or 1, Transparency = transparency or 0 }, parent)
end

local function tween(inst, time, props, style, dir)
	local t = TweenService:Create(inst, TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- Gentle grow on hover (mouse only; touch screens have no hover).
local function hoverable(btn, amount)
	local s = make("UIScale", {}, btn)
	btn.MouseEnter:Connect(function() tween(s, 0.12, { Scale = amount or 1.05 }) end)
	btn.MouseLeave:Connect(function() tween(s, 0.12, { Scale = 1 }) end)
end

return {
	FONT = FONT, FONT_BLACK = FONT_BLACK, FONT_REG = FONT_REG, WHITE = WHITE,
	BG = BG, PANEL = PANEL, CARD = CARD, EDGE = EDGE, MUTED = MUTED,
	GOOD = GOOD, BAD = BAD, MAXED = MAXED, CAT_COLORS = CAT_COLORS,
	make = make, corner = corner, stroke = stroke, tween = tween, hoverable = hoverable,
}
