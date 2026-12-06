--!strict

local Combat = require("./CombatTypes")

export type Saved = {
	slotMoveIds: { Combat.SandboxMoveId },
	finisherMoveId: Combat.SandboxMoveId?,
}

export type MoveDisplay = { id: Combat.SandboxMoveId, label: string }
export type View = {
	equipped: Saved,
	available: { MoveDisplay },
	slotLimit: number,
	starterStandReady: boolean?,
	equippedStand: string?,
	ownedStands: { string }?,
}

return table.freeze({})
