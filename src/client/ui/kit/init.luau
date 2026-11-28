--!strict
-- The UI kit (AS-004): the six pieces every screen is built from, so no screen types its own color, font or size.
-- Button, Panel, Label, ProgressBar, Toasts and Modal, plus Screen (a ScreenGui with its UIScale).
--
-- Sizes are design pixels (Theme.referenceHeight tall); Screen puts a UIScale on the ScreenGui that grows them on bigger
-- screens and never shrinks them, so a 44 design px touch target is at least 44 real px. Anything a finger presses is
-- built with a UISizeConstraint of Theme.touchTarget as well, so no caller can make it smaller.
--
-- Pure like src/shared/Assets: the engine constructors and the Theme are injected, so the kit builds with real
-- Instances in Lune.
--   local kit = Kit.create({ env = { Instance, UDim, UDim2, Vector2, Enum }, theme = Theme })
local Kit = {}

export type Deps = {
	env: any, -- { Instance, UDim, UDim2, Vector2, Enum }
	theme: any, -- Theme.luau
	delay: ((seconds: number, callback: () -> ()) -> ())?, -- task.delay by default; tests pass a fake
	connect: ((button: any, callback: () -> ()) -> ())?, -- button.Activated:Connect by default; Lune has no events
}

-- The UIScale for a screen `viewportHeight` pixels tall: the layout is drawn for theme.referenceHeight, so it grows with
-- the screen (up to theme.maxScale) and is never below 1. A value that is not a number gives 1.
function Kit.scaleFor(viewportHeight: number, theme: any): number
	if type(viewportHeight) ~= "number" or viewportHeight ~= viewportHeight then
		return 1
	end
	return math.clamp(viewportHeight / theme.referenceHeight, 1, theme.maxScale)
end

function Kit.create(deps: Deps)
	local env, theme = deps.env, deps.theme
	local Enum, UDim, UDim2 = env.Enum, env.UDim, env.UDim2
	local color = theme.color
	local kit = {}

	local function make(className: string, props: { [string]: any }, parent: any?): any
		local inst = env.Instance.new(className)
		for key, value in props do
			inst[key] = value
		end
		inst.Parent = parent
		return inst
	end

	local function round(parent: any, radius: number)
		make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
	end

	-- A UIStroke inside a TextButton or TextLabel outlines the TEXT by default (Contextual). Border makes it draw the
	-- edge of the box, which is what every panel and button here wants.
	local function outline(parent: any, tint: any, thickness: number)
		make("UIStroke", { Color = tint, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
	end

	local function pad(parent: any, amount: number)
		local u = UDim.new(0, amount)
		make("UIPadding", { PaddingLeft = u, PaddingRight = u, PaddingTop = u, PaddingBottom = u }, parent)
	end

	-- A ScreenGui with its UIScale. `viewportHeight` is workspace.CurrentCamera.ViewportSize.Y.
	function kit.Screen(opts: { name: string, parent: any, displayOrder: number?, viewportHeight: number })
		local gui = make("ScreenGui", {
			Name = opts.name,
			ResetOnSpawn = false,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			DisplayOrder = opts.displayOrder or 0,
		}, opts.parent)
		local scale = make("UIScale", { Scale = Kit.scaleFor(opts.viewportHeight, theme) }, gui)
		return { Gui = gui, Scale = scale }
	end

	-- Call when the viewport changes size.
	function kit.fit(screen: any, viewportHeight: number)
		screen.Scale.Scale = Kit.scaleFor(viewportHeight, theme)
	end

	-- Text. size: small | body | title | display. tone: any key of Theme.color. font: title | body | number.
	function kit.Label(
		opts: {
			text: string,
			size: string?,
			tone: string?,
			font: string?,
			align: string?,
			name: string?,
			wrap: boolean?,
			fit: boolean?, -- shrink the text to the box instead of overflowing it
			parent: any?,
		}
	)
		local textSize = theme.textSize[opts.size or "body"]
		local label = make("TextLabel", {
			Name = opts.name or "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, textSize + theme.spacing.xs * 2),
			Text = opts.text,
			TextSize = textSize,
			TextColor3 = color[opts.tone or "text"],
			Font = theme.font[opts.font or "body"],
			TextXAlignment = Enum.TextXAlignment[opts.align or "Left"],
			TextWrapped = opts.wrap == true,
		}, opts.parent)
		if opts.fit == true then
			label.TextScaled = true
			make("UITextSizeConstraint", { MaxTextSize = textSize, MinTextSize = 10 }, label)
		end
		if opts.wrap == true then
			label.AutomaticSize = Enum.AutomaticSize.Y
			label.Size = UDim2.fromScale(1, 0)
			label.TextYAlignment = Enum.TextYAlignment.Top
		end
		return label
	end

	-- A pressable button, never smaller than a touch target. kind: primary | secondary | danger.
	function kit.Button(opts: {
		text: string,
		onClick: (() -> ())?,
		kind: string?,
		width: number?,
		name: string?,
		parent: any?,
	})
		local kind = opts.kind or "primary"
		local fill = if kind == "primary"
			then color.accent
			elseif kind == "danger" then color.danger
			else color.surfaceRaised
		local textTone = if kind == "secondary" then color.text else color.accentText
		local side = theme.touchTarget
		local button = make("TextButton", {
			Name = opts.name or "Button",
			Size = UDim2.fromOffset(math.max(opts.width or 160, side), side),
			BackgroundColor3 = fill,
			BorderSizePixel = 0,
			AutoButtonColor = true,
			Text = opts.text,
			TextColor3 = textTone,
			TextSize = theme.textSize.body,
			Font = theme.font.title,
		}, opts.parent)
		round(button, theme.radius.md)
		outline(button, color.outline, theme.stroke.thickness)
		make("UISizeConstraint", { MinSize = env.Vector2.new(side, side) }, button)
		if opts.onClick then
			local onClick = opts.onClick
			if deps.connect then
				deps.connect(button, onClick)
			else
				button.Activated:Connect(onClick)
			end
		end
		return button
	end

	-- A surface that stacks its children. With no height it grows to fit them. center: center the children.
	function kit.Panel(opts: {
		title: string?,
		size: any?,
		position: any?,
		padding: number?,
		center: boolean?,
		name: string?,
		parent: any?,
	})
		local panel = make("Frame", {
			Name = opts.name or "Panel",
			Size = opts.size or UDim2.fromScale(1, 0),
			BackgroundColor3 = color.surface,
			BackgroundTransparency = theme.panel.transparency,
			BorderSizePixel = 0,
		}, opts.parent)
		local size = panel.Size
		if size.Y.Scale == 0 and size.Y.Offset == 0 then
			panel.AutomaticSize = Enum.AutomaticSize.Y
		end
		if opts.position then
			panel.Position = opts.position
		end
		round(panel, theme.radius.md)
		outline(panel, color.outline, theme.stroke.thickness)
		pad(panel, opts.padding or theme.spacing.md)
		local list = make("UIListLayout", {
			Padding = UDim.new(0, theme.spacing.sm),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, panel)
		if opts.center then
			list.VerticalAlignment = Enum.VerticalAlignment.Center
			list.HorizontalAlignment = Enum.HorizontalAlignment.Center
		end
		if opts.title then
			kit.Label({ text = opts.title, size = "title", font = "title", name = "Title", parent = panel })
		end
		return panel
	end

	-- A bar that fills from the left. set(0..1) clamps; a value that is not a number counts as 0.
	function kit.ProgressBar(opts: { size: any?, tone: string?, name: string?, parent: any? })
		local radius = math.min(theme.radius.md, 6)
		local root = make("Frame", {
			Name = opts.name or "ProgressBar",
			Size = opts.size or UDim2.new(1, 0, 0, 12),
			BackgroundColor3 = color.surfaceRaised,
			BorderSizePixel = 0,
		}, opts.parent)
		round(root, radius)
		local fill = make("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = color[opts.tone or "accent"],
			BorderSizePixel = 0,
		}, root)
		round(fill, radius)
		local bar = { Root = root, Fill = fill }
		function bar.set(value: number): number
			local v = if type(value) == "number" and value == value then math.clamp(value, 0, 1) else 0
			fill.Size = UDim2.fromScale(v, 1)
			return v
		end
		return bar
	end

	-- A stack of short messages. show(text, tone, seconds) adds one and removes it after `seconds`; at most `max` at once.
	function kit.Toasts(opts: { top: number?, max: number?, name: string?, parent: any? })
		local max = opts.max or 3
		local host = make("Frame", {
			Name = opts.name or "Toasts",
			BackgroundTransparency = 1,
			AnchorPoint = env.Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, opts.top or 120),
			Size = UDim2.new(1, -theme.spacing.lg * 2, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
		}, opts.parent)
		make("UISizeConstraint", { MaxSize = env.Vector2.new(theme.hud.bannerWidth, math.huge) }, host)
		make("UIListLayout", { Padding = UDim.new(0, theme.spacing.sm), SortOrder = Enum.SortOrder.LayoutOrder }, host)
		local toasts = { Host = host }
		local order = 0
		function toasts.show(text: string, tone: string?, seconds: number?)
			order += 1
			local panel = kit.Panel({ padding = theme.spacing.sm, name = "Toast", parent = host })
			panel.LayoutOrder = order
			local stroke = panel:FindFirstChildOfClass("UIStroke")
			if stroke and tone and color[tone] then
				stroke.Color = color[tone]
			end
			kit.Label({ text = text, align = "Center", wrap = true, parent = panel })
			local live = {}
			for _, child in host:GetChildren() do
				if child.Name == "Toast" then
					table.insert(live, child)
				end
			end
			table.sort(live, function(a: any, b: any)
				return a.LayoutOrder < b.LayoutOrder
			end)
			while #live > max do
				table.remove(live, 1):Destroy()
			end
			local delay = deps.delay or task.delay
			delay(seconds or 3, function()
				if panel.Parent then
					panel:Destroy()
				end
			end)
			return panel
		end
		return toasts
	end

	-- A dialog over a dim layer that blocks what is behind it. buttons: { { text, kind, onClick } }; every button closes
	-- the modal and then calls its onClick.
	function kit.Modal(opts: {
		title: string,
		body: string?,
		buttons: { { text: string, kind: string?, onClick: (() -> ())? } },
		parent: any,
	})
		local overlay = make("Frame", {
			Name = "Modal",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = color.overlay,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			Active = true,
		}, opts.parent)
		local panel = kit.Panel({
			title = opts.title,
			size = UDim2.new(1, -theme.spacing.lg * 2, 0, 0),
			position = UDim2.fromScale(0.5, 0.5),
			parent = overlay,
		})
		panel.AnchorPoint = env.Vector2.new(0.5, 0.5)
		make("UISizeConstraint", { MaxSize = env.Vector2.new(theme.hud.bannerWidth, math.huge) }, panel)
		if opts.body then
			kit.Label({ text = opts.body, tone = "textMuted", wrap = true, name = "Body", parent = panel })
		end
		local row = make("Frame", {
			Name = "Buttons",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, theme.touchTarget),
		}, panel)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, theme.spacing.sm),
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, row)
		local modal = { Root = overlay }
		function modal.Close()
			if overlay.Parent then
				overlay:Destroy()
			end
		end
		for _, spec in opts.buttons do
			kit.Button({
				text = spec.text,
				kind = spec.kind,
				width = 120,
				onClick = function()
					modal.Close()
					if spec.onClick then
						spec.onClick()
					end
				end,
				parent = row,
			})
		end
		return modal
	end

	return kit
end

return Kit
