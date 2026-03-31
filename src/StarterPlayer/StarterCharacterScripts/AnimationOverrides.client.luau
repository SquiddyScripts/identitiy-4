local character = script.Parent

local movementAnimationSets = {
	idle = {
		"http://www.roblox.com/asset/?id=105539338432874",
		"http://www.roblox.com/asset/?id=110308807886882",
	},
	walk = {
		"http://www.roblox.com/asset/?id=115618811970764",
	},
	run = {
		"http://www.roblox.com/asset/?id=108214855705504",
	},
	jump = {
		"http://www.roblox.com/asset/?id=103582055726514",
	},
	fall = {
		"http://www.roblox.com/asset/?id=124930629087390",
	},
	climb = {
		"http://www.roblox.com/asset/?id=120418694103623",
	},
	sit = {
		"",
	},
}

local function normalizeAssetId(id: string): string
	if id == "" then
		return ""
	end
	if string.find(id, "rbxassetid://", 1, true) then
		return id
	end
	local numeric = string.match(id, "id=(%d+)")
	if numeric then
		return "rbxassetid://" .. numeric
	end
	return id
end

local function sortAnimationsByName(a: Instance, b: Instance): boolean
	return a.Name < b.Name
end

local function getOrCreateAnimation(container: Instance, index: number): Animation
	local animations = {}
	for _, child in container:GetChildren() do
		if child:IsA("Animation") then
			table.insert(animations, child)
		end
	end
	table.sort(animations, sortAnimationsByName)

	if animations[index] then
		return animations[index] :: Animation
	end

	local animation = Instance.new("Animation")
	animation.Name = `Animation{index}`
	animation.Parent = container
	return animation
end

local function applyMovementOverrides()
	local animateScript = character:WaitForChild("Animate", 10)
	if not animateScript or not animateScript:IsA("LocalScript") then
		return
	end

	for stateName, ids in movementAnimationSets do
		local stateContainer = animateScript:FindFirstChild(stateName)
		if not stateContainer then
			continue
		end

		for i, id in ipairs(ids) do
			local animation = getOrCreateAnimation(stateContainer, i)
			animation.AnimationId = normalizeAssetId(id)
		end
	end
end

applyMovementOverrides()
