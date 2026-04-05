local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local SoundService = game:GetService("SoundService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local CommonFunctions = RunService:IsServer() and require(ServerScriptService.System.CommonFunctions) or nil
local PlayerSpeedManager = RunService:IsServer() and require(game:GetService("ServerScriptService").Managers.PlayerManager.PlayerSpeedManager) or nil
local Character = require(ReplicatedStorage.Classes.Character)
local Ability = require(ReplicatedStorage.Classes.Ability)
local Types = require(ReplicatedStorage.Classes.Types)
local Utils = require(ReplicatedStorage.Modules.Utils)
local Sounds = require(ReplicatedStorage.Modules.Sounds)
local Network = require(ReplicatedStorage.Modules.Network)

local Info = TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local MasterSoundGroup = SoundService.SoundGroups.Master
local SoundFolder = SoundService.TempSounds

local function removeAnchor(self: Types.Ability, anchorId: string)
    local data = self.ActiveAnchorsById and self.ActiveAnchorsById[anchorId]
    if not data then
        return
    end

    self.ActiveAnchorsById[anchorId] = nil
    for i = #self.ActiveAnchorOrder, 1, -1 do
        if self.ActiveAnchorOrder[i] == anchorId then
            table.remove(self.ActiveAnchorOrder, i)
            break
        end
    end

    local anchorInst = data.Instance
    if anchorInst and anchorInst.Parent then
        anchorInst:Destroy()
    end

    if RunService:IsServer() then
        Network:FireClientConnection(self.Owner, "DataAnchorSync", "REMOTE_EVENT", self.Name, "Remove", nil, anchorId)
    end
end

local function spawnThrownAnchor(self: Types.Ability): Model?
    local char = self.OwnerProperties.Character
    local root = char and Utils.Character.GetRootPart(char)
    if not root then
        return nil
    end

    local startPos = root.Position + Vector3.new(0, 2.2, 0)
    local velocity = (root.CFrame.LookVector + Vector3.new(0, 0.35, 0)) * (self.ThrowForce or 120)
    local gravity = Vector3.new(0, -Workspace.Gravity, 0)
    local dt = 1 / 60
    local maxTravelTime = self.ThrowMaxTime or 1.4

    local projectile = Instance.new("Part")
    projectile.Name = "DataAnchorProjectile"
    projectile.Shape = Enum.PartType.Ball
    projectile.Size = Vector3.new(0.55, 0.55, 0.55)
    projectile.Material = Enum.Material.Neon
    projectile.Color = Color3.fromRGB(120, 210, 255)
    projectile.Anchored = true
    projectile.CanCollide = false
    projectile.CanTouch = false
    projectile.CanQuery = false
    projectile.CFrame = CFrame.new(startPos)
    projectile.Parent = Workspace:FindFirstChild("TempObjectFolders") or Workspace

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = {char, Workspace:FindFirstChild("TempObjectFolders")}

    local position = startPos
    local elapsed = 0
    local landedPosition = nil
    while elapsed < maxTravelTime do
        local nextPosition = position + velocity * dt + 0.5 * gravity * dt * dt
        local cast = Workspace:Raycast(position, nextPosition - position, rayParams)
        if cast then
            landedPosition = cast.Position
            break
        end
        elapsed += dt
        velocity += gravity * dt
        position = nextPosition
        projectile.Position = position
        task.wait(dt)
    end

    landedPosition = landedPosition or position
    projectile:Destroy()

    local anchor = self.CharModule.Config.TeleporterPrefab:Clone()
    anchor:PivotTo(CFrame.new(landedPosition))
    anchor.Parent = (Workspace:FindFirstChild("Map") and Workspace.Map:FindFirstChild("InGame")) or (Workspace:FindFirstChild("TempObjectFolders") or Workspace)

    local clickPart = Utils.Character.GetRootPart(anchor) or anchor.PrimaryPart
    if not clickPart then
        for _, child in anchor:GetDescendants() do
            if child:IsA("BasePart") then
                clickPart = child
                break
            end
        end
    end

    if clickPart then
        local clickDetector = Instance.new("ClickDetector")
        clickDetector.MaxActivationDistance = self.InteractRange or 220
        clickDetector.Parent = clickPart
        self:AddConnection(clickDetector.MouseClick:Connect(function(player: Player)
            if player ~= self.Owner then
                return
            end

            local anchorId = anchor:GetAttribute("DataAnchorId")
            if anchorId then
                dashToAnchor(self, anchorId)
            end
        end))
    end

    return anchor
end

local function dashToAnchor(self: Types.Ability, anchorId: string)
    if self.IsDashing then
        return
    end

    local data = self.ActiveAnchorsById[anchorId]
    if not data or not data.Instance or not data.Instance.Parent then
        removeAnchor(self, anchorId)
        return
    end

    local char = self.OwnerProperties.Character
    local humanoid = self.OwnerProperties.Humanoid
    local root = char and Utils.Character.GetRootPart(char)
    if not char or not humanoid or not root then
        return
    end

    local anchorPos = data.Instance:GetPivot().Position + Vector3.new(0, 1.5, 0)
    local distance = (anchorPos - root.Position).Magnitude
    local duration = math.clamp(distance / (self.GlideSpeed or 110), 0.2, 2.5)

    self.IsDashing = true
    pcall(function()
        char:SetAttribute("PreventSlash", true)
    end)
    pcall(function()
        PlayerSpeedManager.AddSpeedFactor(self.Owner, self.Name .. "_Dashing", 0)
    end)
    if self.GlideAnimation and #self.GlideAnimation > 0 then
        Network:FireClientConnection(self.Owner, "PlayDataAnchorGlide", "REMOTE_EVENT", self.Name, self.GlideAnimation)
    end

    local function cleanupDash()
        if root and root.Parent then
            root.Anchored = false
        end
        if char and char.Parent then
            pcall(function()
                char:SetAttribute("PreventSlash", false)
            end)
        end
        pcall(function()
            PlayerSpeedManager.RemoveSpeedFactor(self.Owner, self.Name .. "_Dashing")
        end)
        self.IsDashing = false
    end

    local ok, err = pcall(function()
        root.Anchored = true

        local start = root.Position
        local steps = math.max(8, math.floor(duration * 60))
        for i = 1, steps do
            if not char.Parent or not root.Parent then
                break
            end
            local alpha = i / steps
            -- ease-out quad
            alpha = 1 - (1 - alpha) * (1 - alpha)
            local pos = start:Lerp(anchorPos, alpha)
            local lookAt = anchorPos
            if (lookAt - pos).Magnitude < 0.01 then
                lookAt = pos + root.CFrame.LookVector
            end
            char:PivotTo(CFrame.lookAt(pos, lookAt))
            task.wait(1 / 60)
        end
    end)

    if not ok then
        warn("[DataAnchor] Dash failed:", err)
    end
    cleanupDash()
end

local function DataAnchorExtraInit(self: Types.Ability)
    self.ActiveAnchorsById = {}
    self.ActiveAnchorOrder = {}

    if RunService:IsServer() then
        self:AddConnection(Network:SetConnection("DataAnchorSelect", "REMOTE_EVENT", function(player: Player, abilityName: string, anchorId: string)
            if player ~= self.Owner or abilityName ~= self.Name or not anchorId then
                return
            end

            local data = self.ActiveAnchorsById[anchorId]
            local root = self.OwnerProperties and self.OwnerProperties.HRP
            if not data or not data.Instance or not data.Instance.Parent or not root then
                removeAnchor(self, anchorId)
                return
            end

            local distance = (data.Instance:GetPivot().Position - root.Position).Magnitude
            if distance > (self.InteractRange or 220) then
                return
            end

            dashToAnchor(self, anchorId)
        end))
    else
        self.AnchorButtons = {}
        local function clearButton(id: string)
            local ui = self.AnchorButtons[id]
            if ui then
                ui:Destroy()
            end
            self.AnchorButtons[id] = nil
        end

        self:AddConnection(Network:SetConnection("DataAnchorSync", "REMOTE_EVENT", function(abilityName: string, action: string, anchorInst: Instance?, anchorId: string?)
            if abilityName ~= self.Name or not anchorId then
                return
            end
            if action == "Remove" then
                clearButton(anchorId)
                return
            end

            if action ~= "Add" or not anchorInst or not anchorInst:IsA("Model") then
                return
            end

            clearButton(anchorId)

            local adornee = Utils.Character.GetRootPart(anchorInst) or anchorInst.PrimaryPart
            if not adornee then
                return
            end

            local billboard = Instance.new("BillboardGui")
            billboard.Name = "DataAnchorButton"
            billboard.Size = UDim2.fromOffset(72, 72)
            billboard.StudsOffset = Vector3.new(0, 3, 0)
            billboard.MaxDistance = self.InteractRange or 220
            billboard.AlwaysOnTop = true
            billboard.Active = true
            billboard.Adornee = adornee
            billboard.Parent = self.Owner:WaitForChild("PlayerGui")

            local button = Instance.new("ImageButton")
            button.Name = "AnchorSelect"
            button.Size = UDim2.fromScale(1, 1)
            button.BackgroundColor3 = Color3.fromRGB(16, 34, 42)
            button.BackgroundTransparency = 0.25
            button.Image = self.AnchorButtonImage or "rbxassetid://9759886280"
            button.ImageColor3 = Color3.fromRGB(180, 245, 255)
            button.Active = true
            button.Modal = true
            button.Selectable = true
            button.ZIndex = 10
            button.AutoButtonColor = true
            button.Parent = billboard

            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(1, 0)
            corner.Parent = button

            local stroke = Instance.new("UIStroke")
            stroke.Thickness = 2
            stroke.Color = Color3.fromRGB(158, 240, 255)
            stroke.Transparency = 0.2
            stroke.Parent = button

            local scale = Instance.new("UIScale")
            scale.Scale = 1
            scale.Parent = button

            local function setHoverState(hovered: boolean)
                TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    Scale = hovered and 1.08 or 1
                }):Play()
                TweenService:Create(button, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    BackgroundTransparency = hovered and 0.1 or 0.25,
                    ImageColor3 = hovered and Color3.fromRGB(220, 255, 255) or Color3.fromRGB(180, 245, 255)
                }):Play()
            end

            local function setPressedState(pressed: boolean)
                TweenService:Create(scale, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    Scale = pressed and 0.92 or 1.08
                }):Play()
                TweenService:Create(stroke, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    Thickness = pressed and 3.5 or 2,
                    Transparency = pressed and 0 or 0.2
                }):Play()
            end

            local function activateAnchor()
                setPressedState(true)
                Sounds.PlaySound("rbxassetid://112754501285226", {
                    SoundGroup = SoundService.SoundGroups.Master.UI,
                    Volume = 0.45,
                })
                local slashInput = self.Owner and self.Owner:FindFirstChild("PlayerScripts")
                    and self.Owner.PlayerScripts:FindFirstChild("InputManager")
                    and self.Owner.PlayerScripts.InputManager:FindFirstChild("InputActions")
                    and self.Owner.PlayerScripts.InputManager.InputActions:FindFirstChild("Default")
                    and self.Owner.PlayerScripts.InputManager.InputActions.Default:FindFirstChild("Slash")
                if slashInput then
                    slashInput.Enabled = false
                    task.delay(0.2, function()
                        if slashInput and slashInput.Parent then
                            slashInput.Enabled = true
                        end
                    end)
                end
                Network:FireServerConnection("DataAnchorSelect", "REMOTE_EVENT", self.Name, anchorId)
                task.delay(0.1, function()
                    if button.Parent then
                        setPressedState(false)
                        setHoverState(false)
                    end
                end)
            end

            button.MouseEnter:Connect(function()
                setHoverState(true)
            end)
            button.MouseLeave:Connect(function()
                setHoverState(false)
            end)
            button.InputBegan:Connect(function(input: InputObject)
                if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                    setPressedState(true)
                end
            end)
            button.InputEnded:Connect(function(input: InputObject)
                if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                    setPressedState(false)
                end
            end)
            button.MouseButton1Click:Connect(activateAnchor)
            button.MouseButton1Down:Connect(function()
                setPressedState(true)
            end)
            button.MouseButton1Up:Connect(function()
                setPressedState(false)
            end)
            button.Activated:Connect(activateAnchor)

            self.AnchorButtons[anchorId] = billboard
        end))

        self:AddConnection(Network:SetConnection("PlayDataAnchorGlide", "REMOTE_EVENT", function(abilityName: string, animationId: string)
            if abilityName ~= self.Name then
                return
            end
            if animationId and #animationId > 0 then
                pcall(function()
                    self:ReloadAnimation(animationId)
                end)
            end
            pcall(function()
                self:PlayUseAnimation()
            end)
        end))
    end
end

local function DataAnchorBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        self:AddConnection(task.defer(function()
            local anchor = spawnThrownAnchor(self)
            if not anchor then
                return
            end

            local anchorId = HttpService:GenerateGUID(false)
            anchor:SetAttribute("DataAnchorOwnerUserId", self.Owner.UserId)
            anchor:SetAttribute("DataAnchorId", anchorId)

            self.ActiveAnchorsById[anchorId] = {
                Instance = anchor,
                CreatedAt = time(),
            }
            table.insert(self.ActiveAnchorOrder, anchorId)

            Sounds.PlaySound(self.PlaceSound, {
                Position = anchor:GetPivot().Position,
                RollOffMaxDistance = 35,
                RollOffMinDistance = 12,
                Name = self.Name,
                SoundGroup = SoundService.SoundGroups.Master.SFX,
            })

            while #self.ActiveAnchorOrder > (self.MaxAnchors or 3) do
                removeAnchor(self, self.ActiveAnchorOrder[1])
            end

            Network:FireClientConnection(self.Owner, "DataAnchorSync", "REMOTE_EVENT", self.Name, "Add", anchor, anchorId)

            self:AddConnection(task.delay(self.AnchorLifetime or 90, function()
                removeAnchor(self, anchorId)
            end))
        end))
        return
    else
        self:PlayUseAnimation()
    end
end

local function DataAnchorOnRemove(self: Types.Ability)
    if RunService:IsServer() then
        if self.ActiveAnchorOrder then
            for i = #self.ActiveAnchorOrder, 1, -1 do
                removeAnchor(self, self.ActiveAnchorOrder[i])
            end
        end
    else
        if self.AnchorButtons then
            for _, ui in self.AnchorButtons do
                if ui and ui.Parent then
                    ui:Destroy()
                end
            end
            self.AnchorButtons = {}
        end
    end
end

local function CallbackPingBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        PlayerSpeedManager.AddSpeedFactor(self.Owner, self.Name, 0.18)
        self.OwnerProperties.Character:SetAttribute("PreventSlash", true)

        self:AddConnection(task.delay(self.Duration, function()
            PlayerSpeedManager.RemoveSpeedFactor(self.Owner, self.Name)
            self.OwnerProperties.Character:SetAttribute("PreventSlash", false)
        end))

        return
    end
    task.defer(function()
        local Sound = Instance.new("Sound")
        Sound.Name = self.Name
        Sound.SoundId = self.UseSound
    
        --muffling all audio except for the callback ping sound
        local Equalizer = Instance.new("EqualizerSoundEffect")
        Equalizer.LowGain = -10
        Equalizer.MidGain = 15
        Equalizer.HighGain = 80
        Equalizer.Parent = Sound
    
        Sound.Parent = SoundFolder
    
        Sound:Play()
        Debris:AddItem(Sound, Sound.TimeLength + 1)
    end)

    self.OwnerProperties.FOVManager:AddFOVFactor(self.Name, 0.6)

    task.defer(function()
        local Equalizer = Instance.new("EqualizerSoundEffect")
        Equalizer.LowGain = 0
        Equalizer.HighGain = 0
        Equalizer.MidGain = 0
        Equalizer.Parent = MasterSoundGroup
        TweenService:Create(Equalizer, Info, {LowGain = 10, MidGain = -15, HighGain = -80}):Play()

        self:AddConnection(task.delay(self.Duration, function()
            TweenService:Create(Equalizer, Info, {LowGain = 0, MidGain = 0, HighGain = 0}):Play()
        
            self:AddConnection(task.delay(1, function()
                Equalizer:Destroy()
            end))
        end))
    end)

    self:AddConnection(task.delay(self.Duration, function()
        self.OwnerProperties.FOVManager:RemoveFOVFactor(self.Name)
    end))

    --shows all players' aura
    for _, plr: Model in Utils.Character.GetCharactersWithRoles(false).Survivor or {} do
        Utils.Player.RevealPlayerAura(plr, self.Duration)
    end
end

function OverchargeBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        CommonFunctions.ApplyEffect({
            TargetHumanoid = self.OwnerProperties.Character:FindFirstChildWhichIsA("Humanoid"),
            EffectSettings = {
                Name = "Speed", 
                Level = self.SpeedLevel, 
                Duration = self.SpeedDuration
            }
        })

        self:AddConnection(task.delay(self.SpeedDuration, function()
            CommonFunctions.ApplyEffect({
                TargetHumanoid = self.OwnerProperties.Character:FindFirstChildWhichIsA("Humanoid"),
                EffectSettings = {
                    Name = "Slowness", 
                    Level = self.SlownessLevel, 
                    Duration = self.SlownessDuration
                }
            })
        end))
    
        return
    end
end

--Character Definition
local NullexVoyd: Types.Killer = Character.CreateKiller({
    Config = {
        Name = "Nullex Voyd",
        Quote = "Order was the first lie.",
        Render = "rbxassetid://139883756028491",
        Price = 1308,
        LastManStandingTheme = "",
        AnimationIDs = {
            PreviewAnimation = "rbxassetid://134720403770206",
            Stunned = "rbxassetid://138587386974000",
            StunnedLoop = "rbxassetid://123914948530679",
            StunnedEnd = "rbxassetid://81558308003102",
            Execution = {
                Default = {
                    Killer = "rbxassetid://96859413146028",
                    Survivor = "rbxassetid://109425185737344",
                },
            },
        },

        Origin = {
            TooltipText = "Originates from Project Terminus!",
            Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
        },

        TeleporterPrefab = script.NullexTeleporter,
    },
    
    GameplayConfig = {
        Abilities = {

            --Slash
            Slash = require(ReplicatedStorage.Classes.Ability.Slash).New({
                Duration = 0.35
            }),

            DataAnchor = Ability.New({
                Name = "Data Anchor",

                Cooldown = 4.5,

                InputName = "FirstAbility",

                PlayUseAnimationOnUse = true,
                UseAnimation = "rbxassetid://108923367941063",
                GlideAnimation = "rbxassetid://108923367941063",
                AnchorButtonImage = "rbxassetid://9759886280",
                PlaceSound = "rbxassetid://5556648575",
                ThrowForce = 125,
                ThrowMaxTime = 1.4,
                InteractRange = 220,
                GlideSpeed = 110,
                MaxAnchors = 3,
                AnchorLifetime = 90,

                ExtraInit = DataAnchorExtraInit,
                OnRemove = DataAnchorOnRemove,

                Behaviour = DataAnchorBehaviour,
            }),

            CallbackPing = Ability.New({
                Name = "Callback Ping",
                Duration = 3,
                InputName = "ThirdAbility",
                Cooldown = 32.5,
                UseSound = "rbxassetid://72568635961241",
                UseAnimation = "rbxassetid://77907788220023",
                Behaviour = CallbackPingBehaviour,
            }),

            Overcharge = Ability.New({
                Name = "Overcharge",
                Cooldown = 45,
                InputName = "FourthAbility",
                SpeedDuration = 3.2,
                SpeedLevel = 3,
                SlownessDuration = 1.5,
                SlownessLevel = 3,
                Duration = 4.7,
                DisableSlashOnPerform = false,
                Behaviour = OverchargeBehaviour,
            }),
        },
    },
})

local NullexVoydNameLabel = "<font color=\"rgb(180, 180, 180)\">"..NullexVoyd.Config.Name.."</font>"
NullexVoyd.Config.Description = {
    {
        Type = "Separator",
        Text = "GENERAL INFO",
    },
    {
        Type = "Header",
        Text = NullexVoyd.Config.Name:upper(),
    },
    {
        Type = "Quote",
        Text = "\""..NullexVoyd.Config.Quote.."\"",
    },
    {
        Type = "Text",
        Text = "Once a law enforcement automaton built to enforce order, now a void-born executioner of silence. "..
            NullexVoydNameLabel.." hunts those who trespass forbidden truths, warping space to pursue them through shadows. "..
            "With a surge of corrupted energy, he blinks across distance, accelerates beyond human reach, and rends with anomalous force. "..
            "None can hide — his gaze pierces walls, his touch unravels existence itself.",
    },
    {
        Type = "Header",
        Text = "STATS",
    },
    {
        Type = "Text",
        Text = {
            "Difficulty: ★★★☆☆",
            -- "Difficulty: 6 7",
            "Health: "..tostring(NullexVoyd.GameplayConfig.Health),
            "Base Speed: "..tostring(NullexVoyd.GameplayConfig.BaseSpeed),
            "Sprint Speed: "..tostring(math.round(NullexVoyd.GameplayConfig.BaseSpeed * NullexVoyd.GameplayConfig.SprintSpeedMultiplier * 10) / 10),
            "Max Stamina: "..tostring(NullexVoyd.GameplayConfig.StaminaProperties.MaxStamina),
            "Stamina Loss per second: "..tostring(NullexVoyd.GameplayConfig.StaminaProperties.StaminaDrain),
            "Stamina Gain per second: "..tostring(NullexVoyd.GameplayConfig.StaminaProperties.StaminaGain),
        },
    },
    {
        Type = "Separator",
        Text = "ABILITIES",
    },
    {
        Type = "Header",
        Text = NullexVoyd.GameplayConfig.Abilities.Slash.Name:upper(),
    },
    {
        Type = "Text",
        Text = NullexVoydNameLabel.." performs a basic slash, dealing "..tostring(NullexVoyd.GameplayConfig.Abilities.Slash.Damage).." damage.",
        Image = "rbxassetid://9759886280",
    },
    {
        Type = "Header",
        Text = NullexVoyd.GameplayConfig.Abilities.CallbackPing.Name:upper(),
    },
    {
        Type = "Text",
        Text = NullexVoydNameLabel.." slows down for "..tostring(NullexVoyd.GameplayConfig.Abilities.CallbackPing.Duration).." seconds, revealing to him the aura of every single visible & alive survivor in the match that doesn't have <b>Undetectable</b>.",
    },
    {
        Type = "Header",
        Text = NullexVoyd.GameplayConfig.Abilities.DataAnchor.Name:upper(),
    },
    {
        Type = "Text",
        Text = {
            NullexVoydNameLabel.." places a device on the floor, visible to everyone clearly but undestructible.",
            "If this ability is used a second time, "..NullexVoydNameLabel.." will be teleported to this device instantly, destroying it in the process.",
        },
    },
    {
        Type = "Header",
        Text = NullexVoyd.GameplayConfig.Abilities.Overcharge.Name:upper(),
    },
    {
        Type = "Text",
        Text = NullexVoydNameLabel.." overloads his systems with electricity, giving him <b>Speed "..Utils.Math.IntToRoman(NullexVoyd.GameplayConfig.Abilities.Overcharge.SpeedLevel).."</b> for "..tostring(NullexVoyd.GameplayConfig.Abilities.Overcharge.SpeedDuration).." seconds. "..
        "When the effect wears off, his systems will exhaust briefly, inflicting him with <b>Slowness "..Utils.Math.IntToRoman(NullexVoyd.GameplayConfig.Abilities.Overcharge.SlownessLevel).."</b> for "..tostring(NullexVoyd.GameplayConfig.Abilities.Overcharge.SlownessDuration).." seconds.",
    },
}

return NullexVoyd
