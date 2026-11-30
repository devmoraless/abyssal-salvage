--!strict
-- Epic, zone 2. A sunken reactor: a glass-dark sphere around a glowing core, a rust containment ring with a glowing
-- edge, four cooling fins below and two side pipes. A violet spark on top is the second accent.
return function(b: any)
	b.add("Body", "Ball", { 3.0, 3.0, 3.0 }, { 0, 0, 0 }, "navy", { transparency = 0.4 })
	b.glow("Core", "Ball", { 1.7, 1.7, 1.7 }, { 0, 0, 0 }, "cyan")
	b.add("Ring", "Cylinder", { 0.4, 4.2, 4.2 }, { 0, 0, 0 }, "rust", { rot = { 0, 0, 90 } })
	b.glow("RingGlow", "Cylinder", { 0.3, 4.3, 4.3 }, { 0, 0.3, 0 }, "cyan", { rot = { 0, 0, 90 } })
	b.glow("CoreAccent", "Ball", { 0.5, 0.5, 0.5 }, { 0, 0.9, 0 }, "violet")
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
