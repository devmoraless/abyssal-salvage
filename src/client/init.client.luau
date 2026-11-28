--!strict
-- Client entry. Never edit it to add a controller: drop a module in Controllers/ that returns
-- { Priority?, Init(deps)?, Start()? }. UIController (the screen router) is loaded as one of them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Loader"))

local controllers = Loader.collect(script:FindFirstChild("Controllers"), require, warn)
controllers.UIController = require(script:WaitForChild("UIController"))
Loader.run(controllers, warn)
