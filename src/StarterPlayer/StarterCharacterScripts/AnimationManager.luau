local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Utils = require(ReplicatedStorage.Modules.Utils)
local Janitor = require(ReplicatedStorage.Packages.Janitor)

local AnimationManager = {
	AnimationTracks = {},
	CurrentCoreAnimation = nil,
	Character = nil,
	Janitor = nil,
	AnimationTransitionTime = nil,
	Initted = false,

	InjuredThreshold = 0.8,
	BaseCoreAnimationIds = {},
	InjuredActive = false,
}

local DefaultAnimations: {[string]: string} = {
	Climb = "rbxassetid://180436334",
	Fall = "rbxassetid://180436148",
	Idle = "rbxassetid://180435571",
	Walk = "rbxassetid://180426354",
	Sit = "rbxassetid://178130996",
}

local SpectatorOnly = {
	"Fall",
	"Climb",
	"Sit",
}

local InjuredCoreAnimations = {
	Idle = "rbxassetid://125754451686404",
	Walk = "rbxassetid://91029783264547",
	Sprint = "rbxassetid://134201040899725",
}

local function GetHealthRatio(Character: Model, Humanoid: Humanoid): number
	local attrs = Character:FindFirstChild("PlayerAttributes")
	local hp = attrs and attrs:FindFirstChild("Health")
	local maxHp = attrs and attrs:FindFirstChild("MaxHealth")
	if hp and maxHp and maxHp:IsA("NumberValue") and hp:IsA("NumberValue") and maxHp.Value > 0 then
		return hp.Value / maxHp.Value
	end
	if Humanoid and Humanoid.MaxHealth > 0 then
		return Humanoid.Health / Humanoid.MaxHealth
	end
	return 1
end

function AnimationManager:_CaptureBaseCoreAnimations()
	for _, name in {"Idle", "Walk", "Sprint"} do
		if self.BaseCoreAnimationIds[name] then
			continue
		end
		local track = self.AnimationTracks[name]
		local id = track and track.Animation and track.Animation.AnimationId
		if id and #id > 0 then
			self.BaseCoreAnimationIds[name] = id
		end
	end
end

function AnimationManager:_SetInjuredState(enabled: boolean)
	if self.InjuredActive == enabled then
		return
	end
	self.InjuredActive = enabled

	self:_CaptureBaseCoreAnimations()

	local idleId = enabled and InjuredCoreAnimations.Idle or self.BaseCoreAnimationIds.Idle
	local walkId = enabled and InjuredCoreAnimations.Walk or self.BaseCoreAnimationIds.Walk
	local sprintId = enabled and InjuredCoreAnimations.Sprint or self.BaseCoreAnimationIds.Sprint

	if idleId and #idleId > 0 then
		self:LoadAnimation("Idle", idleId, false, Enum.AnimationPriority.Core)
	end
	if walkId and #walkId > 0 then
		self:LoadAnimation("Walk", walkId, false, Enum.AnimationPriority.Core)
	end

	if sprintId and #sprintId > 0 then
		self:LoadAnimation("Sprint", sprintId, false, Enum.AnimationPriority.Core)
	elseif not enabled and not self.BaseCoreAnimationIds.Sprint then
		self:RemoveAnimation("Sprint")
	end
end

function AnimationManager:Init()
	if self.Initted then
		return
	end
	self.Initted = true

	self.Character = self.Character or Players.LocalPlayer.Character
	local Humanoid = Utils.Instance.WaitForChildWhichIsA(self.Character, "Humanoid") :: Humanoid
	local HumanoidRootPart = Utils.Character.GetRootPart(self.Character)
	local Role = self.Character:FindFirstChild("Role")

	local Sprinting = self.Character.PlayerAttributes.Sprinting

	self.AnimationTransitionTime = Utils.Instance.FindFirstChild(self.Character, "PlayerAttributes.AnimationTransitionTime")

	for Name, ID in DefaultAnimations do
		if self.AnimationTracks[Name] then
			continue
		end

		if Role and Role.Value ~= "Spectator" and table.find(SpectatorOnly, Name) then
			continue
		end

		self:LoadAnimation(Name, ID, false, Enum.AnimationPriority.Core)
	end

	local Speed = 0
	local function onClimbing(speed: number)
		self:PlayAnimation("Climb")
		self:AdjustAnimationSpeed("Climb", speed / 11)
	end

	local function onFreeFalling(active: boolean)
		if active then
			self:PlayAnimation("Fall", self.AnimationTransitionTime.Value * 5)
		end
	end

	local function onRunning(speed: number?)
		Speed = (speed ~= nil and typeof(speed) == "number") and speed or Speed
		if Speed > 0.01 then
			self:PlayAnimation(if (self.AnimationTracks.Sprint and Sprinting.Value) then "Sprint" else "Walk")
		else
			self:PlayAnimation("Idle")
		end
	end

	local function onSeated(active: boolean)
		if active then
			self:PlayAnimation("Sit")
		end
	end

	local function updateInjuredState()
		if Role and Role.Value == "Killer" then
			self:_SetInjuredState(false)
			return
		end
		local low = GetHealthRatio(self.Character, Humanoid) <= self.InjuredThreshold
		self:_SetInjuredState(low)
		onRunning()
	end

	self.Janitor = Janitor.new()
	self.Janitor:LinkToInstance(self.Character)

	self.Janitor:Add(Humanoid.Climbing:Connect(onClimbing))
	self.Janitor:Add(Humanoid.FreeFalling:Connect(onFreeFalling))
	self.Janitor:Add(Humanoid.Running:Connect(onRunning))
	self.Janitor:Add(Humanoid.Seated:Connect(onSeated))
	self.Janitor:Add(Sprinting.Changed:Connect(onRunning))
	self.Janitor:Add(RunService.Heartbeat:Connect(updateInjuredState))

	self.Janitor:Add(RunService.PreAnimation:Connect(function()
		if (self.AnimationTracks.Walk and self.AnimationTracks.Walk.IsPlaying) or (self.AnimationTracks.Sprint and self.AnimationTracks.Sprint.IsPlaying) then
			local direction = HumanoidRootPart.CFrame:VectorToObjectSpace(HumanoidRootPart.AssemblyLinearVelocity)
			direction = Vector3.new(direction.X / math.max(Humanoid.WalkSpeed, 0.01), 0, direction.Z / math.max(Humanoid.WalkSpeed, 0.01))
			if direction.Z > 0.1 then
				self:AdjustAnimationSpeed("Walk", -(Humanoid.WalkSpeed / 16))
				self:AdjustAnimationSpeed("Sprint", -(Humanoid.WalkSpeed / 30))
			else
				self:AdjustAnimationSpeed("Walk", Humanoid.WalkSpeed / 16)
				self:AdjustAnimationSpeed("Sprint", Humanoid.WalkSpeed / 30)
			end
		end
	end))

	self:_CaptureBaseCoreAnimations()
	self:PlayAnimation("Idle")
end

function AnimationManager:LoadAnimation(Name: string, ID: string, YieldUntilLoad: boolean?, PriorityOverride: Enum.AnimationPriority?): AnimationTrack
	self:RemoveAnimation(Name)
	if not self.Initted then
		self:Init()
	end

	local AnimationTrack = Utils.Character.LoadAnimationFromID(self.Character, ID, YieldUntilLoad)
	if PriorityOverride then
		AnimationTrack.Priority = PriorityOverride
	end

	self.AnimationTracks[Name] = AnimationTrack
	return AnimationTrack
end

function AnimationManager:RemoveAnimation(Name: string)
	local AnimationTrack = self.AnimationTracks[Name]
	if AnimationTrack then
		AnimationTrack:Stop(0)
		AnimationTrack:Destroy()
	end
	self.AnimationTracks[Name] = nil
end

function AnimationManager:PlayAnimation(Name: string, fadeTime: number?)
	local AnimationTrack: AnimationTrack = self.AnimationTracks[Name]
	if not AnimationTrack or AnimationTrack.IsPlaying then
		return
	end

	if AnimationTrack.Priority == Enum.AnimationPriority.Core or DefaultAnimations[Name] or Name == "Sprint" then
		if self.CurrentCoreAnimation then
			self.CurrentCoreAnimation:Stop(fadeTime or self.AnimationTransitionTime.Value)
		end
		AnimationTrack:Play(fadeTime or self.AnimationTransitionTime.Value)
		self.CurrentCoreAnimation = AnimationTrack
		return
	end

	AnimationTrack:Play(fadeTime or self.AnimationTransitionTime.Value)
end

function AnimationManager:StopAnimation(Name: string, fadeTime: number?)
	local AnimationTrack: AnimationTrack = self.AnimationTracks[Name]
	if not AnimationTrack or not AnimationTrack.IsPlaying then
		return
	end

	if self.CurrentCoreAnimation == AnimationTrack then
		self.CurrentCoreAnimation = nil
	end

	AnimationTrack:Stop(fadeTime or self.AnimationTransitionTime.Value)
end

function AnimationManager:AdjustAnimationSpeed(Name: string, Speed: number)
	local AnimationTrack = self.AnimationTracks[Name]
	if not AnimationTrack then
		return
	end

	AnimationTrack:AdjustSpeed(Speed)
end

function AnimationManager:GetAnimationTrack(Name: string): AnimationTrack
	return self.AnimationTracks[Name]
end

return AnimationManager
