--!strict
-- Server Select rules, free of Roblox services so they can be tested.
--
-- Each live public server writes a heartbeat record (see the server's
-- TitleService). These helpers name servers, order the list for one player,
-- choose a Quick Join target and make and read private server codes.

local Title = require("../Contracts/TitleTypes")

export type Record = {
	jobId: string,
	players: number,
	maxPlayers: number,
	startedAt: number,
	userIds: { number },
	displayNames: { string },
}

local ServerDirectory = {}

-- Seconds between heartbeats, and how long a record lives without one.
ServerDirectory.HEARTBEAT_SECONDS = 15
ServerDirectory.RECORD_SECONDS = 45

ServerDirectory.LOCATIONS = table.freeze({
	"CAIRO HUB",
	"MORIOH TOWN",
	"NAPLES DOCKS",
	"WINDKNIGHT",
	"ROME COLOSSEUM",
	"DIO'S MANSION",
	"HONG KONG",
	"SINGAPORE PORT",
	"AIR SUPPLENA",
	"GREEN DOLPHIN",
	"SAN DIEGO",
	"KAMEYU STREET",
})

-- Letters and digits that can't be mistaken for each other (no 0/O, 1/I/L).
ServerDirectory.CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
ServerDirectory.CODE_LENGTH = 6

local function hash(text: string): number
	local h = 5381
	for i = 1, #text do
		h = (h * 33 + string.byte(text, i)) % 2147483647
	end
	return h
end

-- A stable, readable name such as "CAIRO HUB #04" for a server's JobId.
function ServerDirectory.nameFor(jobId: string): string
	local h = hash(jobId)
	local location = ServerDirectory.LOCATIONS[h % #ServerDirectory.LOCATIONS + 1]
	local number = (h // #ServerDirectory.LOCATIONS) % 99 + 1
	return string.format("%s #%02d", location, number)
end

-- The list one player sees: friends' servers pinned first, then fuller
-- servers before emptier ones, and full servers last.
function ServerDirectory.entries(records: { Record }, friendIds: { [number]: boolean }, currentJobId: string): { Title.ServerEntry }
	local list: { Title.ServerEntry } = {}
	for _, record in records do
		local friends = {}
		for i, userId in record.userIds do
			if friendIds[userId] then
				table.insert(friends, record.displayNames[i] or tostring(userId))
			end
		end
		table.insert(list, {
			jobId = record.jobId,
			name = ServerDirectory.nameFor(record.jobId),
			players = record.players,
			maxPlayers = record.maxPlayers,
			startedAt = record.startedAt,
			friends = friends,
			isCurrent = record.jobId == currentJobId,
		})
	end
	table.sort(list, function(a: Title.ServerEntry, b: Title.ServerEntry): boolean
		local aFriends, bFriends = #a.friends > 0, #b.friends > 0
		if aFriends ~= bFriends then
			return aFriends
		end
		local aFull, bFull = a.players >= a.maxPlayers, b.players >= b.maxPlayers
		if aFull ~= bFull then
			return bFull
		end
		if a.players ~= b.players then
			return a.players > b.players
		end
		return a.name < b.name
	end)
	return list
end

-- Quick Join: the first server in list order that isn't the current one and
-- has room. Nil when there is nowhere else to go.
function ServerDirectory.quickJoin(entries: { Title.ServerEntry }): Title.ServerEntry?
	for _, entry in entries do
		if not entry.isCurrent and entry.players < entry.maxPlayers then
			return entry
		end
	end
	return nil
end

-- A new private server code. `random(n)` returns an integer in 1..n.
function ServerDirectory.makeCode(random: (n: number) -> number): string
	local alphabet = ServerDirectory.CODE_ALPHABET
	local parts = table.create(ServerDirectory.CODE_LENGTH)
	for i = 1, ServerDirectory.CODE_LENGTH do
		local at = random(#alphabet)
		parts[i] = string.sub(alphabet, at, at)
	end
	return table.concat(parts)
end

-- A typed code in canonical form, or nil when it can't be a code. Case,
-- spaces and dashes are ignored.
function ServerDirectory.normalizeCode(raw: string): string?
	local code = string.upper((string.gsub(raw, "[%s%-]", "")))
	if #code ~= ServerDirectory.CODE_LENGTH then
		return nil
	end
	for i = 1, #code do
		if not string.find(ServerDirectory.CODE_ALPHABET, string.sub(code, i, i), 1, true) then
			return nil
		end
	end
	return code
end

-- "02h 41m" for a server that has been up `seconds`.
function ServerDirectory.uptime(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	return string.format("%02dh %02dm", total // 3600, (total % 3600) // 60)
end

return table.freeze(ServerDirectory)
