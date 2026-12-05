--!strict

-- Central Stand roster readiness config.
-- Flip `ready = false` (or move into `idleOnly`) to hide or downgrade Stands
-- whose combat move animations are not ready yet.

export type StandStatus = "Ready" | "IdleOnly" | "Disabled"

export type Entry = {
	id: string,
	name: string,
	status: StandStatus,
	spriteKey: string?,
}

local StandRosterConfig = {}

StandRosterConfig.ReadyStands = {
	silver_chariot = { id = "silver_chariot", name = "Silver Chariot", status = "Ready", spriteKey = "SilverChariotSheet" },
	magicians_red = { id = "magicians_red", name = "Magician's Red", status = "Ready", spriteKey = "MagiciansRedSheet" },
	hierophant_green = { id = "hierophant_green", name = "Hierophant Green", status = "Ready", spriteKey = "HierophantGreenSheet" },
	star_platinum = { id = "star_platinum", name = "Star Platinum", status = "Ready", spriteKey = "StarPlatinumSheet" },
	the_world = { id = "the_world", name = "The World", status = "Ready", spriteKey = "TheWorldSheet" },
	emperor = { id = "emperor", name = "Emperor", status = "Ready", spriteKey = "EmperorSheet" },
	anubis = { id = "anubis", name = "Anubis", status = "Ready", spriteKey = "AnubisSheet" },
} :: { [string]: Entry }

StandRosterConfig.IdleOnlyStands = {
	hermit_purple = { id = "hermit_purple", name = "Hermit Purple", status = "IdleOnly" },
	the_hand = { id = "the_hand", name = "The Hand", status = "IdleOnly" },
	killer_queen = { id = "killer_queen", name = "Killer Queen", status = "IdleOnly" },
} :: { [string]: Entry }

function StandRosterConfig.isReady(standId: string): boolean
	local entry = StandRosterConfig.ReadyStands[standId]
	return entry ~= nil and entry.status == "Ready"
end

function StandRosterConfig.statusFor(standId: string): StandStatus
	local ready = StandRosterConfig.ReadyStands[standId]
	if ready then
		return ready.status
	end
	local idle = StandRosterConfig.IdleOnlyStands[standId]
	if idle then
		return idle.status
	end
	return "Disabled"
end

return StandRosterConfig
