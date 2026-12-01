--!strict
-- Level 3, bioluminescent: a dark shaft that looks grown, a glowing crystal head, two glowing fangs and a vein of light.
return function(b: any)
	b.add("Handle", "Cylinder", { 4.0, 0.34, 0.34 }, { 0, 0, 0 }, "navy", { rot = { 0, 90, 0 } })
	b.add("Head", "Block", { 0.5, 0.5, 1.0 }, { 0, 0, -2.4 }, "abyss")
	b.glow("HeadGlow", "Block", { 0.3, 0.3, 0.7 }, { 0, 0, -3.0 }, "cyan")
	b.mirrorGlow("Fang", "Block", { 0.2, 0.2, 0.8 }, { 0.4, 0, -1.9 }, "cyan", { rot = { 0, -25, 0 } })
	b.glow("Vein1", "Block", { 0.2, 0.2, 1.2 }, { 0, 0.19, 0.3 }, "cyan")
	b.add("Collar1", "Cylinder", { 0.3, 0.5, 0.5 }, { 0, 0, -1.2 }, "slate", { rot = { 0, 90, 0 } })
	b.add("Collar2", "Cylinder", { 0.3, 0.5, 0.5 }, { 0, 0, 1.2 }, "slate", { rot = { 0, 90, 0 } })
	b.mirror("Fork", "Block", { 0.25, 0.25, 0.9 }, { 0.35, 0, 1.9 }, "navy", { rot = { 0, 20, 0 } })
	b.add("Pommel", "Ball", { 0.45, 0.45, 0.45 }, { 0, 0, 2.4 }, "navy")
end
