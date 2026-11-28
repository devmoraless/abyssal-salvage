--!strict
-- Owner: the design lock task (AS-004). The only place a color, font, size or spacing is typed: every screen reads it
-- from here (the design lint rejects a Color3 or a font anywhere else). Numbers are "design pixels": the UI is laid out
-- for a 720 px tall screen and a UIScale (Kit.scaleFor) grows it on bigger ones, never below 1, so a 44 design px touch
-- target is at least 44 real px on every device.
--
-- The look is "Sonar", picked by the owner from three directions (docs/DESIGN.md records the choice and the two that
-- were not taken). A change to a token here is a design change: it needs the owner and a new screenshot.
export type Palette = {
	bg: Color3,
	surface: Color3,
	surfaceRaised: Color3,
	outline: Color3,
	text: Color3,
	textMuted: Color3,
	accent: Color3,
	accentText: Color3, -- readable text on top of `accent`
	success: Color3,
	danger: Color3,
	warning: Color3,
	overlay: Color3, -- the dim behind a modal
}
export type Fonts = { title: Enum.Font, body: Enum.Font, number: Enum.Font }

local Theme = {}

-- Deep sea seen through a sonar: near-black navy, a cold cyan accent, glassy rounded panels, monospaced numbers.
Theme.color = {
	bg = Color3.fromRGB(6, 16, 26),
	surface = Color3.fromRGB(11, 30, 46),
	surfaceRaised = Color3.fromRGB(16, 44, 66),
	outline = Color3.fromRGB(0, 150, 140),
	text = Color3.fromRGB(214, 240, 245),
	textMuted = Color3.fromRGB(116, 160, 172),
	accent = Color3.fromRGB(0, 229, 200),
	accentText = Color3.fromRGB(3, 18, 24),
	success = Color3.fromRGB(80, 220, 140),
	danger = Color3.fromRGB(255, 92, 92),
	warning = Color3.fromRGB(255, 196, 64),
	overlay = Color3.fromRGB(2, 8, 14),
} :: Palette

Theme.font = {
	title = Enum.Font.GothamBold,
	body = Enum.Font.Gotham,
	number = Enum.Font.RobotoMono, -- coins, weights, timers: digits keep their width
} :: Fonts

Theme.radius = { md = 10 }
Theme.stroke = { thickness = 1 }
Theme.panel = { transparency = 0.18 } -- panels are a little glassy

-- Sizes.
Theme.touchTarget = 44 -- minimum side of anything a finger presses
Theme.textSize = { small = 14, body = 18, title = 24, display = 34 }
Theme.spacing = { xs = 4, sm = 8, md = 12, lg = 16, xl = 24 }
Theme.referenceHeight = 720 -- the screen height the design pixels are drawn for
Theme.maxScale = 2.5

Theme.hud = {
	margin = 12, -- from the edge of the screen
	rowHeight = 44,
	chipHeight = 32,
	coinsWidth = 130,
	harpoonWidth = 150,
	zoneWidth = 220,
	bannerWidth = 360, -- the most a banner, a toast or a modal grows; narrower screens give them what they have
	-- The mobile thumbstick (bottom left) and the jump button (bottom right) live in the lower part of the screen: the
	-- HUD stays in the top part and never reaches into the bottom third.
	keepClearBottom = 0.35,
}

-- The mutation colors of GDD section 3.C (the highlight of the carried model, the reveal beam, the bestiary). Normal has
-- no glow: a neutral grey.
Theme.mutation = {
	Normal = Color3.fromRGB(190, 196, 206),
	Bioluminescent = Color3.fromRGB(0, 245, 212), -- #00F5D4
	Corrupt = Color3.fromRGB(155, 93, 229), -- #9B5DE5
	Colossal = Color3.fromRGB(251, 191, 36), -- #FBBF24
}

-- Rarity tiers of GDD section 3.B: the border of a catch card, the name in the bestiary.
Theme.rarity = {
	Common = Color3.fromRGB(170, 178, 190),
	Uncommon = Color3.fromRGB(96, 200, 124),
	Rare = Color3.fromRGB(84, 152, 255),
	Epic = Color3.fromRGB(176, 104, 255),
	Mythic = Color3.fromRGB(255, 124, 64),
	Singularity = Color3.fromRGB(255, 64, 144),
}

return Theme
