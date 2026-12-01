--!strict
-- Epic, zone 2. A sunken reactor: a glass-dark sphere around a glowing core, a rust containment ring of six broken
-- segments with three glowing studs, four cooling fins below and two side pipes. A violet spark on top is the second
-- accent. The ring is segments, not a disc, so the sphere and its core stay visible from above.
local TWO_PI = math.pi * 2

return function(b: any)
	b.add("Body", "Ball", { 3.0, 3.0, 3.0 }, { 0, 0, 0 }, "navy", { transparency = 0.4 })
	b.glow("Core", "Ball", { 1.7, 1.7, 1.7 }, { 0, 0, 0 }, "cyan")
	b.glow("CoreAccent", "Ball", { 0.5, 0.5, 0.5 }, { 0, 0.9, 0 }, "violet")
	for index = 1, 6 do
		local angle = (index - 1) * TWO_PI / 6
		b.add(
			"Ring" .. index,
			"Block",
			{ 0.5, 0.5, 1.8 },
			{ 2.1 * math.cos(angle), 0, 2.1 * math.sin(angle) },
			"rust",
			{ rot = { 0, -math.deg(angle), 0 } }
		)
	end
	for index = 1, 3 do
		local angle = (index - 1) * TWO_PI / 3
		b.glow(
			"RingGlow" .. index,
			"Ball",
			{ 0.5, 0.5, 0.5 },
			{ 2.1 * math.cos(angle), 0.4, 2.1 * math.sin(angle) },
			"cyan"
		)
	end
	for index = 1, 4 do
		local angle = (index - 1) * math.pi / 2 + math.pi / 4
		b.add(
			"Fin" .. index,
			"Block",
			{ 0.4, 1.4, 1.6 },
			{ 1.4 * math.cos(angle), -1.0, 1.4 * math.sin(angle) },
			"rust",
			{ rot = { 0, -math.deg(angle), 0 } }
		)
	end
	b.mirror("Pipe", "Cylinder", { 2.2, 0.5, 0.5 }, { 2.0, -0.8, 0 }, "steel")
end
