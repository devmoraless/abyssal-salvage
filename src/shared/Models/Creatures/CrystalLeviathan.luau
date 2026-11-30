--!strict
-- Epic, zone 3. A dark armored serpent's head and neck with a crown of glowing crystals (cyan, two of them violet).
return function(b: any)
	b.add("Body", "Ball", { 2.4, 2.2, 3.0 }, { 0, 0, 0 }, "navy")
	b.add("Neck1", "Ball", { 1.9, 1.9, 1.9 }, { 0, -0.6, 2.0 }, "slate")
	b.add("Neck2", "Ball", { 1.6, 1.6, 1.6 }, { 0, -1.1, 3.4 }, "navy")
	b.add("Jaw", "Block", { 1.3, 0.5, 1.5 }, { 0, -0.9, -1.5 }, "slate")
	b.mirrorGlow("Eye", "Ball", { 0.4, 0.4, 0.4 }, { 0.75, 0.5, -1.2 }, "cyan")
	b.glow("Crystal1", "Block", { 0.5, 2.0, 0.5 }, { 0, 1.9, -0.6 }, "cyan")
	b.glow("Crystal2", "Block", { 0.5, 2.6, 0.5 }, { 0, 2.0, 0.3 }, "cyan")
	b.glow("Crystal3", "Block", { 0.5, 1.8, 0.5 }, { 0, 1.7, 1.2 }, "cyan")
	b.glow("Crystal4", "Block", { 0.45, 1.4, 0.45 }, { 0.7, 1.4, -0.2 }, "cyan", { rot = { 0, 0, -25 } })
	b.glow("Crystal5", "Block", { 0.45, 1.4, 0.45 }, { -0.7, 1.4, -0.2 }, "cyan", { rot = { 0, 0, 25 } })
	b.glow("CrystalViolet1", "Block", { 0.4, 1.2, 0.4 }, { 0.9, 1.2, 1.0 }, "violet", { rot = { 0, 0, -30 } })
	b.glow("CrystalViolet2", "Block", { 0.4, 1.2, 0.4 }, { -0.9, 1.2, 1.0 }, "violet", { rot = { 0, 0, 30 } })
end
