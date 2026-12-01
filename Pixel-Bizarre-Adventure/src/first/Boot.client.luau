--!strict
-- Runs first on join (ReplicatedFirst): swaps Roblox's loading screen for the
-- opening's black screen and spinning sun. See Opening.luau.

local ReplicatedFirst = game:GetService("ReplicatedFirst")

local Opening = require(script.Parent.Opening)

ReplicatedFirst:RemoveDefaultLoadingScreen()
Opening.start()
