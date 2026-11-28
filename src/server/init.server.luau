--!strict
-- Server entry. Never edit it to add a service: drop a module in Services/ that returns
-- { Priority?, Init(deps)?, Start()? } and the Loader runs every Init by Priority, then every Start.
-- Services reach each other only through `deps`, never by requiring another service.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Loader"))

local services = Loader.collect(script:FindFirstChild("Services"), require, warn)
Loader.run(services, warn)
