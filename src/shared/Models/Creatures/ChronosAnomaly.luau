--!strict
-- Mythic, zone 3. A glowing core inside three broken rings, one in each plane, with two gears and three gold marks.
local TWO_PI = math.pi * 2

return function(b: any)
	b.glow("Body", "Ball", { 1.8, 1.8, 1.8 }, { 0, 0, 0 }, "cyan")

	-- Ring A, around the vertical axis: six segments, each tangent to the circle.
	for index = 1, 6 do
		local angle = (index - 1) * TWO_PI / 6
		b.add(
			"RingA" .. index,
			"Block",
			{ 0.5, 0.5, 1.6 },
			{ 2.0 * math.cos(angle), 0, 2.0 * math.sin(angle) },
			"slate",
			{ rot = { 0, -math.deg(angle), 0 } }
		)
	end
	-- Ring B, around the front-back axis.
	for index = 1, 6 do
		local angle = (index - 1) * TWO_PI / 6
		b.add(
			"RingB" .. index,
			"Block",
			{ 2.4, 0.5, 0.5 },
			{ 3.0 * math.cos(angle), 3.0 * math.sin(angle), 0 },
			"steel",
			{ rot = { 0, 0, math.deg(angle) + 90 } }
		)
	end
	-- Ring C, around the side axis: four long segments.
	for index = 1, 4 do
		local angle = (index - 1) * TWO_PI / 4
		b.add(
			"RingC" .. index,
			"Block",
			{ 0.5, 0.5, 4.4 },
			{ 0, 4.0 * math.cos(angle), 4.0 * math.sin(angle) },
			"slate",
			{ rot = { math.deg(angle), 0, 0 } }
		)
	end

	b.add("Gear1", "Cylinder", { 0.5, 1.8, 1.8 }, { 0, 0, -3.4 }, "rust", { rot = { 0, 90, 0 } })
	b.add("Gear2", "Cylinder", { 0.5, 1.8, 1.8 }, { 0, 0, 3.4 }, "rust", { rot = { 0, 90, 0 } })
	for index = 1, 3 do
		local angle = (index - 1) * TWO_PI / 3
		b.glow(
			"GoldTick" .. index,
			"Ball",
			{ 0.4, 0.4, 0.4 },
			{ 2.4 * math.cos(angle), 0, 2.4 * math.sin(angle) },
			"gold"
		)
	end
end
