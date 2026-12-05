--!strict

local Combat = require("../Contracts/CombatTypes")
local Catalog = require("./MoveCatalogData")

local sandboxMoves: { Catalog.Move } = {}
for _, move in Catalog.Moves do
	if move.source == "Universal" or move.id == "HamonInterrupt" then table.insert(sandboxMoves, move) end
end

export type Move = Catalog.Move

export type Item = { id: Combat.BeltItemId, label: string, stock: number, healFraction: number? }

local items: { Item } = {
	{ id = "MineralWater", label = "Mineral Water", stock = 2, healFraction = 0.25 },
	{ id = "CapreseSalad", label = "Caprese Salad", stock = 1, healFraction = 0.35 },
	{ id = "MedKit", label = "Speedwagon Med-Kit", stock = 1, healFraction = 0.40 },
	{ id = "CoffeeGum", label = "Coffee Gum", stock = 1 },
	{ id = "UVFlash", label = "UV Flash Capsule", stock = 1 },
	{ id = "SmokePellet", label = "Smoke Pellet", stock = 1 },
	{ id = "PassioneEspresso", label = "Passione Espresso", stock = 1 },
	{ id = "SmellingSalts", label = "Smelling Salts", stock = 1 },
	{ id = "SpikedWhetstone", label = "Spiked Whetstone", stock = 1 },
}

return table.freeze({
	Moves = table.freeze(sandboxMoves),
	Items = items,
	Choices = table.freeze({ "Left", "Center", "Right" } :: { Combat.QteInput }),
})
