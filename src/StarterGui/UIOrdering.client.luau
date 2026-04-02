local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

local Utils = require(ReplicatedStorage.Modules.Utils)

--ORDER GUI HERE INSTEAD OF USING "DisplayOrder" SINCE IT'S AUTOMATICALLY APPLIED HERE
StarterGui = script.Parent

local GUIs = {
	"TemporaryUI",
	"EmotePanel",
	"Time",
	"PlayerStats",
	"Effects",
	"RoundPlayerList",
	"CharacterGUI",
	"VideoPlayer",
	"PlayerList",
	"Menus",
	"SideBar",
	"KillerIntros",
	"MoneyXPRewards",
	"RewardNotifications",
	"AFKLabel",
}

local GuiOrderMap = {}
for index, name in GUIs do
	GuiOrderMap[name] = index
end

local function normalizeFullscreenOverlay(inst: Instance)
	if not (inst:IsA("Frame") or inst:IsA("ImageLabel")) then
		return
	end

	local size = inst.Size
	if size.X.Scale >= 0.98 and size.Y.Scale >= 0.98 then
		inst.AnchorPoint = Vector2.new(0.5, 0.5)
		inst.Position = UDim2.fromScale(0.5, 0.5)
		inst.Size = UDim2.fromScale(1, 1)
	end
end

local function applyGuiProperties(gui: ScreenGui)
	local order = GuiOrderMap[gui.Name]
	if order then
		gui.DisplayOrder = order
	end

	if gui.Name == "TemporaryUI" or gui.Name == "KillerIntros" then
		gui.IgnoreGuiInset = true
	end

	if gui.Name == "TemporaryUI" then
		for _, desc in gui:GetDescendants() do
			normalizeFullscreenOverlay(desc)
		end
		gui.DescendantAdded:Connect(function(desc)
			normalizeFullscreenOverlay(desc)
		end)
	end
end

for _, child in StarterGui:GetChildren() do
	if child:IsA("ScreenGui") then
		applyGuiProperties(child)
	end
end

StarterGui.ChildAdded:Connect(function(child)
	if child:IsA("ScreenGui") then
		applyGuiProperties(child)
	end
end)
