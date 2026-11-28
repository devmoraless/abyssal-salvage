--!strict
-- The UI kit built with real Instances from @lune/roblox (Lune has properties but no events, so the click connection is
-- injected). AS-004 does not require tests (visual work); these pin the promises that a screenshot cannot show.
local roblox = require("@lune/roblox")
local Kit = require("../src/client/ui/kit")
local HudStrings = require("../src/client/ui/hud/Strings")
local MapLayout = require("../src/shared/MapLayout")

local function fakeTheme(): any
	local palette: any = {}
	for _, key in
		{
			"bg",
			"surface",
			"surfaceRaised",
			"outline",
			"text",
			"textMuted",
			"accent",
			"accentText",
			"success",
			"danger",
			"warning",
			"overlay",
		}
	do
		palette[key] = roblox.Color3.fromRGB(10, 20, 30)
	end
	return {
		color = palette,
		font = {
			title = roblox.Enum.Font.GothamBold,
			body = roblox.Enum.Font.Gotham,
			number = roblox.Enum.Font.RobotoMono,
		},
		textSize = { small = 14, body = 18, title = 24, display = 34 },
		spacing = { xs = 4, sm = 8, md = 12, lg = 16, xl = 24 },
		radius = { md = 10 },
		stroke = { thickness = 1 },
		panel = { transparency = 0.1 },
		touchTarget = 44,
		referenceHeight = 720,
		maxScale = 2.5,
		hud = { bannerWidth = 360 },
	}
end

local theme = fakeTheme()

local function newKit()
	local delays: { { seconds: number, fn: () -> () } } = {}
	local handlers: { [any]: () -> () } = {}
	local kit = Kit.create({
		env = {
			Instance = roblox.Instance,
			UDim = roblox.UDim,
			UDim2 = roblox.UDim2,
			Vector2 = roblox.Vector2,
			Enum = roblox.Enum,
		},
		theme = theme,
		delay = function(seconds: number, fn: () -> ())
			table.insert(delays, { seconds = seconds, fn = fn })
		end,
		connect = function(button: any, fn: () -> ())
			handlers[button] = fn
		end,
	})
	local gui = roblox.Instance.new("Folder")
	return kit, gui, delays, handlers
end

local function countNamed(parent: any, name: string): number
	local n = 0
	for _, child in parent:GetChildren() do
		if child.Name == name then
			n += 1
		end
	end
	return n
end

return {
	the_scale_grows_the_layout_and_never_shrinks_it = function()
		assert(Kit.scaleFor(390, theme) == 1, "a phone held sideways is not shrunk below 1")
		assert(Kit.scaleFor(720, theme) == 1, "the reference height is 1")
		assert(Kit.scaleFor(844, theme) > 1, "a phone held upright grows a little")
		assert(Kit.scaleFor(1440, theme) == 2, "twice the height, twice the scale")
		assert(Kit.scaleFor(100000, theme) == 2.5, "capped")
		assert(Kit.scaleFor(0 / 0, theme) == 1 and Kit.scaleFor("x" :: any, theme) == 1, "not a number gives 1")
		local kit, gui = newKit()
		local screen = kit.Screen({ name = "T", parent = gui, viewportHeight = 1080 })
		assert(
			screen.Scale.Scale == 1.5 and screen.Gui:FindFirstChildOfClass("UIScale") ~= nil,
			"the screen carries its UIScale"
		)
		kit.fit(screen, 390)
		assert(screen.Scale.Scale == 1, "fit follows the window, down to 1")
	end,

	a_button_is_never_smaller_than_a_touch_target = function()
		local kit, gui, _, handlers = newKit()
		local button = kit.Button({ text = "Vender", width = 10, parent = gui })
		assert(button.Size.X.Offset >= 44 and button.Size.Y.Offset >= 44, "even when asked for 10 px wide")
		local constraint = button:FindFirstChildOfClass("UISizeConstraint")
		assert(
			constraint ~= nil and constraint.MinSize.X == 44 and constraint.MinSize.Y == 44,
			"and it carries a size constraint"
		)
		local fired = 0
		local secondary = kit.Button({
			text = "x",
			kind = "secondary",
			onClick = function()
				fired += 1
			end,
			parent = gui,
		})
		handlers[secondary]()
		assert(fired == 1, "onClick is called")
		assert(kit.Button({ text = "x", kind = "danger", parent = gui }) ~= nil, "every kind builds")
	end,

	panels_and_labels_use_the_theme_tokens = function()
		local kit, gui = newKit()
		local titled = kit.Panel({ title = "Titulo", parent = gui })
		assert(titled:FindFirstChild("Title") ~= nil, "a titled panel has its title")
		assert(titled.AutomaticSize == roblox.Enum.AutomaticSize.Y, "with no height it grows to fit")
		local fixed = kit.Panel({ size = roblox.UDim2.fromOffset(140, 44), center = true, parent = gui })
		assert(fixed.AutomaticSize == roblox.Enum.AutomaticSize.None, "with a height it keeps it")
		local label = kit.Label({ text = "hola", size = "display", font = "number", align = "Center", parent = gui })
		assert(
			label.TextSize == 34 and label.Font == roblox.Enum.Font.RobotoMono,
			"the label reads the size and font tokens"
		)
		assert(label.TextXAlignment == roblox.Enum.TextXAlignment.Center, "and its alignment")
	end,

	the_progress_bar_clamps_and_fills_by_scale = function()
		local kit, gui = newKit()
		local bar = kit.ProgressBar({ parent = gui })
		assert(bar.set(5) == 1 and bar.Fill.Size.X.Scale == 1, "above 1 is full")
		assert(bar.set(-3) == 0 and bar.Fill.Size.X.Scale == 0, "below 0 is empty")
		assert(bar.set(0 / 0) == 0, "NaN counts as empty")
		assert(bar.set("half" :: any) == 0, "a string counts as empty")
		assert(
			bar.set(0.4) == 0.4 and math.abs(bar.Fill.Size.X.Scale - 0.4) < 1e-6,
			"a fraction uses Scale (stored as a float32)"
		)
	end,

	toasts_keep_at_most_three_and_remove_themselves = function()
		local kit, gui, delays = newKit()
		local toasts = kit.Toasts({ parent = gui })
		for i = 1, 5 do
			toasts.show("mensaje " .. i, "success")
		end
		assert(countNamed(toasts.Host, "Toast") == 3, "the two oldest were dropped")
		assert(#delays == 5 and delays[1].seconds == 3, "each one schedules its own removal")
		delays[5].fn()
		assert(countNamed(toasts.Host, "Toast") == 2, "a toast leaves when its time is up")
		delays[5].fn() -- the same removal twice must not error
	end,

	a_modal_blocks_what_is_behind_and_closes_before_calling_back = function()
		local kit, gui, _, handlers = newKit()
		local clicked = ""
		local modal = kit.Modal({
			title = "Vender todo",
			body = "Se venderán 3 capturas.",
			buttons = {
				{ text = "Cancelar", kind = "secondary" },
				{
					text = "Vender",
					onClick = function()
						clicked = "sell"
					end,
				},
			},
			parent = gui,
		})
		assert(modal.Root.Active == true, "the dim layer swallows presses")
		local row = modal.Root:FindFirstChild("Panel"):FindFirstChild("Buttons")
		local sell
		for _, child in row:GetChildren() do
			if child:IsA("TextButton") then
				assert(child.Size.Y.Offset >= 44, "every modal button is a touch target")
				if child.Text == "Vender" then
					sell = child
				end
			end
		end
		handlers[sell]()
		assert(clicked == "sell", "the handler ran")
		assert(modal.Root.Parent == nil, "and the modal is gone")
		modal.Close() -- closing twice is harmless
	end,

	hud_text_is_spanish_and_formats_numbers_safely = function()
		assert(HudStrings.coins(0) == "$ 0" and HudStrings.coins(999) == "$ 999", "small amounts")
		assert(HudStrings.coins(1250) == "$ 1.250", "a dot between thousands, as Spanish writes it")
		assert(HudStrings.coins(1000000) == "$ 1.000.000" and HudStrings.coins(123456) == "$ 123.456", "bigger amounts")
		assert(HudStrings.coins(12.9) == "$ 12", "whole coins only")
		assert(HudStrings.coins(0 / 0) == "$ 0" and HudStrings.coins(math.huge) == "$ 0", "a hostile number is zero")
		assert(HudStrings.harpoonChip(3) == "Arpón Nv 3", "the chip text")
		assert(
			HudStrings.harpoonChip(99) == "Arpón Nv 5" and HudStrings.harpoonChip(0) == "Arpón Nv 1",
			"the level is clamped to the five harpoons"
		)
		assert(HudStrings.harpoonName(4) == "Arpón Cuántico", "GDD harpoon names")
	end,

	the_zone_under_the_player_comes_from_the_map_layout = function()
		assert(HudStrings.zoneAt(MapLayout, 0, 8) == "Plataforma central", "on the deck")
		assert(HudStrings.zoneAt(MapLayout, 0, -100) == "Arrecife", "on the dock over the Reef")
		assert(HudStrings.zoneAt(MapLayout, 0, -214) == "Zona Crepuscular", "over the Twilight belt")
		assert(HudStrings.zoneAt(MapLayout, 0, -300) == "Abismo", "at the end of the dock, over the Abyss")
		assert(
			HudStrings.zoneAt(MapLayout, 0, -162) == "Muelle",
			"in the 4 stud gap between belts, only the dock is under you"
		)
		assert(HudStrings.zoneAt(MapLayout, 900, 900) == "Mar abierto", "far from everything")
	end,

	text_shrinks_and_wide_pieces_give_way_on_a_narrow_screen = function()
		local kit, gui = newKit()
		local fitted = kit.Label({ text = "$ 123.456", size = "title", fit = true, parent = gui })
		assert(fitted.TextScaled == true, "a fitted label shrinks its text")
		local limit = fitted:FindFirstChildOfClass("UITextSizeConstraint")
		assert(limit ~= nil and limit.MaxTextSize == 24, "but never grows past its token size")
		assert(kit.Label({ text = "x", parent = gui }).TextScaled == false, "an ordinary label is not scaled")
		-- Toasts and modals take the width they have, up to Theme.hud.bannerWidth: a phone held upright is only about
		-- 333 design pixels wide, and a fixed 360 px banner was cut off at both sides.
		local toasts = kit.Toasts({ parent = gui })
		assert(
			toasts.Host.Size.X.Scale == 1 and toasts.Host.Size.X.Offset < 0,
			"the toast stack fills the width minus a margin"
		)
		local toastLimit = toasts.Host:FindFirstChildOfClass("UISizeConstraint")
		assert(toastLimit ~= nil and toastLimit.MaxSize.X == 360, "up to the banner width")
		local modal = kit.Modal({ title = "t", buttons = {}, parent = gui })
		local panel = modal.Root:FindFirstChild("Panel")
		assert(panel.Size.X.Scale == 1 and panel.Size.X.Offset < 0, "a modal fills the width minus a margin")
		local panelLimit = panel:FindFirstChildOfClass("UISizeConstraint")
		assert(panelLimit ~= nil and panelLimit.MaxSize.X == 360, "up to the banner width")
	end,
}
