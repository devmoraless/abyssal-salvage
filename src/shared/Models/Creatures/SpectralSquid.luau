--!strict
-- Rare, zone 2. A long mantle with two glowing fins, two big glowing eyes, eight short arms and two long feeders.
return function(b: any)
	b.add("Body", "Ball", { 1.4, 1.4, 3.4 }, { 0, 0, 0 }, "navy")
	b.add("Head", "Ball", { 1.2, 1.2, 1.2 }, { 0, 0, -1.9 }, "slate")
	b.mirrorGlow("Fin", "Wedge", { 0.25, 1.4, 1.6 }, { 1.4, 0, 0.9 }, "cyan", { rot = { 0, 0, -90 } })
	b.mirrorGlow("Eye", "Ball", { 0.5, 0.5, 0.5 }, { 0.7, 0.15, -2.2 }, "cyan")
	for index = 1, 8 do
		local angle = (index - 1) * math.pi / 4
		b.add(
			"Arm" .. index,
			"Block",
			{ 0.25, 0.25, 1.4 },
			{ 0.45 * math.cos(angle), 0.45 * math.sin(angle), -2.9 },
			"slate"
		)
	end
	b.mirror("Feeder", "Block", { 0.25, 0.25, 2.6 }, { 0.25, -0.1, -3.5 }, "steel")
end
