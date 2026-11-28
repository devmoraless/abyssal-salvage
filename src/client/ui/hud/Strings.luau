--!strict
-- The HUD's player-visible text, in Spanish (the GDD's language), and the small pure helpers around it. Code and
-- comments stay in English. Harpoon names are GDD section 3.A; zone names are GDD section 4.
local Strings = {}

Strings.harpoonNames = {
	"Arpón Oxidado",
	"Arpón de Titanio",
	"Arpón Bioluminiscente",
	"Arpón Cuántico",
	"Arpón del Vacío",
}

-- Zone name as the layout calls it -> what the player reads.
Strings.zoneNames = {
	Arrecife = "Arrecife",
	ZonaCrepuscular = "Zona Crepuscular",
	Abismo = "Abismo",
}
Strings.platform = "Plataforma central"
Strings.dock = "Muelle"
Strings.openSea = "Mar abierto"
Strings.zoneLabel = "Zona"

-- "$ 1.250": whole coins with a dot between thousands, as Spanish writes them. A value that is not a number is 0.
function Strings.coins(amount: number): string
	local whole = if type(amount) == "number"
			and amount == amount
			and amount > -math.huge
			and amount < math.huge
		then math.floor(amount)
		else 0
	local digits = tostring(math.abs(whole))
	local grouped = digits:reverse():gsub("(%d%d%d)", "%1."):reverse()
	if string.sub(grouped, 1, 1) == "." then
		grouped = string.sub(grouped, 2)
	end
	return (if whole < 0 then "-$ " else "$ ") .. grouped
end

-- "Arpón Nv 3" for the compact chip. The level is clamped to the five harpoons that exist.
function Strings.harpoonChip(level: number): string
	local n = if type(level) == "number" and level == level
		then math.clamp(math.floor(level), 1, #Strings.harpoonNames)
		else 1
	return "Arpón Nv " .. n
end

function Strings.harpoonName(level: number): string
	local n = if type(level) == "number" and level == level
		then math.clamp(math.floor(level), 1, #Strings.harpoonNames)
		else 1
	return Strings.harpoonNames[n]
end

-- Which place is under (x, z)? The platform first: the Reef now surrounds it (the water around the rig is fishable), so
-- its footprint is inside a zone box, but a player standing on the deck is on the platform, not "in the Reef". Then the
-- deepest fishing zone whose footprint contains the point (height is ignored: the player stands on the dock, above the
-- water), then the dock, then open sea. `layout` is MapLayout.
function Strings.zoneAt(layout: any, x: number, z: number): string
	local deck = layout.rig.deck
	if math.abs(x - deck.center.x) <= deck.size.x / 2 and math.abs(z - deck.center.z) <= deck.size.z / 2 then
		return Strings.platform
	end
	local bestTier, bestName = 0, nil
	for _, zone in layout.zones do
		local c, s = zone.center, zone.size
		if math.abs(x - c.x) <= s.x / 2 and math.abs(z - c.z) <= s.z / 2 and zone.tier > bestTier then
			bestTier, bestName = zone.tier, zone.name
		end
	end
	if bestName then
		return Strings.zoneNames[bestName] or bestName
	end
	for _, dock in layout.docks do
		if math.abs(x - dock.center.x) <= dock.size.x / 2 and math.abs(z - dock.center.z) <= dock.size.z / 2 then
			return Strings.dock
		end
	end
	return Strings.openSea
end

return Strings
