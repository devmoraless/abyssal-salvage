--!strict
-- Level 4, quantum: a thin dark core rod with five segments floating apart along a line, held together by sparks of
-- light in the gaps (cyan above, violet below), and a steel head.
return function(b: any)
	b.add("Handle", "Cylinder", { 4.0, 0.3, 0.3 }, { 0, 0, 0 }, "abyss", { rot = { 0, 90, 0 } })
	for index = 1, 5 do
		b.add("Segment" .. index, "Block", { 0.55, 0.55, 0.55 }, { 0, 0, -2.4 + index * 0.8 }, "steel")
	end
	for index = 1, 3 do
		b.glow("Spark" .. index, "Ball", { 0.3, 0.3, 0.3 }, { 0, 0.15, -2.4 + index * 0.8 + 0.4 }, "cyan")
		b.glow("SparkViolet" .. index, "Ball", { 0.3, 0.3, 0.3 }, { 0, -0.15, -2.4 + index * 0.8 + 0.4 }, "violet")
	end
	b.add("Head", "Block", { 0.5, 0.5, 1.0 }, { 0, 0, -2.5 }, "steel")
end
