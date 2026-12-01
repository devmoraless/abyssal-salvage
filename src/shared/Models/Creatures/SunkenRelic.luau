--!strict
-- Rare, zone 1. An old diving helmet: a rust collar, a dark visor with one glowing crack, rivets and valves.
return function(b: any)
	b.add("Body", "Ball", { 2.0, 1.9, 2.0 }, { 0, 0, 0 }, "slate")
	b.add("Collar", "Cylinder", { 0.5, 2.3, 2.3 }, { 0, -0.95, 0 }, "rust", { rot = { 0, 0, 90 } })
	b.add("Visor", "Ball", { 1.1, 1.0, 0.5 }, { 0, 0.1, -0.95 }, "navy", { transparency = 0.1 })
	b.glow("VisorCrack", "Block", { 0.9, 0.2, 0.2 }, { 0, 0.12, -1.2 }, "cyan")
	b.mirror("Rivet", "Ball", { 0.3, 0.3, 0.3 }, { 0.95, 0.1, -0.5 }, "bone")
	b.add("Crown", "Block", { 0.6, 0.3, 0.6 }, { 0, 1.05, 0 }, "rust")
	b.mirror("Valve", "Cylinder", { 0.4, 0.5, 0.5 }, { 1.1, -0.2, 0.2 }, "rust")
end
