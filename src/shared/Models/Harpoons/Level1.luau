--!strict
-- Level 1, rust: old iron with a rope-wrapped grip and a plain head with two small barbs. No glow at all.
return function(b: any)
	b.add("Handle", "Cylinder", { 4.0, 0.34, 0.34 }, { 0, 0, 0 }, "rust", { rot = { 0, 90, 0 } })
	for index = 1, 3 do
		b.add(
			"GripWrap" .. index,
			"Cylinder",
			{ 0.35, 0.46, 0.46 },
			{ 0, 0, 0.5 + index * 0.4 },
			"bone",
			{ rot = { 0, 90, 0 } }
		)
	end
	b.add("Head", "Block", { 0.45, 0.45, 0.9 }, { 0, 0, -2.35 }, "steel")
	b.mirror("Barb", "Block", { 0.22, 0.22, 0.6 }, { 0.3, 0, -1.85 }, "steel", { rot = { 0, -30, 0 } })
end
