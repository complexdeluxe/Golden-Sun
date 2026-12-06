--!strict
-- Title menu contracts: player settings, character name checks, and the
-- Server Select directory.

local CombatTypes = require("./CombatTypes")
local Appearance = require("./CharacterAppearanceTypes")

export type QteMode = CombatTypes.QteMode

-- Saved on the player's profile row under `settings`.
export type Settings = {
	version: number,
	-- Starting QTE mode for every fight. The in-fight toggle still changes it.
	qteMode: QteMode,
	-- A white dashed ring over the Manual ring's gold target window.
	colorblindRing: boolean,
	-- Menacing glyphs (Bizarre bloodline, menus) and hit shake.
	menacingFx: boolean,
	-- Title screen dot scroll and star spin.
	titleScroll: boolean,
	titleSpin: boolean,
	-- 0 to 100, in steps of 10.
	masterVolume: number,
	musicVolume: number,
	sfxVolume: number,
	-- Mute game audio when Roblox window loses focus.
	muteUnfocused: boolean,
	-- True = fill available viewport smoothly; false = whole-number integer step lock.
	viewportFill: boolean,
}

export type SaveSettingsResponse = { ok: true, settings: Settings } | { ok: false, message: string, settings: Settings }

export type CharacterSlotCustomization =
	{ kind: "RollBloodline", index: number }
	| { kind: "UpdateSlot", index: number, characterId: string, firstName: string?, appearance: Appearance.Appearance? }
	| { kind: "RerollSlotBloodline", index: number, characterId: string, requestId: string }

export type CheckNameResponse = { ok: true, name: string } | { ok: false, message: string }

-- One live server as the directory lists it.
export type ServerEntry = {
	jobId: string,
	name: string,
	players: number,
	maxPlayers: number,
	startedAt: number,
	-- Friends of the asking player in this server, by display name.
	friends: { string },
	-- True for the server the asking player is in right now.
	isCurrent: boolean,
}

export type DirectoryHealth = "Healthy" | "Degraded" | "LocalOnly"

export type ListServersResponse = {
	ok: true,
	servers: { ServerEntry },
	-- This server's private code when it is a private server, for sharing.
	privateCode: string?,
	-- False in Studio, where teleports can't run.
	canTeleport: boolean,
	refreshedAt: number,
	directoryHealth: DirectoryHealth,
}

export type JoinResponse = { ok: true, message: string? } | { ok: false, message: string }

export type CreatePrivateResponse = { ok: true, code: string } | { ok: false, message: string }

local Title = {}

Title.SETTINGS_VERSION = 1

Title.DEFAULT_SETTINGS = table.freeze({
	version = Title.SETTINGS_VERSION,
	qteMode = "Manual" :: QteMode,
	colorblindRing = false,
	menacingFx = true,
	titleScroll = true,
	titleSpin = false,
	masterVolume = 50,
	musicVolume = 70,
	sfxVolume = 90,
	muteUnfocused = true,
	viewportFill = true,
} :: Settings)

local QTE_MODES: { [string]: boolean } = { Manual = true, AutoGood = true, UntimedCue = true }

local function volume(value: unknown, fallback: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.round(value / 10) * 10, 0, 100)
end

local function flag(value: unknown, fallback: boolean): boolean
	if type(value) == "boolean" then
		return value
	end
	return fallback
end

-- Any stored or sent value becomes a complete, legal Settings table.
function Title.sanitizeSettings(raw: unknown): Settings
	local d = Title.DEFAULT_SETTINGS
	local t: { [string]: unknown } = if type(raw) == "table" then raw :: { [string]: unknown } else {}
	local mode = t.qteMode
	return {
		version = Title.SETTINGS_VERSION,
		qteMode = if type(mode) == "string" and QTE_MODES[mode] then mode :: QteMode else d.qteMode,
		colorblindRing = flag(t.colorblindRing, d.colorblindRing),
		menacingFx = flag(t.menacingFx, d.menacingFx),
		titleScroll = flag(t.titleScroll, d.titleScroll),
		titleSpin = flag(t.titleSpin, d.titleSpin),
		masterVolume = volume(t.masterVolume, d.masterVolume),
		musicVolume = volume(t.musicVolume, d.musicVolume),
		sfxVolume = volume(t.sfxVolume, d.sfxVolume),
		muteUnfocused = flag(t.muteUnfocused, d.muteUnfocused),
		viewportFill = flag(t.viewportFill, d.viewportFill),
	}
end

function Title.directoryHealth(studio: boolean, readOk: boolean, heartbeatOk: boolean?): DirectoryHealth
	if studio then return "LocalOnly" end
	return if readOk and heartbeatOk ~= false then "Healthy" else "Degraded"
end

return table.freeze(Title)
