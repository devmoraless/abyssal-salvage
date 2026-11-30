--!strict
-- Uncommon, zone 1. A flat manta: a small body, two wide wings with dark tips and a glowing edge, a thin tail.
return function(b: any)
	b.add("Body", "Ball", { 1.6, 0.6, 2.0 }, { 0, 0, 0 }, "navy")
	b.mirror("Wing", "Block", { 2.2, 0.3, 1.5 }, { 1.55, 0, 0.1 }, "slate", { rot = { 0, 0, 8 } })
	b.mirror("WingTip", "Block", { 0.9, 0.3, 0.9 }, { 2.9, 0.05, 0.15 }, "navy")
	b.mirror("Eye", "Ball", { 0.4, 0.4, 0.4 }, { 0.45, 0.2, -0.85 }, "bone")
	b.add("Tail", "Block", { 0.3, 0.3, 1.8 }, { 0, 0, 1.9 }, "slate")
	b.mirrorGlow("Strip", "Block", { 1.6, 0.32, 0.32 }, { 1.7, 0.05, -0.55 }, "cyan")
end
