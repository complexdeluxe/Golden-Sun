--!strict
-- The shape every campaign screen shares, and what the controller lets a
-- screen do. A screen only draws the snapshot and asks for actions; the
-- controller adds the session ID and revision and talks to the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local Phase4Client = require(script.Parent.Parent.Phase4.Phase4Client)
local ActionClient = require(script.Parent.Parent.Net.ActionClient)

-- Who the player is, from the save slot (the server doesn't know the name).
export type Identity = { name: string?, bloodline: string?, gender: string? }

export type Actions = {
	-- The action fields without sessionId / expectedRevision, for example
	-- { kind = "Navigate", destination = "Hub" }.
	submit: (fields: { [string]: any }) -> boolean,
	toast: (message: string) -> (),
	isMock: boolean,
	-- Mock only: finish the current encounter (Act combat is not wired yet).
	resolveEncounter: ((outcome: "Clear" | "Defeat" | "Retreat") -> ())?,
	-- The Phase 4 economy client for the Hub stations. Yields while the remotes
	-- are found the first time. Nil without the game server (offline mock).
	phase4: () -> Phase4Client.Client?,
	-- The lineage client for the Hall of Ancestors and the Castle final-attempt
	-- check. Same caching and nil rules as phase4.
	lineage: () -> ActionClient.Client?,
	-- The activity client for Auto-Battle and Expeditions. Same caching and nil
	-- rules as phase4.
	activity: () -> ActionClient.Client?,
	-- Fetch the Campaign snapshot again, for example after leaving a station
	-- that spent Yen.
	refreshCampaign: () -> (),
	identity: Identity?,
}

export type Screen = {
	render: (self: Screen, snapshot: HubTypes.CampaignSnapshot) -> (),
	setBusy: (self: Screen, busy: boolean) -> (),
	destroy: (self: Screen) -> (),
}

return {}
