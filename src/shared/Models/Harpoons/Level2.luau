--!strict
-- Level 2, titanium: a clean steel shaft with three bands and a pommel, a sharper head, and one thin cyan line along it.
return function(b: any)
	b.add("Handle", "Cylinder", { 4.0, 0.34, 0.34 }, { 0, 0, 0 }, "steel", { rot = { 0, 90, 0 } })
	for index = 1, 3 do
		b.add(
			"Band" .. index,
			"Cylinder",
			{ 0.3, 0.52, 0.52 },
			{ 0, 0, -1.6 + index * 1.0 },
			"slate",
			{ rot = { 0, 90, 0 } }
		)
	end
	b.add("Head", "Block", { 0.5, 0.5, 1.0 }, { 0, 0, -2.4 }, "steel")
	b.mirror("Barb", "Block", { 0.22, 0.22, 0.7 }, { 0.32, 0, -1.9 }, "slate", { rot = { 0, -28, 0 } })
	b.glow("Line", "Block", { 0.2, 0.2, 3.2 }, { 0, 0.19, -0.2 }, "cyan")
	b.add("Pommel", "Ball", { 0.5, 0.5, 0.5 }, { 0, 0, 2.15 }, "slate")
end
