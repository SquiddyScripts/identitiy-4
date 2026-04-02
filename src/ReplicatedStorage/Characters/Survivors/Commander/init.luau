local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Character = require(ReplicatedStorage.Classes.Character)
local Ability = require(ReplicatedStorage.Classes.Ability)
local Hitbox = require(ReplicatedStorage.Classes.Hitbox)
local Types = require(ReplicatedStorage.Classes.Types)
local Utils = require(ReplicatedStorage.Modules.Utils)
local Sounds = require(ReplicatedStorage.Modules.Sounds)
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

local function grantJusticeCharge(charModule: Types.Survivor)
    local justiceAbility = nil
    local abilities = charModule and charModule.GameplayConfig and charModule.GameplayConfig.Abilities
    if abilities then
        justiceAbility = abilities.Justice

        if not justiceAbility then
            for key, ability in pairs(abilities) do
                if key == "Justice" or (typeof(ability) == "table" and ability.Name == "Justice") then
                    justiceAbility = ability
                    break
                end
            end
        end
    end

    if justiceAbility then
        justiceAbility:ChangeAbilityCharges("Set", 1)
        justiceAbility.CooldownPending = false
        justiceAbility.CooldownTimer = 0
        justiceAbility.OnCooldown = false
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
end

local function ReloadBehaviour(self: Types.Ability)
    if RunService:IsServer() then
        -- Grant once at reload start as a failsafe for interrupted/edge states.
        grantJusticeCharge(self.CharModule)

        self:AddConnection(task.delay(self.Duration, function()
            grantJusticeCharge(self.CharModule)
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
                UseAnimation = "",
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
