--!strict
-- The colors of the low-poly fallback models (AS-024, AS-025): docs/art/STYLE.md as numbers. Dark, desaturated bodies
-- (navy, slate, rust, bone) so the glow reads as the only light, and four glow colors: the base cyan of the Theme and,
-- for rarer models, a second accent from the mutation colors. Pure data (plain {r, g, b} tuples): the builders turn them
-- into Color3 with the engine they are given, so Lune tests them without Studio. This is the art palette of 3D models,
-- not UI: UI colors live only in Theme.luau, and every line here says so for the design lint.
local Palette = {}

-- Body colors: what a model is made of.
Palette.rgb = {
	abyss = { 8, 14, 22 }, -- design-lint: ok (art palette, not UI)
	navy = { 14, 34, 54 }, -- design-lint: ok (art palette, not UI)
	slate = { 52, 68, 84 }, -- design-lint: ok (art palette, not UI)
	steel = { 88, 106, 122 }, -- design-lint: ok (art palette, not UI)
	rust = { 112, 60, 40 }, -- design-lint: ok (art palette, not UI)
	bone = { 196, 184, 160 }, -- design-lint: ok (art palette, not UI)
	-- Glow colors: only these are ever Neon (STYLE.md: one glow per model, a second accent for the rarer ones).
	cyan = { 0, 229, 200 }, -- design-lint: ok (art palette, not UI)
	mint = { 0, 245, 212 }, -- design-lint: ok (art palette, not UI)
	violet = { 155, 93, 229 }, -- design-lint: ok (art palette, not UI)
	gold = { 251, 191, 36 }, -- design-lint: ok (art palette, not UI)
} :: { [string]: { number } }

-- Which of the colors above glow.
Palette.glow = { cyan = true, mint = true, violet = true, gold = true } :: { [string]: boolean }

-- The color for `name` through the engine's Color3 (`env.Color3.fromRGB`), or nil for a name that is not in the palette.
function Palette.color(env: any, name: any): any?
	local rgb = if type(name) == "string" then Palette.rgb[name] else nil
	if rgb == nil then
		return nil
	end
	return env.Color3.fromRGB(rgb[1], rgb[2], rgb[3]) -- design-lint: ok (art palette, not UI)
end

return Palette
