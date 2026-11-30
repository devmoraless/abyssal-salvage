--!strict
-- Singularity, zone 3, the showpiece: the most complex silhouette and the only model whose two glows are both spread
-- over it. A long body with a neck and a horned head, two wide wings with glowing ribs, legs and a three-part tail
-- that ends in a violet light. Eyes cyan; horn tips, ribs and the tail tip violet.
return function(b: any)
	b.add("Body", "Ball", { 3.0, 2.6, 5.0 }, { 0, 0, 0 }, "navy")
	b.add("Neck", "Ball", { 1.6, 1.6, 2.2 }, { 0, 0.5, -3.0 }, "slate")
	b.add("Head", "Ball", { 1.9, 1.5, 2.2 }, { 0, 0.9, -4.4 }, "navy")
	b.add("Jaw", "Block", { 1.2, 0.4, 1.5 }, { 0, 0.2, -5.3 }, "slate")
	b.mirror("Horn", "Block", { 0.3, 1.6, 0.3 }, { 0.6, 2.0, -4.0 }, "bone", { rot = { 0, 0, -25 } })
	b.mirrorGlow("HornTip", "Ball", { 0.4, 0.4, 0.4 }, { 0.94, 2.73, -4.0 }, "violet")
	b.mirrorGlow("Eye", "Ball", { 0.4, 0.4, 0.4 }, { 0.55, 1.2, -5.0 }, "cyan")
	b.mirror("Wing", "Block", { 4.2, 0.3, 2.6 }, { 3.8, 1.0, 0.4 }, "slate", { rot = { 0, 0, -12 } })
	b.mirrorGlow("Rib1", "Block", { 4.0, 0.3, 0.3 }, { 3.9, 1.2, -0.3 }, "violet", { rot = { 0, 0, -12 } })
	b.mirrorGlow("Rib2", "Block", { 4.0, 0.3, 0.3 }, { 3.9, 1.2, 1.0 }, "violet", { rot = { 0, 0, -12 } })
	b.add("Tail1", "Ball", { 1.6, 1.4, 2.6 }, { 0, -0.1, 3.4 }, "slate")
	b.add("Tail2", "Ball", { 1.1, 1.0, 2.4 }, { 0, -0.2, 5.5 }, "navy")
	b.add("Tail3", "Block", { 0.8, 0.7, 2.2 }, { 0, -0.2, 7.3 }, "slate")
	b.glow("TailTip", "Ball", { 0.5, 0.5, 0.5 }, { 0, -0.2, 8.6 }, "violet")
	b.mirror("Leg", "Block", { 0.8, 1.2, 0.9 }, { 1.0, -1.6, 0.8 }, "slate")
end
