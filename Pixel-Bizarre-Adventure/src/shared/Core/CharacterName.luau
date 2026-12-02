--!strict
-- The rules for a typed first name, shared by the Creator and the server.
--
-- Letters, single spaces, periods, apostrophes and hyphens ("John D. Gold",
-- "J.J.", "Mary-Ann"). Spaces at either end are trimmed and runs of spaces
-- become one. The server also runs the result through Roblox's text filter.

local CharacterName = {}

CharacterName.MAX = 16

-- Returns the clean name, or nil and the reason it can't be used.
function CharacterName.clean(raw: string): (string?, string?)
	local name = string.gsub(string.gsub(raw, "^%s+", ""), "%s+$", "")
	name = string.gsub(name, "%s+", " ")
	if name == "" then
		return nil, "Enter a name."
	end
	if #name > CharacterName.MAX then
		return nil, `Names are up to {CharacterName.MAX} characters.`
	end
	if string.find(name, "[^%a %.'%-]") then
		return nil, "Letters, spaces and . ' - only."
	end
	if not string.find(name, "^%a") then
		return nil, "Start the name with a letter."
	end
	if string.find(name, "[%.'%-][%.'%-]") then
		return nil, "No two marks in a row."
	end
	return name, nil
end

return table.freeze(CharacterName)
