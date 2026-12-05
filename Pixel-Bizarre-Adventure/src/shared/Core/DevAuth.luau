--!strict
-- Allowlist for live-server developer QA panels (Bryce & Complex/Rike).
-- Studio Play always has access; live servers check this UserId allowlist.

local DevAuth = {}

local ALLOWED: { [number]: boolean } = table.freeze({
	[140138148] = true, -- Bryce
	[134390604] = true, -- Complex / Rike
})

function DevAuth.isAllowed(userId: number, isStudio: boolean): boolean
	return isStudio or ALLOWED[userId] == true
end

return table.freeze(DevAuth)
