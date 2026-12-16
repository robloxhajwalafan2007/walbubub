local __toolContainer = script.Parent

local function __findOriginal(id)
    for _, object in ipairs(__toolContainer:GetDescendants()) do
        if object:GetAttribute("__ToolCombinerOriginalId") == id then
            return object
        end
    end
    return nil
end

-- Original script: Damage

task.spawn(function()
    local script = __findOriginal("0ca4bd2f-41d6-474a-ac77-6b4cb295516a")

    if not script then
        warn("[Script Combiner] Original script reference missing: Damage")
        return
    end

    do
-- SERVER (Script inside the gun Tool)
-- Self-contained: needs only the parts listed in the setup check below, all inside the gun.
-- Animations are played HERE (server-side pose engine) so every player sees them.
-- The animation CFrames are defined inside this script (see ANIMATIONS), so nothing has to be
-- run in the command bar and the gun works as a Toolbox model.
task.wait(.1)
local gun = script.Parent
local debris = game:GetService("Debris")
local replicatedStorage = game:GetService("ReplicatedStorage")

----------------------------------------------------
-- SELF-CONTAINED SETUP (so the gun works when taken from the Toolbox)
----------------------------------------------------
-- Remotes are created here if they are missing, so nothing has to be added by hand.
local function ensureRemote(name)
	local r = gun:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = gun
	end
	return r
end

local re = ensureRemote("RemoteEvent")
local setMagReloadEvent = ensureRemote("MagStuffRemote")
local aimRelay = ensureRemote("AimRelay") -- client -> server: aim pitch + movement state

-- Effect templates live INSIDE the gun (GunParts folder). A copy in ReplicatedStorage.GunParts
-- is still accepted so older setups keep working.
local gunPartsFolder = gun:FindFirstChild("GunParts") or replicatedStorage:FindFirstChild("GunParts")

-- Check everything the gun needs and say exactly what is missing instead of hanging
local function find(root, path)
	local obj = root
	for part in string.gmatch(path, "[^%.]+") do
		obj = obj and obj:FindFirstChild(part)
	end
	return obj
end

local missing = {}
if not gunPartsFolder then
	table.insert(missing, "GunParts (folder inside the gun)")
end
for _, path in ipairs({
	"Handle.GunShot", "Handle.GunShotClose", "Handle.GunShotFar",
	"MuzzleFlash.PE1", "MuzzleFlash.PE2", "MuzzleFlash.PE3", "MuzzleFlash.PE4",
	"Barrel.Att0", "Barrel.Att1", "Barrel.Beam",
	"Mag",
	}) do
	if not find(gun, path) then
		table.insert(missing, path)
	end
end
if gunPartsFolder then
	for _, name in ipairs({"DustPart", "BulletHolePart", "Shell762U"}) do
		if not gunPartsFolder:FindFirstChild(name) then
			table.insert(missing, "GunParts." .. name)
		end
	end
end
if #missing > 0 then
	warn("[Gun] '" .. gun.Name .. "' is missing: " .. table.concat(missing, ", ") .. ". The gun is disabled until these exist.")
	return
end

local bang = gun.Handle.GunShot
local bangClose = gun.Handle.GunShotClose
local bangFar = gun.Handle.GunShotFar
local flash = gun.MuzzleFlash.PE1
local flash2 = gun.MuzzleFlash.PE2
local flash3 = gun.MuzzleFlash.PE3
local flash4 = gun.MuzzleFlash.PE4
local gunpart = gun.Barrel
local att0 = gunpart.Att0
local att1 = gunpart.Att1
local beam = gunpart.Beam
local dustPartTemplate = gunPartsFolder.DustPart
local bulletHoleTemplate = gunPartsFolder.BulletHolePart
local shellTemplate = gunPartsFolder.Shell762U
local mag = gun.Mag

----------------------------------------------------
-- SERVER-SIDE POSE ENGINE
-- Plays the animation data (ANIMS) by lerping each joint's
-- C0 every frame ON THE SERVER, so the movement replicates to every player.
-- (Motor6D.C0 replicates; Motor6D.Transform does not.)
----------------------------------------------------
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FADE = 0.1 -- seconds to blend an animation in/out
-- Non-looping animations with these names freeze on their last pose until stopped
local HOLD_LAST = {Idle = true, AimIdle = true, Jam = true, BoltIdle = true}

-- Client -> server: gun.AnimRelay  (client says which animation to play/stop)
local animRelay = gun:FindFirstChild("AnimRelay")
if not animRelay then
	animRelay = Instance.new("RemoteEvent")
	animRelay.Name = "AnimRelay"
	animRelay.Parent = gun
end

----------------------------------------------------
-- ANIMATIONS: the CFrames live right here in the script.
-- A pose is a CFrame applied on top of a joint (the same values an exported animation holds).
-- Edit the numbers below to change how the gun moves; nothing else is needed.
--   C(x, y, z, rxDeg, ryDeg, rzDeg)  builds a pose CFrame
--   "Right Arm" / "Left Arm" poses move the shoulders, "Handle" the gun grip, "Bolt" the bolt
-- (Optional: a ModuleScript or KeyframeSequence inside gun.Animations with the same name as one
--  of these replaces it.)
----------------------------------------------------
local ACTION = Enum.AnimationPriority.Action.Value
local ACTION2 = Enum.AnimationPriority.Action2.Value

-- Tuning
local SPRINT_LOWER_DEG = 35   -- how far the arms drop in the sprint pose (bigger = muzzle lower)
local SPRINT_BOB = 0.06       -- studs the arms bob while sprinting
local SPRINT_CYCLE = 0.6      -- seconds for one bob
local AIM_RAISE_DEG = 6       -- extra arm elevation when aiming
local KICK_DEG = {4, 5, 3.5}  -- muzzle climb of shot 1..3 (aimed shots use 60% of this)
local KICK_UP = 0.03          -- studs the arms jump on each shot

local function C(x, y, z, rx, ry, rz)
	return CFrame.new(x, y, z) * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
end

local function key(t, cf, w)
	return {time = t, cf = cf, w = w or 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In}
end

-- finishes an animation: sorts every joint's keys and works out the length
local function finish(parts, loop, priority)
	local length = 0
	for _, list in pairs(parts) do
		table.sort(list, function(a, b) return a.time < b.time end)
		if list[#list].time > length then length = list[#list].time end
	end
	return {length = length, loop = loop, priority = priority, parts = parts}
end

-- The hold pose: both hands on the gun
local HOLD_R = C(0, -1.15, -0.54, -8.44, 10.54, 118.8)
local HOLD_L = C(-1.33, -0.92, -0.98, 15.86, -32.44, -127.8)

local function sign(x)
	if x > 0 then return 1 elseif x < 0 then return -1 end
	return 0
end

-- raise (+deg) or lower (-deg) an arm from the hold pose
local function raise(cf, deg, side)
	local rx, ry, rz = cf:ToEulerAnglesXYZ()
	local s = sign(rz)
	if s == 0 then s = side end
	return CFrame.new(cf.Position) * CFrame.Angles(rx, ry, rz + s * math.rad(deg))
end

-- Arms-only animation built from the hold pose.
-- frames = {{time, r = right arm deg, l = left arm deg, ry = right y shift, ly = left y shift}, ...}
local function hands(loop, priority, frames)
	local right, left = {}, {}
	for _, f in ipairs(frames) do
		table.insert(right, key(f[1], raise(HOLD_R, f.r or 0, 1) + Vector3.new(0, f.ry or 0, 0)))
		table.insert(left, key(f[1], raise(HOLD_L, f.l or 0, -1) + Vector3.new(0, f.ly or 0, 0)))
	end
	return finish({["Right Arm"] = right, ["Left Arm"] = left}, loop, priority)
end

local DEFAULT_ANIMS = {}

-- SPRINT: arms lowered, small bob, loops
do
	local frames = {}
	for i = 0, 6 do
		local s = math.sin(2 * math.pi * i / 6)
		table.insert(frames, {
			SPRINT_CYCLE * i / 6,
			r = -SPRINT_LOWER_DEG + 1.5 * s, l = -SPRINT_LOWER_DEG + 1.5 * s,
			ry = SPRINT_BOB * s, ly = SPRINT_BOB * s,
		})
	end
	DEFAULT_ANIMS.Sprint = hands(true, ACTION, frames)
end

DEFAULT_ANIMS.Idle = hands(true, ACTION, {
	{0},
	{1, r = 0.6, l = 0.6, ry = 0.03, ly = 0.03},
	{2},
})

DEFAULT_ANIMS.AimIdle = hands(true, ACTION, {
	{0, r = AIM_RAISE_DEG, l = AIM_RAISE_DEG},
	{1, r = AIM_RAISE_DEG + 0.4, l = AIM_RAISE_DEG + 0.4, ry = 0.015, ly = 0.015},
	{2, r = AIM_RAISE_DEG, l = AIM_RAISE_DEG},
})

DEFAULT_ANIMS.Equip = hands(false, ACTION2, {
	{0, r = -60, l = -60},
	{0.2, r = -25, l = -25},
	{0.4},
})

-- SHOTS: Kickback1-3 from the hip, AimShoot1-3 while aiming
for i = 1, 3 do
	local sideways = (i % 2 == 0) and -1 or 1
	local function kick(scale, base)
		local k = KICK_DEG[i] * scale
		return hands(false, ACTION2, {
			{0, r = base, l = base},
			{0.03, r = base + k + sideways, l = base + k - sideways, ry = KICK_UP, ly = KICK_UP},
			{0.14, r = base, l = base},
		})
	end
	DEFAULT_ANIMS["Kickback" .. i] = kick(1, 0)
	DEFAULT_ANIMS["AimShoot" .. i] = kick(0.6, AIM_RAISE_DEG)
end

DEFAULT_ANIMS.Reload = hands(false, ACTION2, {
	{0},
	{0.25, l = -45},
	{0.55, l = -55, r = -6},
	{0.85, l = -30, r = -3},
	{1.1},
})

DEFAULT_ANIMS.Jam = hands(false, ACTION2, {
	{0},
	{0.15, r = 8, l = 8},
})

DEFAULT_ANIMS.Unjam = hands(false, ACTION2, {
	{0, r = 8, l = 8},
	{0.2, r = -12},
	{0.45},
})

-- BOLT: both arms, the gun grip (Handle) and the bolt itself. Exact keyframes of your export.
DEFAULT_ANIMS.Bolt = finish({
	["Right Arm"] = {
		key(0,    C(0, -1.15, -0.54, -8.44, 10.54, 118.8)),
		key(0.08, C(0.31, -0.66, -0.23, -11.81, 14.07, 119.06)),
		key(0.13, C(0.38, -0.47, -0.46, -8.35, 6.35, 118.17)),
		key(0.23, C(0.35, -0.5, -0.71, -8.98, 5.41, 124.39)),
		key(0.33, C(-0.08, -0.79, -0.62, -8.98, 5.41, 124.39)),
		key(0.47, C(-0.08, -0.79, -0.62, -9.1, -10.65, 121.84)),
		key(0.67, C(0, -1.15, -0.54, -8.44, 10.54, 118.8)),
	},
	["Left Arm"] = {
		key(0,    C(-1.33, -0.92, -0.98, 15.86, -32.44, -127.8)),
		key(0.13, C(-1.47, -0.75, -0.87, -4.06, -48.19, -145.22)),
		key(0.33, C(-1.47, -0.85, -0.9, 4.97, -39.11, -139.17)),
		key(0.5,  C(-1.36, -1.01, -0.85, 15.57, -30.73, -133.08)),
		key(0.67, C(-1.33, -0.92, -0.98, 15.86, -32.44, -127.8)),
	},
	["Handle"] = {
		key(0,    C(0, 0, 0)),
		key(0.13, C(-0.16, -0.16, 0.64, -5.07, -5.34, 1.76)),
		key(0.33, C(-0.23, -0.46, 0.26, -10.65, -11.51, 3.18)),
		key(0.5,  C(-0.29, -0.4, 0.05, -10.49, 21.78, -2.83)),
		key(0.67, C(0, 0, 0)),
	},
	["Bolt"] = {
		key(0,    C(0, 0, 0)),
		key(0.13, C(0, 0, 0)),
		key(0.33, C(0.49, 0, 0)),
		key(0.5,  C(0, 0, 0)),
		key(0.67, C(0, 0, 0)),
	},
}, false, ACTION2)



-- >>> CMD ANIM: AimShoot2
DEFAULT_ANIMS.AimShoot2 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.55717, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Head"] = {
		{time = 0, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.42828, 0.0968, -1.29234, 9.29401, -27.378, -113.63643), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-1.42828, -0.12857, -1.29234, 23.36976, -24.08525, -102.52256), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.11574, -0.14123, -0.80151, 7.34663, -1.88664, 109.02179), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-0.11577, -0.14124, -0.80148, -2.25003, -2.02132, 98.48218), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: AimShoot2

-- >>> CMD ANIM: Reload
DEFAULT_ANIMS.Reload = finish({
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.16667, cf = C(-1.65812, -1.34737, -0.589, -15.91667, -65.4282, -129.81832), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(-1.71332, -1.44405, -0.68696, -31.27395, -57.63641, -143.36806), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.36667, cf = C(-1.71331, -1.78, -0.68697, -31.27395, -57.63641, -143.36806), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.48333, cf = C(-0.97078, -1.04104, -0.36161, 8.85711, -32.2937, -100.08043), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.6, cf = C(-0.16165, -1.04105, 0.30765, -21.98028, -75.8061, -127.11399), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.73333, cf = C(-0.97078, -1.04104, -0.36161, 8.85711, -32.2937, -100.08043), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.86667, cf = C(-1.71331, -1.78, -0.68697, -31.27395, -57.63641, -143.36806), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.96667, cf = C(-1.71332, -1.44405, -0.68696, -31.27395, -57.63641, -143.36806), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 1.06667, cf = C(-1.37569, -1.15248, -0.58905, -15.91667, -65.4282, -129.81832), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 1.2, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Mag"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.16667, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(-0.11114, -0.17307, 0, 0, 0, -20.38899), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.36667, cf = C(-0.04504, -0.53518, 0.12521, 0.00001, 0, -11.23961), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.48333, cf = C(-0.06105, 0.09808, 0.78144, -5.88992, 12.67684, 22.20704), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.6, cf = C(1.58511, 0.58895, 0.64875, 39.02571, -58.21024, 44.42371), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.73333, cf = C(-0.06105, 0.09808, 0.78144, -5.88992, 12.67684, 22.20704), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.86667, cf = C(-0.04504, -0.53518, 0.12521, 0.00001, 0, -11.23961), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.96667, cf = C(-0.11114, -0.17307, 0, 0, 0, -20.38899), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 1.06667, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.16667, cf = C(0.60767, -1.24059, -0.24662, -19.21641, -2.07186, 109.08677), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.36667, cf = C(0.60767, -1.24059, -0.24662, -19.21641, -2.07186, 112.79549), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.51667, cf = C(0.60767, -1.24059, -0.24662, -23.13026, -3.70741, 112.59809), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.6, cf = C(0.60767, -1.24059, -0.24662, -19.21641, -2.07186, 109.08677), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 1.2, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Reload

-- >>> CMD ANIM: Bolt
DEFAULT_ANIMS.Bolt = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.40952, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Charging Handle"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0.02059, -0.01346, 0.04744, 179.99999, 85.67722, -180.00001), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.50221, -0.01346, 0.06624, -0.00001, 84.24286, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.35, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Charging Tube"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.40952, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(-1.67501, -0.38906, -0.93594, 54.57142, -43.82364, -92.93827), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(-1.67501, -0.38906, -0.93594, 54.57142, -43.82364, -98.28387), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(-1.18804, -0.56271, -0.93597, 53.94836, -46.7551, -98.72681), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(-0.81903, -0.5627, -0.48447, 56.33548, -33.67342, -102.57836), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.5, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0.13103, -0.82513, -0.40969, 15.58665, 3.93388, 99.19822), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.5, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Bolt

-- >>> CMD ANIM: Sprint
DEFAULT_ANIMS.Sprint = finish({
	["Left Arm"] = {
		{time = 0, cf = C(0.00003, -0.15935, 0.00002, 37.73943, 24.71725, -52.91822), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.46494, -0.38038, 0.4101, -52.36727, 72.66521, 118.51434), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, true, ACTION)
-- <<< CMD ANIM: Sprint

-- >>> CMD ANIM: Unjam
DEFAULT_ANIMS.Unjam = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.40952, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Charging Handle"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0.02059, -0.01346, 0.04744, 179.99999, 85.67722, -180.00001), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.50221, -0.01346, 0.06624, -0.00001, 84.24286, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.35, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Charging Tube"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(0.40952, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(-1.67501, -0.38906, -0.93594, 54.57142, -43.82364, -92.93827), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.2, cf = C(-1.67501, -0.38906, -0.93594, 54.57142, -43.82364, -98.28387), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.26667, cf = C(-1.18804, -0.56271, -0.93597, 53.94836, -46.7551, -98.72681), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(-0.81903, -0.5627, -0.48447, 56.33548, -33.67342, -102.57836), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.5, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0.13103, -0.82513, -0.40969, 15.58665, 3.93388, 99.19822), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.5, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Unjam

-- >>> CMD ANIM: Jam
DEFAULT_ANIMS.Jam = finish({
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, true, ACTION)
-- <<< CMD ANIM: Jam

-- >>> CMD ANIM: AimIdle
DEFAULT_ANIMS.AimIdle = finish({
	["Head"] = {
		{time = 0, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, true, ACTION)
-- <<< CMD ANIM: AimIdle

-- >>> CMD ANIM: Kickback1
DEFAULT_ANIMS.Kickback1 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.30943, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.35345, -0.51205, -1.68414, 37.97498, -29.64272, -107.49609), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(-1.83817, -0.73185, -1.53293, 43.8785, -18.10715, -93.04824), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.19067, -0.82513, -0.40965, -18.87008, -4.2398, 106.06619), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0.29401, -0.82513, -0.40967, -19.32244, -0.21359, 94.47009), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Kickback1

-- >>> CMD ANIM: Kickback2
DEFAULT_ANIMS.Kickback2 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.30943, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.35347, -0.51204, -1.68413, 23.95617, -29.64272, -107.49609), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(-1.83817, -0.73185, -1.53293, 43.8785, -18.10715, -93.04824), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.19066, -0.82512, -0.40962, -4.85126, -4.2398, 106.06619), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0.29401, -0.82513, -0.40967, -19.32244, -0.21359, 94.47009), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Kickback2

-- >>> CMD ANIM: Kickback3
DEFAULT_ANIMS.Kickback3 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.30943, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.35347, -0.51203, -1.68413, 48.34471, -29.64272, -107.49609), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(-1.83817, -0.73185, -1.53293, 43.8785, -18.10715, -93.04824), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.19068, -0.82511, -0.40963, -29.23981, -4.2398, 106.06619), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0.29401, -0.82513, -0.40967, -19.32244, -0.21359, 94.47009), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.18333, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Kickback3

-- >>> CMD ANIM: AimShoot1
DEFAULT_ANIMS.AimShoot1 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.55717, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Head"] = {
		{time = 0, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.42829, 0.09676, -1.2923, 20.11044, -26.81634, -110.09587), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-1.42828, -0.12857, -1.29234, 23.36976, -24.08525, -102.52256), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.11576, -0.14124, -0.80149, -1.97255, -2.29291, 105.8441), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-0.11577, -0.14124, -0.80148, -2.25003, -2.02132, 98.48218), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: AimShoot1

-- >>> CMD ANIM: AimShoot3
DEFAULT_ANIMS.AimShoot3 = finish({
	["Bolt"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(0.55717, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Head"] = {
		{time = 0, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.11667, cf = C(0, 0, 0, 0, -8.92491, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-1.42829, 0.09677, -1.29228, 29.18727, -26.81634, -110.09587), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-1.42828, -0.12857, -1.29234, 23.36976, -24.08525, -102.52256), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(-1.67505, 0.09676, -1.29232, 25.3672, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.05, cf = C(-0.11575, -0.14124, -0.80145, -11.04938, -2.29291, 105.8441), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.1, cf = C(-0.11577, -0.14124, -0.80148, -2.25003, -2.02132, 98.48218), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.15, cf = C(0.13103, -0.14124, -0.8015, -2.20359, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: AimShoot3

-- >>> CMD ANIM: Idle
DEFAULT_ANIMS.Idle = finish({
	["Left Arm"] = {
		{time = 0, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, true, ACTION)
-- <<< CMD ANIM: Idle

-- >>> CMD ANIM: Equip
DEFAULT_ANIMS.Equip = finish({
	["Handle"] = {
		{time = 0, cf = C(0.11133, -0.04782, -0.06399, 76.82404, -9.42455, 1.93179), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.13333, cf = C(-0.06355, -0.3233, -0.40304, 68.27226, 14.90732, -25.45682), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.41667, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.63333, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Left Arm"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.13333, cf = C(-0.40552, -0.20463, -0.4266, 31.0038, -29.8635, -51.47608), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.33333, cf = C(-1.01379, -0.51157, -1.06649, 36.19226, -29.67611, -27.4318), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.63333, cf = C(-1.67505, -0.58713, -1.6841, 42.38002, -21.95593, -97.41855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
	["Right Arm"] = {
		{time = 0, cf = C(0, 0, 0, 0, 0, 0), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.13333, cf = C(-0.37406, -0.45117, 0, 0, 0, 50.33855), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
		{time = 0.63333, cf = C(0.13103, -0.82513, -0.40969, -19.21641, -2.07186, 99.78257), w = 1, style = Enum.EasingStyle.Linear, dir = Enum.EasingDirection.In},
	},
}, false, ACTION)
-- <<< CMD ANIM: Equip

----------------------------------------------------
-- ANIMATION TABLE: the defaults above, plus optional replacements from gun.Animations
-- Each child of gun.Animations can be a ModuleScript (exported keyframe table) or a
-- KeyframeSequence; its name is the animation it replaces.
----------------------------------------------------
local ANIMS = {}
for name, anim in pairs(DEFAULT_ANIMS) do
	ANIMS[name] = anim
end

local function mapStyle(name)
	if name == "Constant" then return "Constant" end
	if name == "CubicV2" then return Enum.EasingStyle.Cubic end
	local ok, result = pcall(function() return Enum.EasingStyle[name] end)
	return (ok and result) or Enum.EasingStyle.Linear
end

local function mapDirection(name)
	local ok, result = pcall(function() return Enum.EasingDirection[name] end)
	return (ok and result) or Enum.EasingDirection.In
end

local function enumName(v, default)
	if typeof(v) == "EnumItem" then return v.Name end
	return default
end

local function addPose(parts, partName, time, cf, w, styleName, dirName)
	local list = parts[partName]
	if not list then
		list = {}
		parts[partName] = list
	end
	table.insert(list, {
		time = time,
		cf = cf,
		w = w,
		style = mapStyle(styleName),
		dir = mapDirection(dirName),
	})
end

-- from a ModuleScript's returned table (the exported keyframe format)
local function readModule(data)
	local parts, length = {}, 0

	local function walk(poses, time)
		for name, pd in pairs(poses) do
			local w = pd.Weight or 1
			if w > 0 then
				addPose(parts, name, time, pd.CFrame or CFrame.new(), w,
					enumName(pd.EasingStyle, "Linear"), enumName(pd.EasingDirection, "In"))
			end
			if pd.SubPoses then walk(pd.SubPoses, time) end
		end
	end

	for time, frame in pairs(data.Keyframes or {}) do
		if time > length then length = time end
		walk(frame.Poses or {}, time)
	end

	return {
		length = length,
		loop = data.Loop == true,
		priority = (typeof(data.Priority) == "EnumItem") and data.Priority.Value or Enum.AnimationPriority.Action.Value,
		parts = parts,
	}
end

-- from a KeyframeSequence instance
local function readSequence(seq)
	local parts, length = {}, 0

	local function walk(parent, time)
		for _, child in ipairs(parent:GetChildren()) do
			if child:IsA("Pose") then
				if child.Weight > 0 then
					addPose(parts, child.Name, time, child.CFrame, child.Weight,
						child.EasingStyle.Name, child.EasingDirection.Name)
				end
				walk(child, time)
			end
		end
	end

	for _, kf in ipairs(seq:GetChildren()) do
		if kf:IsA("Keyframe") then
			if kf.Time > length then length = kf.Time end
			walk(kf, kf.Time)
		end
	end

	return {length = length, loop = seq.Loop, priority = seq.Priority.Value, parts = parts}
end

do
	local replaced = 0
	local folder = gun:FindFirstChild("Animations") -- optional
	if folder then
		for _, child in ipairs(folder:GetChildren()) do
			local ok, anim
			if child:IsA("ModuleScript") then
				ok, anim = pcall(function() return readModule(require(child)) end)
			elseif child:IsA("KeyframeSequence") then
				ok, anim = pcall(readSequence, child)
			end

			if ok and anim then
				for _, list in pairs(anim.parts) do
					table.sort(list, function(x, y) return x.time < y.time end)
				end
				ANIMS[child.Name] = anim
				replaced += 1
			elseif ok == false then
				warn("[Gun] Could not read animation '" .. child.Name .. "': " .. tostring(anim))
			end
		end
	end

	-- publish every animation's length so clients can use it without holding the data
	local count = 0
	for name, anim in pairs(ANIMS) do
		count += 1
		local safe = name:gsub("[^%w_]", "_")
		gun:SetAttribute("AnimLen_" .. safe, anim.length)
	end
	gun:SetAttribute("AnimsReady", true)

	print(("[Gun] Animations ready: %d (%d replaced from gun.Animations)"):format(count, replaced))
end

-- Value of one joint's timeline at time t (lerp / tween between surrounding keyframes)
local function sample(list, t)
	local n = #list
	if t <= list[1].time then return list[1].cf, list[1].w end
	if t >= list[n].time then return list[n].cf, list[n].w end

	for i = 1, n - 1 do
		local a, b = list[i], list[i + 1]
		if t >= a.time and t <= b.time then
			local span = b.time - a.time
			local alpha = (span > 0) and ((t - a.time) / span) or 1
			if a.style == "Constant" then
				alpha = 0
			else
				alpha = TweenService:GetValue(alpha, a.style, a.dir)
			end
			return a.cf:Lerp(b.cf, alpha), a.w + (b.w - a.w) * alpha
		end
	end
	return list[n].cf, list[n].w
end

local states = setmetatable({}, {__mode = "k"}) -- [character] = state
local running = {}                              -- characters currently being driven

local function getState(character)
	local st = states[character]
	if not st then
		st = {active = {}, joints = {}, jointsAt = 0, origC0 = {}}
		states[character] = st
	end
	return st
end

----------------------------------------------------
-- ARM LOCK
-- While the gun is equipped, each shoulder Motor6D is switched off and replaced by a Weld
-- with identical C0/C1. The Animator (walk, idle, default tool hold) can only drive
-- Motor6Ds, so it can no longer move the arms at all. Only the gun animations move them,
-- by writing the Weld's C0 (which replicates to every player).
----------------------------------------------------
local LOCK_PREFIX = "GunArmLock_"
local SHOULDERS = {"Right Shoulder", "Left Shoulder"} -- R6 joints under Torso

----------------------------------------------------
-- PROCEDURAL AIM (arms follow where the player aims, head pitches, breathing)
-- The client sends its aim pitch and state (idle / walk / ads / sprint). Each frame the arm
-- lock welds are driven toward a target C0 built from that pitch, and the gun animation
-- poses are applied ON TOP of it (final C0 = aim base * animation pose).
----------------------------------------------------
local AIM_SMOOTHNESS = 0.2 -- 0..1, how fast arms/head chase the target (per 1/60 s)
local NECK_FOLLOW = 0.3    -- how much of the pitch the head takes
-- pitchOffset: extra rotation (radians). breath: breathing amplitude (studs).
-- down: arm drop (studs). follow: 0..1, how much of the aim pitch the arms take.
local AIM_STATES = {
	idle   = {pitchOffset = 0,    breath = 0.08, down = 0, follow = 1},
	walk   = {pitchOffset = -0.1, breath = 0.05, down = 0, follow = 1},
	ads    = {pitchOffset = 0,    breath = 0.02, down = 0, follow = 1},
	sprint = {pitchOffset = 0,    breath = 0.03, down = 0, follow = 0}, -- the Sprint animation sets the pose
}

local function lockArms(character)
	local torso = character and character:FindFirstChild("Torso")
	if not torso then return end
	for _, jointName in ipairs(SHOULDERS) do
		local motor = torso:FindFirstChild(jointName)
		if motor and motor:IsA("Motor6D") and motor.Part0 and motor.Part1
			and not torso:FindFirstChild(LOCK_PREFIX .. jointName) then
			local weld = Instance.new("Weld")
			weld.Name = LOCK_PREFIX .. jointName
			weld.Part0 = motor.Part0
			weld.Part1 = motor.Part1
			-- RestC0 is set by MoveAnimServer if it has been moving this joint, so the lock
			-- starts from the true rest pose instead of a half-animated one
			weld.C0 = motor:GetAttribute("RestC0") or motor.C0
			weld.C1 = motor.C1
			weld.Parent = torso
			motor.Enabled = false
		end
	end
	-- start the procedural aim from the true rest pose of both shoulders and the neck
	local rightMotor = torso:FindFirstChild("Right Shoulder")
	local leftMotor = torso:FindFirstChild("Left Shoulder")
	local neck = torso:FindFirstChild("Neck")
	if rightMotor and leftMotor and rightMotor:IsA("Motor6D") and leftMotor:IsA("Motor6D") then
		local st = getState(character)
		local rightRest = rightMotor:GetAttribute("RestC0") or rightMotor.C0
		local leftRest = leftMotor:GetAttribute("RestC0") or leftMotor.C0
		local neckRest
		if neck and neck:IsA("Motor6D") then
			neckRest = neck:GetAttribute("RestC0") or neck.C0
			st.origC0[neck] = neckRest -- so unlockArms puts the head back
			neck:SetAttribute("GunDriven", true) -- tells MoveAnimServer to leave the neck alone
		end
		st.aim = {
			rightRest = rightRest, leftRest = leftRest, neckRest = neckRest,
			right = rightRest, left = leftRest, neck = neckRest,
		}
		st.aimPitch = 0
		st.aimState = "idle"
		running[character] = st
	end

	local st = states[character]
	if st then st.jointsAt = 0 end -- rebuild the joint map next frame
end

local function unlockArms(character)
	if not character then return end

	-- put every joint we moved back to its original C0
	local st = states[character]
	if st then
		for joint, orig in pairs(st.origC0) do
			if joint.Parent then joint.C0 = orig end
		end
		st.origC0 = {}
		st.active = {}
		st.aim = nil
		st.jointsAt = 0
		running[character] = nil
	end

	local torso = character:FindFirstChild("Torso")
	if not torso then return end
	local neckJoint = torso:FindFirstChild("Neck")
	if neckJoint then neckJoint:SetAttribute("GunDriven", nil) end
	for _, jointName in ipairs(SHOULDERS) do
		local motor = torso:FindFirstChild(jointName)
		if motor and motor:IsA("Motor6D") then
			motor.Enabled = true
		end
		local weld = torso:FindFirstChild(LOCK_PREFIX .. jointName)
		if weld then weld:Destroy() end
	end
end

-- partName -> the joint that drives it. Lock welds win over (disabled) shoulder Motor6Ds.
local function refreshJoints(character, st)
	local now = os.clock()
	if now - st.jointsAt < 0.5 then return end
	st.jointsAt = now
	local joints = {}
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("Motor6D") and d.Enabled and d.Part1 and not joints[d.Part1.Name] then
			joints[d.Part1.Name] = d
		end
	end
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("Weld") and d.Name:sub(1, #LOCK_PREFIX) == LOCK_PREFIX and d.Part1 then
			joints[d.Part1.Name] = d
		end
	end
	st.joints = joints
end

-- FIXED: a re-requested one-shot (reload, bolt, shots...) removes its old copy and restarts
-- from the beginning instead of being dropped as "already playing".
local function playAnim(character, name)
	local c = ANIMS[name]
	if not c then
		warn("[Gun] No animation named '" .. name .. "' in gun.Animations")
		return
	end

	local st = getState(character)
	for i = #st.active, 1, -1 do
		local a = st.active[i]
		if a.name == name then
			if c.loop or HOLD_LAST[name] then
				if a.target == 1 then return end -- looping/held: keep the one already running
			end
			table.remove(st.active, i) -- one-shot: restart from the beginning
		end
	end

	table.insert(st.active, {
		name = name,
		c = c,
		start = os.clock(),
		fade = 0,
		target = 1,
		hold = HOLD_LAST[name] == true,
	})
	running[character] = st
end

local function stopAllAnims(character)
	local st = character and states[character]
	if not st then return end
	for _, a in ipairs(st.active) do
		a.target = 0
	end
end

-- Moves the smoothed aim targets one step and returns {partName = base C0} (or nil if no aim)
local function updateAim(st, dt)
	local aim = st.aim
	if not aim then return nil end

	local cfg = AIM_STATES[st.aimState or "idle"] or AIM_STATES.idle
	local pitch = st.aimPitch or 0
	local alpha = 1 - (1 - AIM_SMOOTHNESS) ^ (dt * 60) -- frame-rate independent smoothing

	local breath = math.sin(os.clock() * 1.5) * cfg.breath
	local armPitch = pitch * cfg.follow + cfg.pitchOffset
	local lift = Vector3.new(0, cfg.down + breath, 0)

	-- pitch is applied before the rest rotation, like CFrame.Angles(pitch, yaw, 0)
	local rightTarget = CFrame.new(aim.rightRest.Position + lift) * CFrame.Angles(armPitch, 0, 0) * aim.rightRest.Rotation
	local leftTarget = CFrame.new(aim.leftRest.Position + lift) * CFrame.Angles(armPitch, 0, 0) * aim.leftRest.Rotation
	aim.right = aim.right:Lerp(rightTarget, alpha)
	aim.left = aim.left:Lerp(leftTarget, alpha)

	if aim.neckRest then
		-- head only pitches (no yaw)
		local neckTarget = aim.neckRest * CFrame.Angles(-pitch * NECK_FOLLOW, 0, 0)
		aim.neck = aim.neck:Lerp(neckTarget, alpha)
	end

	return {["Right Arm"] = aim.right, ["Left Arm"] = aim.left, ["Head"] = aim.neckRest and aim.neck or nil}
end

local function stepCharacter(character, st, dt)
	local now = os.clock()
	local active = st.active

	-- fades, auto-end, removal
	for i = #active, 1, -1 do
		local a = active[i]
		local elapsed = now - a.start
		if a.target == 1 and not a.c.loop and not a.hold and elapsed >= a.c.length then
			a.target = 0 -- finished: fade out
		end
		if a.fade < a.target then
			a.fade = math.min(a.target, a.fade + dt / FADE)
		elseif a.fade > a.target then
			a.fade = math.max(a.target, a.fade - dt / FADE)
		end
		if a.target == 0 and a.fade <= 0 then
			table.remove(active, i)
		end
	end

	-- low priority first, later-started on top
	-- Idle-type base layers (Idle, AimIdle, Jam) always sit UNDER one-shot actions (shoot, reload,
	-- bolt, equip), so the idle that is started right after a shot can't hide the shot animation.
	table.sort(active, function(x, y)
		if x.hold ~= y.hold then return x.hold end
		if x.c.priority ~= y.c.priority then return x.c.priority < y.c.priority end
		return x.start < y.start
	end)

	refreshJoints(character, st)
	local aimBase = updateAim(st, dt)

	for partName, joint in pairs(st.joints) do
		local result = CFrame.new()
		local touched = false

		for _, a in ipairs(active) do
			local list = a.c.parts[partName]
			if list then
				local t = now - a.start
				if a.c.loop and a.c.length > 0 then
					t = t % a.c.length
				end
				local cf, w = sample(list, t)
				result = result:Lerp(cf, math.clamp(w, 0, 1) * a.fade)
				touched = true
			end
		end

		local base = aimBase and aimBase[partName]
		if base then
			-- arms and head: procedural aim pose, with the animation pose applied on top
			joint.C0 = base * result
		else
			local orig = st.origC0[joint]
			if touched then
				if not orig then
					orig = joint.C0
					st.origC0[joint] = orig
				end
				-- Transform sits between C0 and C1, so offsetting C0 gives the same result
				joint.C0 = orig * result
			elseif orig then
				joint.C0 = orig -- animation released this joint: put it back
				st.origC0[joint] = nil
			end
		end
	end

	if #active == 0 and not st.aim and next(st.origC0) == nil then
		running[character] = nil
	end
end

RunService.Heartbeat:Connect(function(dt)
	for character, st in pairs(running) do
		if character.Parent == nil then
			running[character] = nil
		else
			stepCharacter(character, st, dt)
		end
	end
end)

----------------------------------------------------
-- MOTOR6D GRIP
-- Roblox attaches a tool with a plain Weld (RightGrip), which animations can't move. On equip
-- that weld is switched off and replaced by a Motor6D with the same C0/C1, so the gun's
-- "Handle" pose (and anything jointed to the Handle, like the Bolt) moves with the animations.
----------------------------------------------------
local gripMotor, gripWeld

local function detachGripMotor()
	if gripMotor then
		gripMotor:Destroy()
		gripMotor = nil
	end
	if gripWeld and gripWeld.Parent then
		gripWeld.Enabled = true
	end
	gripWeld = nil
end

local function attachGripMotor(character)
	detachGripMotor()

	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local handle = gun:FindFirstChild("Handle")
	if not (humanoid and handle) then return end

	local rightArm
	if humanoid.RigType == Enum.HumanoidRigType.R15 then
		rightArm = character:FindFirstChild("RightHand")
	else
		rightArm = character:FindFirstChild("Right Arm")
	end
	if not rightArm then return end

	-- Roblox creates the RightGrip weld a moment after the tool is equipped
	local weld
	local deadline = os.clock() + 2
	repeat
		for _, c in ipairs(rightArm:GetChildren()) do
			if c.Name == "RightGrip" and c:IsA("Weld") then
				weld = c
				break
			end
		end
		if not weld then task.wait() end
	until weld or os.clock() > deadline or gun.Parent ~= character
	if not weld or gun.Parent ~= character then return end

	weld.Enabled = false

	local motor = Instance.new("Motor6D")
	motor.Name = "RightGrip"
	motor.Part0 = rightArm
	motor.Part1 = handle
	motor.C0 = CFrame.new(0, -rightArm.Size.Y / 2, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
	motor.C1 = gun.Grip
	motor.Parent = rightArm

	gripWeld, gripMotor = weld, motor

	local st = states[character]
	if st then st.jointsAt = 0 end -- let the animation engine find the new joint right away
end

-- Remember who is holding the gun: lock their arms + swap the grip on equip, undo on unequip
local holderChar
gun.Equipped:Connect(function()
	holderChar = gun.Parent
	lockArms(holderChar)
	task.spawn(attachGripMotor, holderChar)
end)
gun.Unequipped:Connect(function()
	detachGripMotor()
	if holderChar then
		unlockArms(holderChar)
		holderChar = nil
	end
end)

aimRelay.OnServerEvent:Connect(function(player, pitch, stateName)
	if typeof(pitch) ~= "number" or pitch ~= pitch then return end -- not a number / NaN
	if typeof(stateName) ~= "string" or not AIM_STATES[stateName] then return end
	local character = player.Character
	if not character or gun.Parent ~= character then return end
	local st = states[character]
	if not st or not st.aim then return end
	st.aimPitch = math.clamp(pitch, -1.4, 1.4)
	st.aimState = stateName
end)

animRelay.OnServerEvent:Connect(function(player, name, action)
	if typeof(name) ~= "string" or typeof(action) ~= "string" then return end
	local character = player.Character
	if not character then return end

	if action == "StopAll" then
		stopAllAnims(character)
	elseif action == "Play" then
		-- only accept it if the gun is actually in that player's hands
		if gun.Parent ~= character then return end
		playAnim(character, name)
	end
end)

-- Handle mag transparency for all clients
setMagReloadEvent.OnServerEvent:Connect(function(player, makeTransparent)
	if mag then
		mag.Transparency = makeTransparent and 1 or 0
	end
end)


-- Per-limb damage (R6 + R15)
local TORSO_DMG = math.huge
local ARM_DMG = math.huge
local LEG_DMG = math.huge

local limbDamage = {
	-- shared
	Head = math.huge,
	HumanoidRootPart = TORSO_DMG, -- sits inside the torso on both rigs

	-- R6
	Torso = TORSO_DMG,
	["Left Arm"] = ARM_DMG,
	["Right Arm"] = ARM_DMG,
	["Left Leg"] = LEG_DMG,
	["Right Leg"] = LEG_DMG,

	-- R15
	UpperTorso = TORSO_DMG,
	LowerTorso = TORSO_DMG,
	LeftUpperArm = ARM_DMG,
	LeftLowerArm = ARM_DMG,
	LeftHand = ARM_DMG,
	RightUpperArm = ARM_DMG,
	RightLowerArm = ARM_DMG,
	RightHand = ARM_DMG,
	LeftUpperLeg = LEG_DMG,
	LeftLowerLeg = LEG_DMG,
	LeftFoot = LEG_DMG,
	RightUpperLeg = LEG_DMG,
	RightLowerLeg = LEG_DMG,
	RightFoot = LEG_DMG,
}

local function getDamageForPart(part)
	return limbDamage[part.Name] or 10
end



-- Basic server-side fire rate guard
-- Must be clearly BELOW the client's coolDown (0.047). Network jitter bunches shots together,
-- and anything at/above the cooldown silently drops real shots in full auto.
local minFireInterval = 0.03
local lastFireTime = {}

-- === BALLISTICS CONFIG ===
local MUZZLE_VELOCITY = 900 -- studs/sec, tune to taste
local GRAVITY = workspace.Gravity -- studs/sec^2, uses game gravity by default
local MAX_RANGE = 1000 -- studs
local SIM_STEP = 0.015 -- seconds per simulation step (smaller = more accurate, more expensive)
local MAX_STEPS = math.ceil((MAX_RANGE / MUZZLE_VELOCITY) / SIM_STEP) + 50

-- === PENETRATION CONFIG ===
local MAX_PENETRATIONS = 4 -- how many surfaces a bullet can punch through
local PENETRATION_DAMAGE_FALLOFF = 0.4 -- damage multiplier applied to remaining damage after each penetration
local MAX_PENETRATION_THICKNESS = 2 -- studs; parts thicker than this along ray direction stop the bullet
local NON_PENETRABLE_MATERIALS = {
	[Enum.Material.Rock] = true,
	[Enum.Material.Concrete] = true,
	[Enum.Material.Basalt] = true,
	[Enum.Material.Granite] = true,
	[Enum.Material.Marble] = true,
	[Enum.Material.Ice] = true,
	[Enum.Material.Glacier] = true,
	[Enum.Material.Foil] = false, -- explicitly penetrable example, kept for clarity
}


-- Single Beam Tracer Function (one beam from origin to final point)
local function makeSingleBeamTracer(origin, endPoint)
	local tracerPart = Instance.new("Part")
	tracerPart.Anchored = true
	tracerPart.CanCollide = false
	tracerPart.Transparency = 1
	tracerPart.Size = Vector3.new(0.1, 0.1, 0.1)
	tracerPart.CFrame = CFrame.new(origin)
	tracerPart.Parent = workspace

	local a0 = Instance.new("Attachment")
	a0.Parent = tracerPart

	local a1 = Instance.new("Attachment")
	a1.Parent = tracerPart
	a1.WorldPosition = endPoint

	local beamClone = beam:Clone()
	beamClone.Parent = tracerPart
	beamClone.Attachment0 = a0
	beamClone.Attachment1 = a1

	debris:AddItem(tracerPart, 0.08)
end

-- Multi-point tracer for ballistic arcs (draws segments along the path)
local function makeArcTracer(points)
	for i = 1, #points - 1 do
		local p0, p1 = points[i], points[i + 1]

		local tracerPart = Instance.new("Part")
		tracerPart.Anchored = true
		tracerPart.CanCollide = false
		tracerPart.Transparency = 1
		tracerPart.Size = Vector3.new(0.1, 0.1, 0.1)
		tracerPart.CFrame = CFrame.new(p0)
		tracerPart.Parent = workspace

		local a0 = Instance.new("Attachment")
		a0.Parent = tracerPart
		local a1 = Instance.new("Attachment")
		a1.Parent = tracerPart
		a1.WorldPosition = p1

		local beamClone = beam:Clone()
		beamClone.Parent = tracerPart
		beamClone.Attachment0 = a0
		beamClone.Attachment1 = a1

		debris:AddItem(tracerPart, 0.08)
	end
end

-- Shell Ejection Function
local function ejectShell()
	local shell = shellTemplate:Clone()
	shell.CFrame = gunpart.CFrame * CFrame.new(-.2, .3, -1.1)
	shell.Velocity = gunpart.CFrame.RightVector * -15
	shell.RotVelocity = Vector3.new(-45, -45, math.pi)
	shell.Parent = workspace
	shell.Script.Enabled = true
	shell.CanCollide = true
	debris:AddItem(shell, 25)
end

-- Dust Effect Function
local function createDustEffect(position, player)
	local dustPartClone = dustPartTemplate:Clone()
	dustPartClone.Position = position
	dustPartClone.Anchored = true
	dustPartClone.CanCollide = false
	dustPartClone.ParticleEmitter.Enabled = true
	dustPartClone.Parent = workspace

	local directionToPlayer = (player.Character.HumanoidRootPart.Position - position).unit
	dustPartClone.CFrame = CFrame.new(position, position + directionToPlayer)

	local dustEmitter = dustPartClone:FindFirstChildOfClass("ParticleEmitter")
	if dustEmitter then
		dustEmitter:Emit(50)
	end

	local dustSound = dustPartClone:FindFirstChild("DustSound")
	if dustSound and dustSound:IsA("Sound") then
		dustSound:Play()
	end

	debris:AddItem(dustPartClone, 1)
end

-- Bullet Hole Effect Function
local function createBulletHole(hitPart, position, normal)
	local bulletHoleClone = bulletHoleTemplate:Clone()
	bulletHoleClone.Parent = workspace
	bulletHoleClone.Anchored = false
	bulletHoleClone.Position = position
	bulletHoleClone.CFrame = CFrame.new(position, position + normal)

	local weld = Instance.new("WeldConstraint")
	weld.Parent = bulletHoleClone
	weld.Part0 = bulletHoleClone
	weld.Part1 = hitPart

	debris:AddItem(weld, 15)
	debris:AddItem(bulletHoleClone, 15)
end

-- Build a raycast filter that excludes accessory handles from all characters,
-- so hats/hair/back accessories don't block the shot or eat the limb-damage lookup.
local function buildRaycastFilter(shooter)
	local filterList = {shooter.Character}

	for _, plr in ipairs(game.Players:GetPlayers()) do
		local char = plr.Character
		if char then
			for _, acc in ipairs(char:GetChildren()) do
				if acc:IsA("Accessory") then
					local handle = acc:FindFirstChild("Handle")
					if handle then
						table.insert(filterList, handle)
					end
				end
			end
		end
	end

	return filterList
end

-- Determine whether a hit part can be penetrated, and how "thick" it is along the ray
local function getPenetrationInfo(part, rayDirUnit)
	if NON_PENETRABLE_MATERIALS[part.Material] then
		return false, 0
	end

	if part:FindFirstAncestorOfClass("Model") and part.Parent:FindFirstChildOfClass("Humanoid") then
		-- characters: treat as always "penetrable" (pass-through handled separately by damage falloff)
		return true, 1
	end

	-- Approximate thickness of the part along the ray direction using its size
	local localDir = part.CFrame:VectorToObjectSpace(rayDirUnit)
	local size = part.Size
	local thickness = math.abs(localDir.X) * size.X
		+ math.abs(localDir.Y) * size.Y
		+ math.abs(localDir.Z) * size.Z

	if thickness > MAX_PENETRATION_THICKNESS then
		return false, thickness
	end

	return true, thickness
end

-- Fire one ballistic ray segment, honoring gravity-affected velocity direction
local function castSegment(origin, velocity, filterList)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = filterList

	local dir = velocity * SIM_STEP
	return workspace:Raycast(origin, dir, rayParams), dir
end

-- Simulate the full ballistic trajectory with gravity drop and penetration
local function simulateShot(player, origin, initialDirection)
	local velocity = initialDirection.Unit * MUZZLE_VELOCITY
	local position = origin
	local filterList = buildRaycastFilter(player)
	local pathPoints = {position}
	local penetrationCount = 0
	local remainingDamageMult = 1

	local distanceTravelled = 0

	for step = 1, MAX_STEPS do
		-- apply gravity to vertical velocity component
		velocity = velocity + Vector3.new(0, -GRAVITY * SIM_STEP, 0)

		local result, moveVec = castSegment(position, velocity, filterList)

		if result then
			table.insert(pathPoints, result.Position)

			local hitInstance = result.Instance
			local hitChar = hitInstance:FindFirstAncestorOfClass("Model")
			local hum = hitChar and hitChar:FindFirstChild("Humanoid")

			if hum then
				local baseDamage = getDamageForPart(hitInstance)
				hum:TakeDamage(baseDamage * remainingDamageMult)
			end

			createDustEffect(result.Position, player)
			createBulletHole(hitInstance, result.Position, result.Normal)

			local canPenetrate, thickness = getPenetrationInfo(hitInstance, velocity.Unit)

			penetrationCount += 1
			if not canPenetrate or penetrationCount > MAX_PENETRATIONS then
				return pathPoints -- bullet stops here
			end

			-- reduce damage for anything hit after penetrating
			remainingDamageMult *= PENETRATION_DAMAGE_FALLOFF

			-- nudge the origin slightly past the exit point so the next ray doesn't
			-- immediately re-hit the same part, then continue the arc
			position = result.Position + velocity.Unit * (thickness + 0.05)

			-- temporarily add this part to the filter so we don't hit it again this shot
			table.insert(filterList, hitInstance)
		else
			position = position + moveVec
			table.insert(pathPoints, position)
			distanceTravelled += moveVec.Magnitude
			if distanceTravelled >= MAX_RANGE then
				break
			end
		end
	end

	return pathPoints
end

-- Shoot Function
local function onShoot(player, mousePosition, clientOrigin)
	if typeof(mousePosition) ~= "Vector3" then
		warn("Invalid mousePosition sent from client.")
		return
	end

	-- Server-side fire rate guard
	local now = os.clock()
	local last = lastFireTime[player]
	if last and (now - last) < minFireInterval then
		return
	end
	lastFireTime[player] = now

	if not player.Character then return end

	bangClose:Play()
	bang:Play()
	bangFar:Play()
	flash:Emit(1)
	flash2:Emit(1)
	flash3:Emit(1)
	flash4:Emit(1)
	ejectShell()

	-- Start the bullet where the shooter's barrel actually is on their screen. The server's
	-- barrel is moved by the server-side animations (and by lag), so it can sit somewhere
	-- slightly different. Accept the client's origin only if it is close to the server's.
	local origin = att0.WorldPosition
	if typeof(clientOrigin) == "Vector3" and (clientOrigin - origin).Magnitude <= 15 then
		origin = clientOrigin
	end
	local offset = mousePosition - origin
	if offset.Magnitude < 1e-3 then return end
	local direction = offset.Unit

	local pathPoints = simulateShot(player, origin, direction)
	makeSingleBeamTracer(origin, pathPoints[#pathPoints])
end

-- Clean up fire-rate tracking when players leave
game.Players.PlayerRemoving:Connect(function(player)
	lastFireTime[player] = nil
end)

-- Connect the Remote Event
re.OnServerEvent:Connect(onShoot)
    end
end)

