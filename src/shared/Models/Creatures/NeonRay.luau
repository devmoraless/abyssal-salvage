--!strict
-- Uncommon, zone 1. A flat manta: a small body, two wide delta wings swept back (a Wedge lying flat), a glowing trailing
-- edge and a thin tail.
return function(b: any)
	b.add("Body", "Ball", { 1.6, 0.6, 2.0 }, { 0, 0, 0 }, "navy")
	b.mirror("Wing", "Wedge", { 0.35, 3.0, 2.6 }, { 2.2, 0, 0.2 }, "slate", { rot = { 0, 0, -90 } })
	b.mirrorGlow("Strip", "Block", { 3.0, 0.35, 0.35 }, { 2.2, 0.05, 1.5 }, "cyan")
	b.mirror("Eye", "Ball", { 0.4, 0.4, 0.4 }, { 0.45, 0.2, -0.85 }, "bone")
	b.add("Tail", "Block", { 0.35, 0.35, 1.8 }, { 0, 0, 1.9 }, "slate")
end
