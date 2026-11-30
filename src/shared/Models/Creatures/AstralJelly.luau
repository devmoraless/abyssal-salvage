--!strict
-- Uncommon, zone 2. A translucent dome with a glowing star on top and eight hanging tentacles.
return function(b: any)
	b.add("Body", "Ball", { 1.2, 1.0, 1.2 }, { 0, 0, 0 }, "abyss")
	b.add("Bell", "Ball", { 2.4, 1.7, 2.4 }, { 0, 0.05, 0 }, "navy", { transparency = 0.2 })
	b.glow("StarGlow", "Ball", { 0.9, 0.3, 0.9 }, { 0, 0.8, 0 }, "cyan")
	for index = 1, 8 do
		local angle = (index - 1) * math.pi / 4
		b.add(
			"Tentacle" .. index,
			"Block",
			{ 0.2, 1.6, 0.2 },
			{ 0.8 * math.cos(angle), -1.3, 0.8 * math.sin(angle) },
			"slate"
		)
	end
end
