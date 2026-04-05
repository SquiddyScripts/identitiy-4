local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Character = require(ReplicatedStorage.Classes.Character)
local Ability = require(ReplicatedStorage.Classes.Ability)
local Hitbox = require(ReplicatedStorage.Classes.Hitbox)
local Types = require(ReplicatedStorage.Classes.Types)
local Utils = require(ReplicatedStorage.Modules.Utils)
local Sounds = require(ReplicatedStorage.Modules.Sounds)
local Network = require(ReplicatedStorage.Modules.Network)
local CommonFunctions = RunService:IsServer() and require(game:GetService("ServerScriptService").System.CommonFunctions) or nil
local PlayerSpeedManager = RunService:IsServer() and require(game:GetService("ServerScriptService").Managers.PlayerManager.PlayerSpeedManager) or nil

local function playJusticeStunAnimations(targetHumanoid: Humanoid, stunDuration: number)
    if not RunService:IsServer() then
        return
    end
    if not targetHumanoid or not targetHumanoid.Parent then
        return
    end

    local targetCharacter = targetHumanoid.Parent
    local roleValue = targetCharacter:FindFirstChild("Role")
    local role = roleValue and roleValue:IsA("StringValue") and roleValue.Value or nil
    local charName = targetCharacter:GetAttribute("CharacterName")
    if not role or not charName then
        return
    end

    local charModuleScript = Utils.Instance.GetCharacterModule(role, charName, targetCharacter:GetAttribute("CharacterSkinName"))
    if not charModuleScript then
        return
    end

    local charModule = require(charModuleScript)
    local animIds = charModule and charModule.Config and charModule.Config.AnimationIDs
    local stunnedId = animIds and animIds.Stunned
    if not stunnedId or #stunnedId <= 0 then
        return
    end

    stunDuration = tonumber(stunDuration) or 4
    if stunDuration <= 0 then
        return
    end

    local stunnedTrack = Utils.Character.LoadAnimationFromID(targetCharacter, stunnedId)
    if not stunnedTrack then
        return
    end

    local stunnedLoopTrack = animIds.StunnedLoop and #animIds.StunnedLoop > 0 and Utils.Character.LoadAnimationFromID(targetCharacter, animIds.StunnedLoop) or nil
    local stunnedEndTrack = animIds.StunnedEnd and #animIds.StunnedEnd > 0 and Utils.Character.LoadAnimationFromID(targetCharacter, animIds.StunnedEnd) or nil

    stunnedTrack.Priority = Enum.AnimationPriority.Action
    stunnedTrack:Play(0.1)

    local initialDuration = math.min(stunDuration, math.max(stunnedTrack.Length, 0.35))
    local remainingAfterInitial = math.max(0, stunDuration - initialDuration)
    local endLength = stunnedEndTrack and math.max(stunnedEndTrack.Length, 0.2) or 0

    if stunnedLoopTrack and remainingAfterInitial > 0 then
        task.delay(initialDuration, function()
            if not targetHumanoid.Parent then
                return
            end
            stunnedLoopTrack.Priority = Enum.AnimationPriority.Action
            stunnedLoopTrack.Looped = true
            stunnedLoopTrack:Play(0.1)
        end)
    end

    if stunnedEndTrack and endLength > 0 and remainingAfterInitial > endLength + 0.05 then
        task.delay(stunDuration - endLength, function()
            if not targetHumanoid.Parent then
                return
            end
            if stunnedLoopTrack and stunnedLoopTrack.IsPlaying then
                stunnedLoopTrack:Stop(0.08)
            end
            stunnedEndTrack.Priority = Enum.AnimationPriority.Action
            stunnedEndTrack:Play(0.08)
        end)
    else
        task.delay(stunDuration, function()
            if stunnedLoopTrack and stunnedLoopTrack.IsPlaying then
                stunnedLoopTrack:Stop(0.08)
            end
        end)
    end
end

local function findJusticeAbilities(ownerCharacter: Model?, charModule: Types.Survivor): {Types.Ability}
    local found = {}
    local seen = {}

    local function push(candidate)
        if typeof(candidate) == "table" and candidate.Name == "Justice" and not seen[candidate] then
            seen[candidate] = true
            table.insert(found, candidate)
        end
    end

    local abilities = charModule and charModule.GameplayConfig and charModule.GameplayConfig.Abilities
    if abilities then
        push(abilities.Justice)
        for key, ability in pairs(abilities) do
            push(ability)
            if key == "Justice" then
                push(ability)
            end
        end
    end

    if ownerCharacter and ownerCharacter:FindFirstChild("PlayerAbilities") then
        local characterAbilitiesModule = ownerCharacter.PlayerAbilities:FindFirstChild("CharacterAbilities")
        if characterAbilitiesModule then
            local ok, characterAbilities = pcall(require, characterAbilitiesModule)
            if ok and characterAbilities and characterAbilities.Abilities then
                for key, ability in pairs(characterAbilities.Abilities) do
                    push(ability)
                    push(key)
                end
            end
        end
    end

    return found
end

local function grantJusticeCharge(owner: Player?, ownerCharacter: Model?, charModule: Types.Survivor)
    local justiceAbilities = findJusticeAbilities(ownerCharacter, charModule)
    for _, justiceAbility in justiceAbilities do
        local changed = pcall(function()
            justiceAbility:ChangeAbilityCharges("Set", 1)
        end)

        if not changed then
            justiceAbility.UsesLeft = 1
            if justiceAbility.Signals and justiceAbility.Signals.ChargesChanged then
                justiceAbility.Signals.ChargesChanged:Fire(1)
            end
        end

        justiceAbility.CooldownPending = false
        justiceAbility.CooldownTimer = 0
        justiceAbility.OnCooldown = false
        if owner then
            Network:FireClientConnection(owner, "ChangeAbilityCharges", "REMOTE_EVENT", justiceAbility.Name, "Set", 1)
        end
    end
end

local function BlindsideBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        local AnimatedGrenade = self.OwnerProperties.Character:FindFirstChild("Grenade")
        AnimatedGrenade.Transparency = 0

        self:AddConnection(task.delay(self.ThrowDelay, function()
            local FunctionalGrenade = AnimatedGrenade:Clone()
            local Joint = FunctionalGrenade:FindFirstChildWhichIsA("JointInstance")
            if Joint then
                Joint:Destroy()
            end
            FunctionalGrenade.Name = "ActiveFlashGrenade"
            FunctionalGrenade.CanCollide = true
            FunctionalGrenade.CollisionGroup = "Items"
            FunctionalGrenade.AssemblyLinearVelocity = (self.OwnerProperties.Character.HumanoidRootPart.CFrame.LookVector + Vector3.new(0, 0.5, 0)) * self.ThrowForce
            FunctionalGrenade.Parent = workspace:FindFirstChild("Map") and workspace.Map.InGame or workspace.TempObjectFolders

            AnimatedGrenade.Transparency = 1
        
            self:AddConnection(task.delay(self.TriggerDelay, function()
                task.spawn(function()
                    Hitbox.New(self.Owner, {
                        CFrame = CFrame.new(FunctionalGrenade.Position),
                        Size = Vector3.new(35, 35, 35),
                        Damage = 0,
                        Time = 1/40 * 3,
                        Shape = Enum.PartType.Ball,
                        EffectsToApply = {
                            {
                                Name = "Blindness",
                                Duration = 4,
                                Level = 1,
                            },
                        },
                        Connections = {
                            PostHit = function(Config: Types.HitboxSettings, Hum: Humanoid)
                                CommonFunctions.GrantRewardToPlayer(self.Owner, {Money = 10, EXP = 20, Reason = "blinding the killer with Blindside"})
                            end,
                        }
                    })
                end)
            
                local Light = FunctionalGrenade:FindFirstChildWhichIsA("PointLight")
                Light.Enabled = true
                TweenService:Create(Light, TweenInfo.new(0.1), {Brightness = 0}):Play()
            
                FunctionalGrenade:FindFirstChildWhichIsA("ParticleEmitter"):Emit(80)
            
                self:AddConnection(task.delay(0.1, function()
                    FunctionalGrenade.Transparency = 1
                    Light.Enabled = false
                
                    Debris:AddItem(FunctionalGrenade, 8)
                end))
            end))
        end))

        return
    end

    local char = self.OwnerProperties and self.OwnerProperties.Character
    local root = char and Utils.Character.GetRootPart(char)
    if not root then
        return
    end

    local gravity = Workspace.Gravity
    local throwForce = self.ThrowForce or 60

    local markerPart = Instance.new("Part")
    markerPart.Name = "BlindsideLandingPreview"
    markerPart.Anchored = true
    markerPart.CanCollide = false
    markerPart.CanQuery = false
    markerPart.CanTouch = false
    markerPart.Transparency = 0.2
    markerPart.Material = Enum.Material.Neon
    markerPart.Color = Color3.fromRGB(80, 255, 170)
    markerPart.Size = Vector3.new(1.6, 0.12, 1.6)
    markerPart.Shape = Enum.PartType.Cylinder
    markerPart.CFrame = CFrame.new(root.Position + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
    markerPart.Parent = Workspace:FindFirstChild("TempObjectFolders") or Workspace
    self:AddConnection(markerPart.Destroying:Connect(function() end))

    local arcDots = {}
    for i = 1, 10 do
        local dot = Instance.new("Part")
        dot.Name = "BlindsideArcDot"
        dot.Anchored = true
        dot.CanCollide = false
        dot.CanQuery = false
        dot.CanTouch = false
        dot.Shape = Enum.PartType.Ball
        dot.Material = Enum.Material.Neon
        dot.Color = Color3.fromRGB(120, 220, 255)
        dot.Transparency = 0.35 + (i / 20)
        dot.Size = Vector3.new(0.22, 0.22, 0.22)
        dot.Parent = markerPart.Parent
        arcDots[i] = dot
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {char}

    local function getPosAtTime(startPos: Vector3, initialVelocity: Vector3, t: number): Vector3
        return startPos + initialVelocity * t + 0.5 * Vector3.new(0, -gravity, 0) * t * t
    end

    local function updatePreview()
        if not markerPart.Parent then
            return
        end

        local liveRoot = char and Utils.Character.GetRootPart(char)
        if not liveRoot then
            return
        end

        local startPos = liveRoot.Position + Vector3.new(0, 1.5, 0)
        local initialVelocity = (liveRoot.CFrame.LookVector + Vector3.new(0, 0.5, 0)) * throwForce

        local hitPos = nil
        local last = startPos
        for i = 1, #arcDots do
            local t = (i / #arcDots) * math.max(self.ThrowDelay or 1, 0.2) * 1.4
            local current = getPosAtTime(startPos, initialVelocity, t)
            local ray = Workspace:Raycast(last, current - last, params)
            if ray then
                hitPos = ray.Position
                current = ray.Position
            end
            arcDots[i].Position = current
            last = current
            if hitPos then
                for j = i + 1, #arcDots do
                    arcDots[j].Position = current
                end
                break
            end
        end

        local target = hitPos or arcDots[#arcDots].Position
        markerPart.CFrame = CFrame.new(target + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90))
    end

    updatePreview()
    local previewConn = RunService.RenderStepped:Connect(updatePreview)
    self:AddConnection(previewConn)

    self:AddConnection(task.delay((self.ThrowDelay or 1) + 0.12, function()
        if previewConn.Connected then
            previewConn:Disconnect()
        end
        if markerPart.Parent then
            markerPart:Destroy()
        end
        for _, dot in arcDots do
            if dot.Parent then
                dot:Destroy()
            end
        end
    end))
end

local function ReloadBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        -- Grant once at reload start as a failsafe for interrupted/edge states.
        grantJusticeCharge(self.Owner, self.OwnerProperties and self.OwnerProperties.Character, self.CharModule)

        self:AddConnection(task.delay(self.Duration, function()
            grantJusticeCharge(self.Owner, self.OwnerProperties and self.OwnerProperties.Character, self.CharModule)
        end))

        CommonFunctions.ApplyEffect({
            TargetHumanoid = self.OwnerProperties.Humanoid,
            EffectSettings = {
                Name = "Slowness",
                Level = 3,
                Duration = 5,
            },
        })

        return
    end

    -- Client-side fallback to prevent desync after other ability usage (e.g. Blindside first).
    grantJusticeCharge(self.Owner, self.OwnerProperties and self.OwnerProperties.Character, self.CharModule)
    self:AddConnection(task.delay(self.Duration, function()
        grantJusticeCharge(self.Owner, self.OwnerProperties and self.OwnerProperties.Character, self.CharModule)
    end))
end

local function JusticeExtraInit(self: Types.Ability)
    self.JusticeModel = Utils.Instance.FindFirstChild(self.OwnerProperties.Character, "Deagle")
end

local function JusticeBehaviour(self: Types.Ability)
    if not RunService:IsServer() then
        return
    end
    
    local fireDelay = self.FireDelay or 0.3

    --Shot Sound & Hitbox
    self:AddConnection(task.delay(fireDelay, function()
        task.spawn(function()
            Hitbox.New(self.Owner, {
                CFrameOffset = CFrame.new(0, 0, -(self.HitboxLength / 2)),
                Size = Vector3.new(3, 1.5, self.HitboxLength),
                Time = self.Duration,
                Reason = "The Gun Shot",
                Damage = self.Damage,
                EffectsToApply = {
                    {
                        Name = "Stunned",
                        Level = 1,
                        Duration = self.StunTime,
                        Subfolder = "KillerSpecific"
                    },
                },
                Connections = {
                    PostHit = function(Config: Types.HitboxSettings, Hum: Humanoid)
                        playJusticeStunAnimations(Hum, self.StunTime)
                        CommonFunctions.GrantRewardToPlayer(self.Owner, {Money = 6, EXP = 14, Reason = "stunning the killer with Justice"})
                    end,
                }
            })
        end)

        local firePart = self.JusticeModel and self.JusticeModel:FindFirstChild("FirePart")
        if firePart then
            local burst = firePart:FindFirstChild("Burst")
            if burst and burst:IsA("ParticleEmitter") then
                burst:Emit(4)
            end
            local front = firePart:FindFirstChild("Front")
            if front and front:IsA("ParticleEmitter") then
                front:Emit(12)
            end
            local smoke = firePart:FindFirstChild("Smoke")
            if smoke and smoke:IsA("ParticleEmitter") then
                smoke:Emit(8)
            end
            local flash = firePart:FindFirstChild("Flash")
            if flash and flash:IsA("ParticleEmitter") then
                flash:Emit(3)
            end

            if self.ShotSound and #self.ShotSound > 0 then
                Sounds.PlaySound(self.ShotSound, {Volume = 2}, {
                    Position = firePart.Position,
                })
            end
        end
    end))

    --Hide
    self:AddConnection(task.delay(2, function()
        if self.JusticeModel then
            for _, Part in self.JusticeModel:GetDescendants() do
                if Part:IsA("BasePart") then
                    Part.Transparency = 1
                end
            end
        end
    end))

    task.spawn(function()
        PlayerSpeedManager.AddSpeedFactor(self.Owner, self.Name, 0.3)
        self:AddConnection(task.delay(self.UseAnimationTrack and self.UseAnimationTrack.Length or self.Duration, function()
            PlayerSpeedManager.RemoveSpeedFactor(self.Owner, self.Name)
        end))
    end)

    --Show
    if self.JusticeModel then
        for _, Part in self.JusticeModel:GetDescendants() do
            if Part:IsA("BasePart") and not Part:HasTag("Transparent") then
                Part.Transparency = 0
            end
        end
    end
end

local function OnCommanderHit(self: Types.Ability, _hitbox: Types.HitboxDetails, _damage: number)
    -- Disabled for gameplay debugging: remove passive resistance while testing slash damage.
end

local Commander: Types.Survivor = Character.CreateSurvivor({
    Config = {
        Name = "Commander",
        Quote = "*pyro noises*",
        Render = "rbxassetid://108440668883002",

        Origin = {
            TooltipText = "Originates from Project Terminus!",
            Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
        },
    },

    GameplayConfig = {
        Abilities = {
            BodyArmor = Ability.New({
                Name = "Body Armor",
                -- Description = "Every time Commander gets damaged, he receives Resistance V for 1 second, acting as invincibility frames.",
                Passive = true,
            }),

            Blindside = Ability.New({
                Name = "Blindside",
                UseAnimation = "rbxassetid://115464540705396",

                ThrowDelay = 1,
                TriggerDelay = 3.5,
                FlashTime = 3.5,
                FlashRadius = 6,
                ThrowForce = 60,

                -- Description = "Commander picks up a flashbang grenade and throws it after 3.5 seconds, triggering it after 3.5 seconds and flashing the killer for 3.5 seconds if they're in a 6 stud radius.",

                Cooldown = 30,
                InputName = "FirstAbility",
                Duration = 2,

                Behaviour = BlindsideBehaviour,
            }),

            Reload = Ability.New({
                Name = "Reload",
                UseAnimation = "rbxassetid://126959065086515",
                Duration = 5,
                Cooldown = 40,
                InputName = "SecondAbility",
                SlownessLevel = 3,
                -- Description = "Commander reloads his gun. He takes 5 seconds to do so and gets Slowness III while reloading.",
                Behaviour = ReloadBehaviour,
            }),

            Justice = Ability.New({
                Name = "Justice",
                Description = "Commander pulls out a gun and shoots forward while in low speed. Does 50 damage to the killer and stuns them for 4.2 seconds.",
                UseAnimation = "rbxassetid://111007594419396",
                ShotSound = "",
                FireDelay = 0.3,
                Cooldown = 45,
                InputName = "ThirdAbility",
                Duration = 1/22 * 3,
                HitboxLength = 45,
                Damage = 50,
                StunTime = 4.2,

                UseSettings = {
                    InitialUses = 0,
                    Limited = true,
                },

                ExtraInit = JusticeExtraInit,

                Behaviour = JusticeBehaviour,
            }),
        },
    },

    OnHit = OnCommanderHit,
})

Commander.Config.Description = {
    {
        Type = "Separator",
        Text = "GENERAL INFO",
    },
    {
        Type = "Header",
        Text = Commander.Config.Name:upper(),
    },
    {
        Type = "Quote",
        Text = "\""..Commander.Config.Quote.."\""
    },
    {
        Type = "Text",
        Text = "Initially a simple soldier that managed to turn the military upside-down with his leadership. "
            .."After some altercations in a company he got hired in as a guard against anomalies, he managed to survive a fatal accident and become one of the peak soldiers in the army. "
            .."He's been intensely trained for years and has experience with handguns and flash grenades, using them as efficiently as possible and purchasing the tools with most quality.",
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
            "Health: "..tostring(Commander.GameplayConfig.Health),
            "Base Speed: "..tostring(Commander.GameplayConfig.BaseSpeed),
            "Sprint Speed: "..tostring(math.round(Commander.GameplayConfig.BaseSpeed * Commander.GameplayConfig.SprintSpeedMultiplier * 10) / 10),
            "Max Stamina: "..tostring(Commander.GameplayConfig.StaminaProperties.MaxStamina),
            "Stamina Loss per second: "..tostring(Commander.GameplayConfig.StaminaProperties.StaminaDrain),
            "Stamina Gain per second: "..tostring(Commander.GameplayConfig.StaminaProperties.StaminaGain),
        },
    },
    {
        Type = "Separator",
        Text = "PASSIVES",
    },
    {
        Type = "Header",
        Text = Commander.GameplayConfig.Abilities.BodyArmor.Name:upper(),
    },
    {
        Type = "Quote",
        Text = "\"Diamond armor, full set!\" -Minecraft Steve",
    },
    {
        Type = "Text",
        Text = "Every time Commander gets hit, he gets <b>Resistance V</b> for 1 second, acting as invincibility frames.",
        Image = "http://www.roblox.com/asset/?id=113412520",
    },
    {
        Type = "Separator",
        Text = "ABILITIES",
    },
    {
        Type = "Header",
        Text = Commander.GameplayConfig.Abilities.Blindside.Name:upper(),
    },
    {
        Type = "Text",
        Text = "Commander picks up a flashbang grenade and throws it after "..tostring(Commander.GameplayConfig.Abilities.Blindside.ThrowDelay)..
            " seconds, triggering it after "..tostring(Commander.GameplayConfig.Abilities.Blindside.TriggerDelay)..
            " seconds and inflicting the killer <b>Blindness</b> for "..tostring(Commander.GameplayConfig.Abilities.Blindside.FlashTime)..
            " seconds if they're in a "..tostring(Commander.GameplayConfig.Abilities.Blindside.FlashRadius)..
            " stud radius.",
    },
    {
        Type = "Header",
        Text = Commander.GameplayConfig.Abilities.Reload.Name:upper(),
    },
    {
        Type = "Text",
        Text = "Commander reloads his gun, getting <b>Slowness "..Utils.Math.IntToRoman(Commander.GameplayConfig.Abilities.Reload.SlownessLevel)..
            "</b> for "..tostring(Commander.GameplayConfig.Abilities.Reload.Duration).." seconds.",
    },
    {
        Type = "Header",
        Text = Commander.GameplayConfig.Abilities.Justice.Name:upper(),
    },
    {
        Type = "Text",
        Text = {
            "Commander shoots forward "
            ..tostring(Commander.GameplayConfig.Abilities.Justice.HitboxLength).." studs. If it hits the killer, they get stunned for "
            ..tostring(Commander.GameplayConfig.Abilities.Justice.StunTime).." seconds and receive "
            ..tostring(Commander.GameplayConfig.Abilities.Justice.Damage).." damage.",
            "This ability's charge is obtained through <b>Reload</b>."
        },
    },
}

return Commander
