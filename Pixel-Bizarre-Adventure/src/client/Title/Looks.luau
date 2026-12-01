--!strict
-- Appearance helpers for the title pages, on the shared starter catalog (the
-- same skin tones, hairstyles and hair colours the server's Creator offers).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local CampaignStarter = require(ReplicatedStorage.Shared.Data.CampaignStarter)

type Appearance = AppearanceTypes.Appearance
type Catalog = AppearanceTypes.Catalog

local Looks = {}

Looks.catalog = CampaignStarter.Catalog :: Catalog

function Looks.default(): Appearance
	local default = Looks.catalog.defaultAppearance
	return { skinToneId = default.skinToneId, hairStyleId = default.hairStyleId, hairColorHex = default.hairColorHex }
end

function Looks.swatchHex(id: string): string?
	for _, tone in Looks.catalog.skinTones do
		if tone.id == id then
			return tone.swatchHex
		end
	end
	return nil
end

function Looks.hairLabel(id: string): string
	for _, style in Looks.catalog.hairStyles do
		if style.id == id then
			return style.label
		end
	end
	return id
end

function Looks.hairColorLabel(hex: string?): string
	for _, color in Looks.catalog.hairColors or {} do
		if hex and string.upper(color.hex) == string.upper(hex) then
			return color.label
		end
	end
	return ""
end

-- Hairstyles the player may pick, in catalog order.
function Looks.legalHair(): { AppearanceTypes.HairStyleOption }
	local list = {}
	for _, style in Looks.catalog.hairStyles do
		if style.legality.canUse then
			table.insert(list, style)
		end
	end
	return list
end

-- The sprite layers for a look, as the server's snapshot would resolve them.
function Looks.spritesFor(look: Appearance): AppearanceTypes.AppearanceSprites
	local bodyKey, overlayKey, accentKey = nil, nil, nil
	for _, tone in Looks.catalog.skinTones do
		if tone.id == look.skinToneId then
			bodyKey = tone.bodySpriteKey
		end
	end
	for _, style in Looks.catalog.hairStyles do
		if style.id == look.hairStyleId then
			overlayKey, accentKey = style.overlaySpriteKey, style.accentSpriteKey
		end
	end
	return { bodySpriteKey = bodyKey, overlaySpriteKey = overlayKey, accentSpriteKey = accentKey }
end

-- The default source for random(); an integer in 1..n. Tests replace it.
Looks.rng = function(n: number): number
	return math.random(n)
end

-- A random skin tone, legal hairstyle and hair colour. `random(n)` returns an
-- integer in 1..n.
function Looks.random(random: ((n: number) -> number)?): Appearance
	local pick = random or Looks.rng
	local tones = Looks.catalog.skinTones
	local hair = Looks.legalHair()
	local colors = Looks.catalog.hairColors or {}
	local look = Looks.default()
	look.skinToneId = tones[pick(#tones)].id
	if #hair > 0 then
		look.hairStyleId = hair[pick(#hair)].id
	end
	if #colors > 0 then
		look.hairColorHex = colors[pick(#colors)].hex
	end
	return look
end

return Looks
