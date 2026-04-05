local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Network = require(ReplicatedStorage.Modules.Network)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local existing = playerGui:FindFirstChild("MobileSprintGui")
if existing then
	existing:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "MobileSprintGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = playerGui

local button = Instance.new("TextButton")
button.Name = "SprintButton"
button.AnchorPoint = Vector2.new(1, 1)
button.Position = UDim2.fromScale(0.95, 0.85)
button.Size = UDim2.fromOffset(110, 110)
button.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
button.BackgroundTransparency = 0.2
button.TextColor3 = Color3.fromRGB(255, 255, 255)
button.TextScaled = true
button.Text = "SPRINT"
button.AutoButtonColor = true
button.Visible = UserInputService.TouchEnabled
button.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = button

local stroke = Instance.new("UIStroke")
stroke.Thickness = 2
stroke.Color = Color3.fromRGB(255, 255, 255)
stroke.Transparency = 0.35
stroke.Parent = button

local holdingSprint = false
local lastResend = 0

local function sendSprintState(pressed: boolean, force: boolean?)
	if not force and holdingSprint == pressed then
		return
	end
	holdingSprint = pressed
	Network:FireServerConnection("ChangeSprintState", "REMOTE_EVENT", pressed)
	button.BackgroundTransparency = pressed and 0.05 or 0.2
end

button.MouseButton1Down:Connect(function()
	sendSprintState(true, true)
end)

button.MouseButton1Up:Connect(function()
	sendSprintState(false, true)
end)

button.Activated:Connect(function()
	-- Fallback for touch paths that only fire Activated.
	sendSprintState(true, true)
	task.delay(0.1, function()
		sendSprintState(false, true)
	end)
end)

local function onCharacterRemoving()
	sendSprintState(false, true)
end
player.CharacterRemoving:Connect(onCharacterRemoving)
script.Destroying:Connect(onCharacterRemoving)

RunService.Heartbeat:Connect(function()
	if not holdingSprint then
		return
	end
	local now = time()
	if now - lastResend >= 0.2 then
		lastResend = now
		Network:FireServerConnection("ChangeSprintState", "REMOTE_EVENT", true)
	end
end)
