--!strict
-- What the world looks like during Crimson Tide: red fog and a red ColorCorrectionEffect, put back afterwards.
-- Pure like MapLayout/Build: the Lighting service, the Theme and the effect constructor are injected, so Lune tests
-- it with real Instances from @lune/roblox. No color is typed here: both reds are mixed from the Theme palette.
--
--   local atmosphere = Atmosphere.new(Lighting, { theme = Theme, newEffect = function() return Instance.new(...) end })
--   atmosphere:set(true)    -- red; calling it again changes nothing
--   atmosphere:set(false)   -- the fog color from before is back and our effect is destroyed
local Atmosphere = {}
Atmosphere.__index = Atmosphere

Atmosphere.EFFECT_NAME = "CrimsonTide"

-- TO VALIDATE in Studio: how red. Fog = danger darkened toward bg; tint = text pulled toward danger.
Atmosphere.FOG_SHADE = 0.35
Atmosphere.TINT_STRENGTH = 0.7
Atmosphere.SATURATION = 0.1
Atmosphere.CONTRAST = 0.1

export type Deps = { theme: any, newEffect: () -> any }

function Atmosphere.new(lighting: any, deps: Deps): any
	return setmetatable({ _lighting = lighting, _deps = deps, _saved = nil, _effect = nil }, Atmosphere)
end

function Atmosphere.set(self: any, active: boolean)
	local lighting = self._lighting
	if active then
		local color = self._deps.theme.color
		if self._saved == nil then
			self._saved = { fogColor = lighting.FogColor }
		end
		lighting.FogColor = color.danger:Lerp(color.bg, Atmosphere.FOG_SHADE)
		if self._effect == nil or self._effect.Parent ~= lighting then
			local effect = self._deps.newEffect()
			effect.Name = Atmosphere.EFFECT_NAME
			effect.TintColor = color.text:Lerp(color.danger, Atmosphere.TINT_STRENGTH)
			effect.Saturation = Atmosphere.SATURATION
			effect.Contrast = Atmosphere.CONTRAST
			effect.Parent = lighting
			self._effect = effect
		end
		return
	end
	if self._saved ~= nil then
		lighting.FogColor = self._saved.fogColor
		self._saved = nil
	end
	if self._effect ~= nil then
		self._effect:Destroy()
		self._effect = nil
	end
end

return Atmosphere
