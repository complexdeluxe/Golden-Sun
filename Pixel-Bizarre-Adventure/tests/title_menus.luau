--!strict

local Title = require("../src/shared/Contracts/TitleTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")
local CharacterName = require("../src/shared/Core/CharacterName")
local Directory = require("../src/shared/Core/ServerDirectory")

-- Settings ---------------------------------------------------------------------------
local defaults = Title.sanitizeSettings(nil)
for key, value in Title.DEFAULT_SETTINGS :: any do
	assert((defaults :: any)[key] == value, "default " .. key)
end
local cleaned = Title.sanitizeSettings({
	qteMode = "Turbo", colorblindRing = "yes", menacingFx = false, titleSpin = true,
	masterVolume = 143, musicVolume = -5, sfxVolume = 44, extra = "dropped",
})
assert(cleaned.qteMode == "Manual" and cleaned.colorblindRing == false and cleaned.menacingFx == false)
assert(cleaned.titleSpin == true and cleaned.titleScroll == true)
assert(cleaned.masterVolume == 100 and cleaned.musicVolume == 0 and cleaned.sfxVolume == 40)
assert((cleaned :: any).extra == nil)
assert(Title.sanitizeSettings({ qteMode = "UntimedCue" }).qteMode == "UntimedCue")
assert(Title.sanitizeSettings({ masterVolume = 0 / 0 }).masterVolume == Title.DEFAULT_SETTINGS.masterVolume)

-- Names ------------------------------------------------------------------------------
local function name(raw: string): string?
	return (CharacterName.clean(raw))
end
assert(name("  John   D. Gold ") == "John D. Gold")
assert(name("J.J.") == "J.J.")
assert(name("Mary-Ann") == "Mary-Ann")
assert(name("O'Neil") == "O'Neil")
assert(name("") == nil and name("   ") == nil)
assert(name(".John") == nil, "must start with a letter")
assert(name("John..D") == nil, "no two marks in a row")
assert(name("John3") == nil and name("Jo_hn") == nil)
assert(name(string.rep("a", CharacterName.MAX)) ~= nil)
assert(name(string.rep("a", CharacterName.MAX + 1)) == nil)

-- Server directory --------------------------------------------------------------------
assert(Title.directoryHealth(false, true, true) == "Healthy")
assert(Title.directoryHealth(false, true, false) == "Degraded")
assert(Title.directoryHealth(false, false, true) == "Degraded")
assert(Title.directoryHealth(true, false, nil) == "LocalOnly")
local nameA = Directory.nameFor("job-a")
assert(nameA == Directory.nameFor("job-a"), "names are stable")
assert(string.match(nameA, "^.+ #%d%d$") ~= nil, nameA)

local records: { Directory.Record } = {
	{ jobId = "here", players = 3, maxPlayers = 20, startedAt = 0, userIds = { 1, 2, 3 }, displayNames = { "Me", "B", "C" } },
	{ jobId = "big", players = 18, maxPlayers = 20, startedAt = 0, userIds = {}, displayNames = {} },
	{ jobId = "full", players = 20, maxPlayers = 20, startedAt = 0, userIds = { 9 }, displayNames = { "Pal" } },
	{ jobId = "small", players = 2, maxPlayers = 20, startedAt = 0, userIds = { 7 }, displayNames = { "Friend" } },
	{ jobId = "empty", players = 1, maxPlayers = 20, startedAt = 0, userIds = {}, displayNames = {} },
}
local entries = Directory.entries(records, { [7] = true, [9] = true }, "here")
-- Friends first (not-full before full), then fuller servers.
assert(entries[1].jobId == "small" and entries[1].friends[1] == "Friend")
assert(entries[2].jobId == "full")
assert(entries[3].jobId == "big" and entries[4].jobId == "here" and entries[5].jobId == "empty")
assert(entries[4].isCurrent and not entries[1].isCurrent)
local quick = Directory.quickJoin(entries)
assert(quick and quick.jobId == "small")
local onlyHere = Directory.entries({ records[1] }, {}, "here")
assert(Directory.quickJoin(onlyHere) == nil, "never quick-joins the current server")

local n = 0
local code = Directory.makeCode(function(size)
	n += 1
	return (n % size) + 1
end)
assert(#code == Directory.CODE_LENGTH and Directory.normalizeCode(code) == code)
assert(Directory.normalizeCode(" ab-cd ef ") == "ABCDEF")
assert(Directory.normalizeCode("ABC0EF") == nil, "0 is not in the alphabet")
assert(Directory.normalizeCode("ABCDE") == nil)
assert(Directory.uptime(9660) == "02h 41m")

-- Remotes ---------------------------------------------------------------------------
local routes = Remote.Title
assert(routes.FolderName == "TitleRemotes")
for _, key in { "GetSettings", "SaveSettings", "CheckName", "ListServers", "JoinServer", "QuickJoin", "CreatePrivateServer", "JoinPrivateCode" } do
	local route = (routes :: any)[key]
	assert(route and route.name == key and route.className == "RemoteFunction", key)
end

print("title menus: ok")
