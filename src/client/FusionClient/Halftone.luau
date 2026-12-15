-- Halftone: static dot fades built from plain frames (no image assets).
-- Used by Layout.texture(); re-tinted per stage by FusionClient.applyTheme via Halftone.tint.

local Halftone = {}

-- Look knobs. They apply to every halftone in the UI, so tune the overall subtlety here.
Halftone.DOT_SCALE = 0.4 -- biggest dot diameter as a fraction of `step` (was 0.55)
Halftone.FADE = 0.4      -- 0 = use each call's transparency as given, 1 = invisible

-- Dots spread out from one corner of `parent`, shrinking with distance.
-- `at` picks the corner, e.g. Vector2.new(1, 0) is top right. reach and step are in pixels.
-- `transparency` is the authored value (0.92 = faint); Halftone.FADE then pushes it further toward 1.
function Halftone.corner(parent, at, color, transparency, reach, step)
	local holder = Instance.new("Frame")
	holder.Name = "Halftone"
	holder.AnchorPoint = at
	holder.Position = UDim2.fromScale(at.X, at.Y)
	holder.Size = UDim2.fromOffset(reach, reach)
	holder.BackgroundTransparency = 1
	holder.ZIndex = 0

	local dirX, dirY = 1 - 2 * at.X, 1 - 2 * at.Y
	local dotTransparency = transparency + (1 - transparency) * Halftone.FADE
	local row = 0
	for y = step / 2, reach, step * 0.87 do
		for x = step / 2 + (row % 2) * step / 2, reach, step do
			local size = step * Halftone.DOT_SCALE * (1 - math.sqrt(x * x + y * y) / reach)
			if size >= 1 then
				local dot = Instance.new("Frame")
				dot.AnchorPoint = Vector2.new(0.5, 0.5)
				dot.Position = UDim2.new(at.X, dirX * x, at.Y, dirY * y)
				dot.Size = UDim2.fromOffset(size, size)
				dot.BackgroundColor3 = color
				dot.BackgroundTransparency = dotTransparency
				dot.BorderSizePixel = 0
				local round = Instance.new("UICorner")
				round.CornerRadius = UDim.new(1, 0)
				round.Parent = dot
				dot.Parent = holder
			end
		end
		row += 1
	end

	holder.Parent = parent
	return holder
end

function Halftone.tint(holder, color)
	for _, dot in holder:GetChildren() do
		dot.BackgroundColor3 = color
	end
end

return Halftone
