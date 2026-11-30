--!strict
-- Common, zone 1. A compact round fish with a lure: the light on its stalk is the one glow.
return function(b: any)
	b.add("Body", "Ball", { 1.5, 1.5, 2.4 }, { 0, 0, 0 }, "navy")
	b.add("Jaw", "Block", { 1.0, 0.3, 0.8 }, { 0, -0.55, -0.95 }, "slate")
	b.mirror("Eye", "Ball", { 0.38, 0.38, 0.38 }, { 0.5, 0.25, -0.85 }, "bone")
	b.add("Tail", "Block", { 0.25, 1.1, 0.8 }, { 0, 0.05, 1.5 }, "slate")
	b.add("DorsalFin", "Block", { 0.22, 0.7, 0.9 }, { 0, 0.95, 0.2 }, "slate")
	b.add("LureStalk", "Block", { 0.2, 0.9, 0.2 }, { 0, 1.2, -0.85 }, "bone")
	b.glow("Lantern", "Ball", { 0.5, 0.5, 0.5 }, { 0, 1.8, -0.95 }, "cyan")
end
