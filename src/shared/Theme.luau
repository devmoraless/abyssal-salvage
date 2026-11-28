--!strict
-- Owner: the design lock task (AS-004). The only place a color, font, size or spacing is typed: every screen reads it
-- from here (the design lint rejects a Color3 or a font anywhere else). Numbers are "design pixels": the UI is laid out
-- for a 720 px tall screen and a UIScale (Kit.scaleFor) grows it on bigger ones, never below 1, so a 44 design px touch
-- target is at least 44 real px on every device.
--
-- The three directions of the design lock live in Theme.variants. Theme.select(name) copies one into Theme.color,
-- Theme.font, Theme.radius, Theme.stroke and Theme.panel IN PLACE, so every screen that holds those tables sees the
-- change. Once the owner has picked a look (docs/DESIGN.md), the other two are deleted and `select` goes with them.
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
export type Variant = {
	label: string,
	idea: string,
	color: Palette,
	font: Fonts,
	cornerRadius: number,
	strokeThickness: number,
	panelTransparency: number,
}

local Theme = {}

-- Sizes, the same in every direction.
Theme.touchTarget = 44 -- minimum side of anything a finger presses
Theme.textSize = { small = 14, body = 18, title = 24, display = 34 }
Theme.spacing = { xs = 4, sm = 8, md = 12, lg = 16, xl = 24 }
Theme.hud = {
	margin = 12, -- from the edge of the screen
	rowHeight = 44,
	chipHeight = 32,
	coinsWidth = 140,
	harpoonWidth = 176,
	zoneWidth = 220,
	bannerWidth = 360,
	-- The mobile thumbstick (bottom left) and the jump button (bottom right) live in the lower part of the screen: the
	-- HUD stays in the top part and never reaches into the bottom third.
	keepClearBottom = 0.35,
}
Theme.referenceHeight = 720 -- the screen height the design pixels are drawn for
Theme.maxScale = 2.5

-- The mutation colors of GDD section 3.C, the same in every direction (the highlight of the carried model, the
-- reveal beam, the bestiary). Normal has no glow: a neutral grey.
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

-- The three directions. Same tokens, three personalities.
Theme.variants = {
	-- Deep sea seen through a sonar: near-black navy, a cold cyan accent, glassy panels, monospaced numbers.
	sonar = {
		label = "Sonar",
		idea = "Deep-sea sonar: near-black navy, cold cyan, glassy rounded panels, monospaced numbers.",
		color = {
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
		},
		font = { title = Enum.Font.GothamBold, body = Enum.Font.Gotham, number = Enum.Font.RobotoMono },
		cornerRadius = 10,
		strokeThickness = 1,
		panelTransparency = 0.18,
	},
	-- A captain's logbook: ink-blue paper, brass trim, a serif for titles, squarer corners.
	bitacora = {
		label = "Bitácora",
		idea = "Captain's logbook: ink-blue paper, brass trim, a serif for titles, squarer corners.",
		color = {
			bg = Color3.fromRGB(19, 24, 38),
			surface = Color3.fromRGB(31, 38, 58),
			surfaceRaised = Color3.fromRGB(44, 52, 76),
			outline = Color3.fromRGB(176, 141, 87),
			text = Color3.fromRGB(238, 228, 205),
			textMuted = Color3.fromRGB(160, 152, 132),
			accent = Color3.fromRGB(214, 170, 84),
			accentText = Color3.fromRGB(28, 22, 12),
			success = Color3.fromRGB(120, 190, 120),
			danger = Color3.fromRGB(210, 90, 80),
			warning = Color3.fromRGB(230, 180, 70),
			overlay = Color3.fromRGB(10, 12, 20),
		},
		font = { title = Enum.Font.Merriweather, body = Enum.Font.SourceSans, number = Enum.Font.SourceSansBold },
		cornerRadius = 4,
		strokeThickness = 2,
		panelTransparency = 0.04,
	},
	-- A shipyard: steel greys, safety orange, heavy condensed type, hard edges, solid panels.
	astillero = {
		label = "Astillero",
		idea = "Shipyard: steel greys, safety orange, heavy condensed type, hard edges, solid panels.",
		color = {
			bg = Color3.fromRGB(22, 24, 28),
			surface = Color3.fromRGB(38, 42, 48),
			surfaceRaised = Color3.fromRGB(54, 60, 68),
			outline = Color3.fromRGB(84, 92, 102),
			text = Color3.fromRGB(236, 238, 240),
			textMuted = Color3.fromRGB(150, 158, 168),
			accent = Color3.fromRGB(255, 122, 26),
			accentText = Color3.fromRGB(20, 12, 4),
			success = Color3.fromRGB(90, 200, 120),
			danger = Color3.fromRGB(240, 80, 70),
			warning = Color3.fromRGB(255, 190, 40),
			overlay = Color3.fromRGB(10, 11, 13),
		},
		font = { title = Enum.Font.Oswald, body = Enum.Font.GothamMedium, number = Enum.Font.Oswald },
		cornerRadius = 3,
		strokeThickness = 2,
		panelTransparency = 0,
	},
} :: { [string]: Variant }

-- The active direction. These tables are filled by select() and never replaced, so a screen can keep a reference.
Theme.color = {} :: any
Theme.font = {} :: any
Theme.radius = { md = 0 }
Theme.stroke = { thickness = 0 }
Theme.panel = { transparency = 0 }
Theme.current = ""

-- Makes `name` the active direction. False (and nothing changes) for a name that does not exist.
function Theme.select(name: string): boolean
	local variant = Theme.variants[name]
	if variant == nil then
		return false
	end
	for key, value in variant.color do
		Theme.color[key] = value
	end
	for key, value in variant.font do
		Theme.font[key] = value
	end
	Theme.radius.md = variant.cornerRadius
	Theme.stroke.thickness = variant.strokeThickness
	Theme.panel.transparency = variant.panelTransparency
	Theme.current = name
	return true
end

Theme.select("sonar")

return Theme
