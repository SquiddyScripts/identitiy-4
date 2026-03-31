local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Emote = require(ReplicatedStorage.Classes.Emote)

return Emote.New({
    Config = {
        Name = "T-Pose",
        Quote = "be not afraid.",
    },
    AnimationIds = "http://www.roblox.com/asset/?id=131815683461249",
    SoundIds = "rbxassetid://1839549655",
    SpeedMultiplier = 0.1,
})
