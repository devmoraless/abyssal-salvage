--!strict
-- Level 5, void: a black shaft and a head crowned with five glowing violet prongs, two violet runes along the shaft and a
-- cyan spark in the middle of the crown. The most complex one, and the only one led by violet.
return function(b: any)
	b.add("Handle", "Cylinder", { 4.0, 0.34, 0.34 }, { 0, 0, 0 }, "abyss", { rot = { 0, 90, 0 } })
	b.add("HeadBase", "Block", { 0.7, 0.7, 0.9 }, { 0, 0, -2.3 }, "abyss")
	b.glow("Prong1", "Block", { 0.3, 0.3, 1.4 }, { 0, 0, -3.2 }, "violet")
	b.mirrorGlow("Prong2", "Block", { 0.25, 0.25, 1.1 }, { 0.35, 0, -3.0 }, "violet", { rot = { 0, -20, 0 } })
	b.mirrorGlow("Prong3", "Block", { 0.25, 0.25, 0.9 }, { 0.7, 0, -2.8 }, "violet", { rot = { 0, -40, 0 } })
	b.glow("Accent", "Ball", { 0.4, 0.4, 0.4 }, { 0, 0.45, -2.3 }, "cyan")
	b.glow("Rune1", "Block", { 0.25, 0.25, 0.6 }, { 0, 0.2, -0.6 }, "violet")
	b.glow("Rune2", "Block", { 0.25, 0.25, 0.6 }, { 0, 0.2, 0.6 }, "violet")
	b.add("Collar1", "Cylinder", { 0.3, 0.55, 0.55 }, { 0, 0, -1.3 }, "abyss", { rot = { 0, 90, 0 } })
	b.add("Collar2", "Cylinder", { 0.3, 0.55, 0.55 }, { 0, 0, 1.3 }, "abyss", { rot = { 0, 90, 0 } })
	b.add("Pommel", "Ball", { 0.5, 0.5, 0.5 }, { 0, 0, 2.2 }, "abyss")
	b.mirror("Fin", "Block", { 0.25, 0.8, 0.6 }, { 0.3, 0, 1.6 }, "abyss")
end
