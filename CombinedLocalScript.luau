--========================================================
-- COMBINED LOCAL SCRIPT
-- Original LocalScripts are embedded as executable code.
--========================================================

local __tool = script.Parent

local function __findOriginal(id)
    for _, object in ipairs(__tool:GetDescendants()) do
        if object:GetAttribute("__F3XCombiner_ID") == id then
            return object
        end
    end

    return nil
end




--========================================================
-- SOURCE 1: Shoot
--========================================================



local function __combined_script_1()
    local script = __findOriginal("f345fa56-f2f3-4aab-8b01-abd4248ef1b4")

    if not script then
        warn("[CombinedLocalScript] Missing original: "Shoot"")
        return
    end

    -- Original LocalScript source follows.
-- CLIENT (LocalScript inside the gun Tool)



-- Animations are played by the SERVER script (CFrame lerps on joint C0), not AnimationTracks.



-- This script only tells the server what to play.




local gun = script.Parent



local re = gun:WaitForChild("RemoteEvent")



local animRelay = gun:WaitForChild("AnimRelay")




local UIS = game:GetService("UserInputService")



local Players = game:GetService("Players")



local RunService = game:GetService("RunService")




local player = Players.LocalPlayer



local mouse = player:GetMouse()



local camera = workspace.CurrentCamera



local setMagReloadEvent = gun:WaitForChild("MagStuffRemote")



local aimRelay = gun:WaitForChild("AimRelay")




local barrel = gun:FindFirstChild("Barrel")




-- Which way the barrel points, in the barrel part's own space.



local BARREL_DIR_LOCAL = Vector3.new(0, 0, 1)




local function barrelDirection()



        return barrel.CFrame:VectorToWorldSpace(BARREL_DIR_LOCAL).Unit



end




----------------------------------------------------



-- CROSSHAIR PART (client-only)



----------------------------------------------------



local CROSSHAIR_IMAGE = "rbxasset://textures/GunCursor.png"



local CROSSHAIR_MAX_DIST = 20



local CROSSHAIR_MIN_DIST = 3



local CROSSHAIR_SIZE = Vector3.new(1.5, 1.5, 0.05)



local CROSSHAIR_OFFSET = 0.05




local crosshair



local crosshairConn




local crosshairParams = RaycastParams.new()



crosshairParams.FilterType = Enum.RaycastFilterType.Exclude




local function updateCrosshair()



        if not crosshair or not barrel then return end




                local filter = {gun, camera, crosshair}



                if player.Character then table.insert(filter, player.Character) end



                        crosshairParams.FilterDescendantsInstances = filter




                        local origin = barrel.Position



                        local dir = barrelDirection()




                        local hit = workspace:Raycast(origin, dir * CROSSHAIR_MAX_DIST, crosshairParams)



                        local dist = hit and (hit.Position - origin).Magnitude or CROSSHAIR_MAX_DIST



                        dist = math.clamp(dist, CROSSHAIR_MIN_DIST, CROSSHAIR_MAX_DIST)




                        local pos = origin + dir * dist - dir * CROSSHAIR_OFFSET



                        crosshair.CFrame = CFrame.lookAt(pos, camera.CFrame.Position)



                end




                local function showCrosshair()



                        if crosshair then crosshair:Destroy() end



                                if crosshairConn then crosshairConn:Disconnect() end




                                        crosshair = Instance.new("Part")



                                        crosshair.Name = "ClientCrosshair"



                                        crosshair.Size = CROSSHAIR_SIZE



                                        crosshair.Anchored = true



                                        crosshair.CanCollide = false



                                        crosshair.CanQuery = false



                                        crosshair.CanTouch = false



                                        crosshair.CastShadow = false



                                        crosshair.Massless = true



                                        crosshair.Transparency = 1



                                        crosshair.Parent = camera




                                        local gui = Instance.new("SurfaceGui")



                                        gui.Face = Enum.NormalId.Front



                                        gui.AlwaysOnTop = true



                                        gui.LightInfluence = 0



                                        gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud



                                        gui.PixelsPerStud = 100



                                        gui.Parent = crosshair




                                        local img = Instance.new("ImageLabel")



                                        img.BackgroundTransparency = 1



                                        img.Size = UDim2.fromScale(1, 1)



                                        img.Image = CROSSHAIR_IMAGE



                                        img.Parent = gui




                                        updateCrosshair()



                                        crosshairConn = RunService.RenderStepped:Connect(updateCrosshair)



                                end




                                local function hideCrosshair()



                                        if crosshairConn then



                                                crosshairConn:Disconnect()



                                                crosshairConn = nil



                                        end



                                        if crosshair then



                                                crosshair:Destroy()



                                                crosshair = nil



                                        end



                                end




                                ----------------------------------------------------



                                -- ANIMATIONS (loaded by the server script at runtime)



                                ----------------------------------------------------



                                local animNames = {



                                Kick1 = "Kickback1", Kick2 = "Kickback2", Kick3 = "Kickback3",



                                Idle = "Idle", Reload = "Reload", Equip = "Equip", Sprint = "Sprint", Bolt = "Bolt",



                                AimIdle = "AimIdle", AimShoot1 = "AimShoot1", AimShoot2 = "AimShoot2", AimShoot3 = "AimShoot3",



                                Jam = "Jam", Unjam = "Unjam", BoltIdle = "BoltIdle",



                                }




                                -- One-shot animations are ALWAYS re-sent to the server, even if the client thinks they are playing



                                local ONE_SHOT = {



                                Reload = true, Bolt = true, Equip = true, Unjam = true, Jam = true,



                                Kickback1 = true, Kickback2 = true, Kickback3 = true,



                                AimShoot1 = true, AimShoot2 = true, AimShoot3 = true,



                                }




                                do



                                        local waited = 0



                                        while not gun:GetAttribute("AnimsReady") and waited < 10 do



                                                waited += task.wait(0.1)



                                        end



                                end




                                local function animLength(name)



                                        local safe = name:gsub("[^%w_]", "_")



                                        return gun:GetAttribute("AnimLen_" .. safe)



                                end




                                local missing = {}



                                for _, name in pairs(animNames) do



                                        if not animLength(name) then



                                                table.insert(missing, name)



                                        end



                                end



                                if #missing > 0 then



                                        warn("[Gun] No animation defined for: " .. table.concat(missing, ", "))



                                end




                                local function makeTrack(key)



                                        local name = animNames[key]



                                        local length = animLength(name)



                                        if not length then return nil end



                                                return {Name = name, Length = length, IsPlaying = false}



                                        end




                                        local tracks = {}




                                        local shootAnimIndex = 1



                                        local aimShootIndex = 1




                                        -- Sounds



                                        local sounds = gun:WaitForChild("Handle")



                                        local equipSound = sounds:WaitForChild("Equip")



                                        local emptyClickSound = sounds:WaitForChild("Click")



                                        local fireModeSound = sounds:WaitForChild("FireMode")



                                        local magOutSound = sounds:WaitForChild("MagOutSound")



                                        local magInSound = sounds:WaitForChild("MagInSound")



                                        local boltSound1 = sounds:WaitForChild("BoltSound1")



                                        local boltSound2 = sounds:WaitForChild("BoltSound2")




                                        -- States



                                        local canShoot = true



                                        local coolDown = 0.07



                                        local ammo = 45



                                        local maxAmmo = 45



                                        local isReloading = false



                                        local isSprinting = false



                                        local actionBusy = false -- true during equip / reload / bolt / unjam



                                        local isFullAuto = false



                                        local firing = false



                                        local hasPlayedClick = false



                                        local awaitingBolt = false



                                        local isAiming = false



                                        local equipped = false



                                        local RUN_SPEED_THRESHOLD = 16



                                        local AIM_SEND_INTERVAL = 0.05



                                        local lastSentState, lastSentAt = nil, 0



                                        local stateConn



                                        local equipToken = 0




                                        -- Jam



                                        local isJammed = false



                                        local jamChance = 0.0052




                                        -- Input connections



                                        local fireDownConn



                                        local fireUpConn



                                        local inputBeganConn



                                        local inputEndedConn




                                        ----------------------------------------------------



                                        -- HELPERS



                                        ----------------------------------------------------



                                        local function loadTracks()



                                                tracks = {}



                                                for key in pairs(animNames) do



                                                        tracks[key] = makeTrack(key)



                                                end



                                        end




                                        local function stopAllAnimations()



                                                for _, track in pairs(tracks) do



                                                        track.IsPlaying = false



                                                end



                                                animRelay:FireServer("", "StopAll")



                                        end




                                        local function safePlay(track)



                                                if not (equipped and track) then return end



                                                        if ONE_SHOT[track.Name] or not track.IsPlaying then



                                                                track.IsPlaying = true



                                                                animRelay:FireServer(track.Name, "Play")



                                                        end



                                                end




                                                local function currentIdleTrack()



                                                        if isSprinting then



                                                                return tracks.Sprint



                                                                elseif awaitingBolt then



                                                                        return tracks.BoltIdle or tracks.Idle -- empty / bolt not pulled yet



                                                                        elseif isAiming then



                                                                                return tracks.AimIdle



                                                                                else



                                                                                return tracks.Idle



                                                                        end



                                                                end




                                                                ----------------------------------------------------



                                                                -- RELOAD (always releases its lock, keeps a pending bolt)



                                                                ----------------------------------------------------



                                                                local function reload()



                                                                        if not equipped or isReloading or isJammed or actionBusy then return end



                                                                                isReloading = true



                                                                                actionBusy = true



                                                                                stopAllAnimations()



                                                                                setMagReloadEvent:FireServer(true)




                                                                                local wasEmpty = ammo == 0



                                                                                local reloadLength = (tracks.Reload and tracks.Reload.Length) or 1.1



                                                                                local myToken = equipToken



                                                                                safePlay(tracks.Reload)



                                                                                magOutSound:Play()



                                                                                task.wait(reloadLength * 0.55)



                                                                                if equipToken == myToken then



                                                                                        magInSound:Play()



                                                                                        task.wait(reloadLength * 0.45)



                                                                                end




                                                                                -- always release the lock, even if unequipped mid-reload



                                                                                isReloading = false



                                                                                actionBusy = false



                                                                                setMagReloadEvent:FireServer(false)



                                                                                if not equipped or equipToken ~= myToken then return end




                                                                                        ammo = maxAmmo



                                                                                        awaitingBolt = awaitingBolt or wasEmpty



                                                                                        safePlay(currentIdleTrack())



                                                                                end




                                                                                ----------------------------------------------------



                                                                                -- SHOOT



                                                                                ----------------------------------------------------



                                                                                local function onActivated()



                                                                                        -- bolt not pulled yet: the gun can't fire until you reload (if empty) and then bolt (F)



                                                                                                if equipped and awaitingBolt and not isReloading and not actionBusy then



                                                                                                        if not hasPlayedClick then



                                                                                                                emptyClickSound:Play()



                                                                                                                hasPlayedClick = true



                                                                                                        end



                                                                                                        return



                                                                                                end



                                                                                                if not equipped or not canShoot or ammo <= 0 or isReloading or awaitingBolt or isJammed or isSprinting or actionBusy then return end




                                                                                                        local muzzleCF = barrel and barrel.CFrame



                                                                                                        local origin = muzzleCF and muzzleCF.Position



                                                                                                        local baseDir = muzzleCF and muzzleCF:VectorToWorldSpace(BARREL_DIR_LOCAL).Unit




                                                                                                        if math.random() < jamChance then



                                                                                                                isJammed = true



                                                                                                                canShoot = false



                                                                                                                stopAllAnimations()



                                                                                                                safePlay(tracks.Jam)



                                                                                                                emptyClickSound:Play()



                                                                                                                return



                                                                                                        end




                                                                                                        canShoot = false




                                                                                                        if origin and baseDir then



                                                                                                                local spreadAngle = 0.12



                                                                                                                local spreadX = math.rad((math.random() - 0.5) * spreadAngle)



                                                                                                                local spreadY = math.rad((math.random() - 0.5) * spreadAngle)



                                                                                                                local lookCFrame = CFrame.lookAt(origin, origin + baseDir)



                                                                                                                local shotDir = (lookCFrame * CFrame.Angles(spreadY, spreadX, 0)).LookVector




                                                                                                                re:FireServer(origin + shotDir * 1000, origin)



                                                                                                        end




                                                                                                        stopAllAnimations()



                                                                                                        local shootTrack



                                                                                                        if isAiming then



                                                                                                                shootTrack = ({tracks.AimShoot1, tracks.AimShoot2, tracks.AimShoot3})[aimShootIndex]



                                                                                                                aimShootIndex = aimShootIndex % 3 + 1



                                                                                                                else



                                                                                                                shootTrack = ({tracks.Kick1, tracks.Kick2, tracks.Kick3})[shootAnimIndex]



                                                                                                                shootAnimIndex = shootAnimIndex % 3 + 1



                                                                                                        end



                                                                                                        safePlay(shootTrack)




                                                                                                        ammo -= 1



                                                                                                        if ammo <= 0 then



                                                                                                                ammo = 0



                                                                                                                awaitingBolt = true -- last round fired: go to BoltIdle until the bolt is pulled



                                                                                                        end



                                                                                                        task.wait(coolDown)



                                                                                                        if not equipped then return end



                                                                                                                canShoot = true



                                                                                                                -- don't cut a reload/bolt that was started during the cooldown



                                                                                                                if not actionBusy and not isReloading then



                                                                                                                        safePlay(currentIdleTrack())



                                                                                                                end



                                                                                                        end




                                                                                                        ----------------------------------------------------



                                                                                                        -- MOVE STATE + AIM



                                                                                                        ----------------------------------------------------



                                                                                                        local function updateState()



                                                                                                                if not equipped then return end



                                                                                                                        local char = player.Character



                                                                                                                        local hum = char and char:FindFirstChildOfClass("Humanoid")



                                                                                                                        if not hum then return end




                                                                                                                                local moveState



                                                                                                                                if hum.MoveDirection.Magnitude < 0.1 then



                                                                                                                                        moveState = "idle"



                                                                                                                                        elseif hum.WalkSpeed <= RUN_SPEED_THRESHOLD then



                                                                                                                                                moveState = "walk"



                                                                                                                                                else



                                                                                                                                                moveState = "run"



                                                                                                                                        end




                                                                                                                                        local sprintingNow = (moveState == "run")



                                                                                                                                        if sprintingNow ~= isSprinting then



                                                                                                                                                isSprinting = sprintingNow



                                                                                                                                                if not actionBusy and not isReloading and canShoot and not isJammed then



                                                                                                                                                        stopAllAnimations()



                                                                                                                                                        safePlay(currentIdleTrack())



                                                                                                                                                end



                                                                                                                                        end




                                                                                                                                        local stateName



                                                                                                                                        if isSprinting then



                                                                                                                                                stateName = "sprint"



                                                                                                                                                elseif isAiming then



                                                                                                                                                        stateName = "ads"



                                                                                                                                                        else



                                                                                                                                                        stateName = moveState



                                                                                                                                                end




                                                                                                                                                local now = os.clock()



                                                                                                                                                if stateName ~= lastSentState or now - lastSentAt >= AIM_SEND_INTERVAL then



                                                                                                                                                        lastSentState = stateName



                                                                                                                                                        lastSentAt = now



                                                                                                                                                        local ray = camera:ScreenPointToRay(mouse.X, mouse.Y)



                                                                                                                                                        local pitch = math.asin(math.clamp(ray.Direction.Y, -1, 1))



                                                                                                                                                        aimRelay:FireServer(pitch, stateName)



                                                                                                                                                end



                                                                                                                                        end




                                                                                                                                        ----------------------------------------------------



                                                                                                                                        -- EQUIP



                                                                                                                                        ----------------------------------------------------



                                                                                                                                        local function onEquipped()



                                                                                                                                                equipped = true



                                                                                                                                                equipToken += 1



                                                                                                                                                local myToken = equipToken




                                                                                                                                                local char = player.Character or player.CharacterAdded:Wait()



                                                                                                                                                char:WaitForChild("Humanoid")



                                                                                                                                                if equipToken ~= myToken then return end




                                                                                                                                                        -- clean slate every equip, so nothing stays locked from a previous hold



                                                                                                                                                        isReloading = false



                                                                                                                                                        isJammed = false



                                                                                                                                                        awaitingBolt = awaitingBolt -- a pending bolt survives holstering



                                                                                                                                                        canShoot = true




                                                                                                                                                        loadTracks()



                                                                                                                                                        showCrosshair()



                                                                                                                                                        UIS.MouseIconEnabled = false




                                                                                                                                                        if stateConn then stateConn:Disconnect() end



                                                                                                                                                                lastSentState = nil



                                                                                                                                                                stateConn = RunService.RenderStepped:Connect(updateState)



                                                                                                                                                                updateCrosshair()



                                                                                                                                                                actionBusy = true



                                                                                                                                                                stopAllAnimations()



                                                                                                                                                                equipSound:Play()



                                                                                                                                                                safePlay(tracks.Equip)



                                                                                                                                                                task.wait(tracks.Equip and tracks.Equip.Length or 0)



                                                                                                                                                                if not equipped or equipToken ~= myToken then return end



                                                                                                                                                                        actionBusy = false



                                                                                                                                                                        safePlay(currentIdleTrack())




                                                                                                                                                                        ------------------------------------------------



                                                                                                                                                                        -- FIRE INPUT



                                                                                                                                                                        ------------------------------------------------



                                                                                                                                                                        fireDownConn = mouse.Button1Down:Connect(function()



                                                                                                                                                                                if not equipped then return end



                                                                                                                                                                                        firing = true




                                                                                                                                                                                        if isFullAuto then



                                                                                                                                                                                                task.spawn(function()



                                                                                                                                                                                                        while firing and equipped do



                                                                                                                                                                                                                if ammo > 0 then



                                                                                                                                                                                                                        onActivated()



                                                                                                                                                                                                                        elseif not hasPlayedClick then



                                                                                                                                                                                                                                emptyClickSound:Play()



                                                                                                                                                                                                                                hasPlayedClick = true



                                                                                                                                                                                                                        end



                                                                                                                                                                                                                        task.wait(coolDown)



                                                                                                                                                                                                                end



                                                                                                                                                                                                                end)



                                                                                                                                                                                                                else



                                                                                                                                                                                                                if ammo > 0 then



                                                                                                                                                                                                                        onActivated()



                                                                                                                                                                                                                        else



                                                                                                                                                                                                                        emptyClickSound:Play()



                                                                                                                                                                                                                end



                                                                                                                                                                                                        end



                                                                                                                                                                                                        end)




                                                                                                                                                                                                        fireUpConn = mouse.Button1Up:Connect(function()



                                                                                                                                                                                                                firing = false



                                                                                                                                                                                                                hasPlayedClick = false



                                                                                                                                                                                                                end)




                                                                                                                                                                                                                ------------------------------------------------



                                                                                                                                                                                                                -- INPUT



                                                                                                                                                                                                                ------------------------------------------------



                                                                                                                                                                                                                inputBeganConn = UIS.InputBegan:Connect(function(input, gp)



                                                                                                                                                                                                                        if gp or not equipped then return end




                                                                                                                                                                                                                                if input.KeyCode == Enum.KeyCode.R then



                                                                                                                                                                                                                                        reload()




                                                                                                                                                                                                                                        elseif input.KeyCode == Enum.KeyCode.G then



                                                                                                                                                                                                                                                isFullAuto = not isFullAuto



                                                                                                                                                                                                                                                fireModeSound:Play()




                                                                                                                                                                                                                                                elseif input.KeyCode == Enum.KeyCode.F then



                                                                                                                                                                                                                                                        if isJammed and not actionBusy then



                                                                                                                                                                                                                                                                isJammed = false



                                                                                                                                                                                                                                                                actionBusy = true



                                                                                                                                                                                                                                                                stopAllAnimations()



                                                                                                                                                                                                                                                                safePlay(tracks.Unjam)



                                                                                                                                                                                                                                                                boltSound1:Play()



                                                                                                                                                                                                                                                                task.wait(tracks.Unjam and tracks.Unjam.Length or 0)



                                                                                                                                                                                                                                                                actionBusy = false



                                                                                                                                                                                                                                                                if equipped then



                                                                                                                                                                                                                                                                        canShoot = true



                                                                                                                                                                                                                                                                        safePlay(currentIdleTrack())



                                                                                                                                                                                                                                                                end




                                                                                                                                                                                                                                                                elseif awaitingBolt and ammo > 0 and not actionBusy and not isReloading then



                                                                                                                                                                                                                                                                        awaitingBolt = false



                                                                                                                                                                                                                                                                        actionBusy = true



                                                                                                                                                                                                                                                                        stopAllAnimations()



                                                                                                                                                                                                                                                                        safePlay(tracks.Bolt)




                                                                                                                                                                                                                                                                        local d = tracks.Bolt and tracks.Bolt.Length or 0



                                                                                                                                                                                                                                                                        task.delay(d / 3, function()



                                                                                                                                                                                                                                                                                if equipped then



                                                                                                                                                                                                                                                                                        boltSound2:Play()



                                                                                                                                                                                                                                                                                        task.delay(0.4, function()



                                                                                                                                                                                                                                                                                                if equipped then



                                                                                                                                                                                                                                                                                                        boltSound2:Play()



                                                                                                                                                                                                                                                                                                end



                                                                                                                                                                                                                                                                                                end)



                                                                                                                                                                                                                                                                                        end



                                                                                                                                                                                                                                                                                        end)




                                                                                                                                                                                                                                                                                        task.wait(d)



                                                                                                                                                                                                                                                                                        actionBusy = false



                                                                                                                                                                                                                                                                                        if equipped then



                                                                                                                                                                                                                                                                                                safePlay(currentIdleTrack())



                                                                                                                                                                                                                                                                                        end



                                                                                                                                                                                                                                                                                end




                                                                                                                                                                                                                                                                                elseif input.UserInputType == Enum.UserInputType.MouseButton2 then



                                                                                                                                                                                                                                                                                        isAiming = true



                                                                                                                                                                                                                                                                                        if not isSprinting and not isReloading and not actionBusy then



                                                                                                                                                                                                                                                                                                stopAllAnimations()



                                                                                                                                                                                                                                                                                                safePlay(currentIdleTrack())



                                                                                                                                                                                                                                                                                        end



                                                                                                                                                                                                                                                                                end



                                                                                                                                                                                                                                                                                end)




                                                                                                                                                                                                                                                                                inputEndedConn = UIS.InputEnded:Connect(function(input)



                                                                                                                                                                                                                                                                                        if not equipped then return end



                                                                                                                                                                                                                                                                                                if input.UserInputType == Enum.UserInputType.MouseButton2 then



                                                                                                                                                                                                                                                                                                        isAiming = false



                                                                                                                                                                                                                                                                                                        if not isSprinting and not isReloading and not actionBusy then



                                                                                                                                                                                                                                                                                                                stopAllAnimations()



                                                                                                                                                                                                                                                                                                                safePlay(currentIdleTrack())



                                                                                                                                                                                                                                                                                                        end



                                                                                                                                                                                                                                                                                                end



                                                                                                                                                                                                                                                                                                end)



                                                                                                                                                                                                                                                                                        end




                                                                                                                                                                                                                                                                                        ----------------------------------------------------



                                                                                                                                                                                                                                                                                        -- UNEQUIP



                                                                                                                                                                                                                                                                                        ----------------------------------------------------



                                                                                                                                                                                                                                                                                        gun.Equipped:Connect(onEquipped)




                                                                                                                                                                                                                                                                                        gun.Destroying:Connect(function()



                                                                                                                                                                                                                                                                                                UIS.MouseIconEnabled = true



                                                                                                                                                                                                                                                                                                end)




                                                                                                                                                                                                                                                                                                gun.Unequipped:Connect(function()



                                                                                                                                                                                                                                                                                                        equipped = false



                                                                                                                                                                                                                                                                                                        equipToken += 1



                                                                                                                                                                                                                                                                                                        isSprinting = false



                                                                                                                                                                                                                                                                                                        actionBusy = false



                                                                                                                                                                                                                                                                                                        isReloading = false



                                                                                                                                                                                                                                                                                                        if stateConn then



                                                                                                                                                                                                                                                                                                                stateConn:Disconnect()



                                                                                                                                                                                                                                                                                                                stateConn = nil



                                                                                                                                                                                                                                                                                                        end



                                                                                                                                                                                                                                                                                                        firing = false



                                                                                                                                                                                                                                                                                                        isAiming = false



                                                                                                                                                                                                                                                                                                        isJammed = false



                                                                                                                                                                                                                                                                                                        canShoot = true




                                                                                                                                                                                                                                                                                                        for _, conn in ipairs({fireDownConn, fireUpConn, inputBeganConn, inputEndedConn}) do



                                                                                                                                                                                                                                                                                                                if conn then conn:Disconnect() end



                                                                                                                                                                                                                                                                                                                end



                                                                                                                                                                                                                                                                                                                fireDownConn, fireUpConn, inputBeganConn, inputEndedConn = nil, nil, nil, nil




                                                                                                                                                                                                                                                                                                                hideCrosshair()



                                                                                                                                                                                                                                                                                                                UIS.MouseIconEnabled = true



                                                                                                                                                                                                                                                                                                                stopAllAnimations()



                                                                                                                                                                                                                                                                                                                end)




end

task.spawn(__combined_script_1)




--========================================================
-- SOURCE 2: LocalScript
--========================================================



local function __combined_script_2()
    local script = __findOriginal("ed599f99-b3d5-4406-8739-074acbd20a85")

    if not script then
        warn("[CombinedLocalScript] Missing original: "LocalScript"")
        return
    end

    -- Original LocalScript source follows.

-- ONE WORKING LOCAL SCRIPT COMBINER
-- Designed to support the supplied F3X synchronization script.
-- Original source is inserted directly into separate function scopes.
-- No loadstring required.

local Selection = game:GetService("Selection")
local HttpService = game:GetService("HttpService")

local tool

for _, object in ipairs(Selection:Get()) do
	if object:IsA("Tool") then
		tool = object
		break
	end
end

if not tool then
	warn("Select your Tool first.")
	return
end

local OUTPUT_NAME = "CombinedLocalScript"
local ID_ATTRIBUTE = "__F3XCombiner_ID"
local DISABLED_ATTRIBUTE = "__F3XCombiner_WasDisabled"
local GENERATED_ATTRIBUTE = "__F3XCombiner_Generated"

-- Remove previously generated combined script.
local old = tool:FindFirstChild(OUTPUT_NAME)

if old and old:GetAttribute(GENERATED_ATTRIBUTE) then
	old:Destroy()
end

-- Restore source scripts if this converter was previously run.
for _, object in ipairs(tool:GetDescendants()) do
	if object:IsA("LocalScript")
		and object:GetAttribute(ID_ATTRIBUTE) then

		local previous = object:GetAttribute(DISABLED_ATTRIBUTE)

		if previous ~= nil then
			object.Disabled = previous
		end

		object:SetAttribute(ID_ATTRIBUTE, nil)
		object:SetAttribute(DISABLED_ATTRIBUTE, nil)
	end
end

local sources = {}

-- Collect enabled LocalScripts only.
for _, object in ipairs(tool:GetDescendants()) do
	if object:IsA("LocalScript")
		and not object:GetAttribute(GENERATED_ATTRIBUTE)
		and not object.Disabled then

		local success, source = pcall(function()
			return object.Source
		end)

		if not success then
			warn("Cannot read script:", object:GetFullName())
			continue
		end

		if source == "" then
			continue
		end

		local id = HttpService:GenerateGUID(false)

		object:SetAttribute(ID_ATTRIBUTE, id)
		object:SetAttribute(DISABLED_ATTRIBUTE, false)

		table.insert(sources, {
			name = object.Name,
			id = id,
			source = source,
			original = object
		})

		-- Keep the original as a reference, but stop it running.
		object.Disabled = true
	end
end

if #sources == 0 then
	warn("No enabled LocalScripts found inside the Tool.")
	return
end

local output = {}

table.insert(output, [[
--========================================================
-- COMBINED LOCAL SCRIPT
-- Original LocalScripts are embedded as executable code.
--========================================================

local __tool = script.Parent

local function __findOriginal(id)
    for _, object in ipairs(__tool:GetDescendants()) do
        if object:GetAttribute("__F3XCombiner_ID") == id then
            return object
        end
    end

    return nil
end

]])

for index, entry in ipairs(sources) do
	table.insert(output, "\n")
	table.insert(output, "--========================================================")
	table.insert(output, "-- SOURCE " .. index .. ": " .. entry.name)
	table.insert(output, "--========================================================")
	table.insert(output, "\n")

	-- IMPORTANT:
	-- Source is inserted directly into a function.
	-- This preserves local variables and allows top-level returns.
	local block = [[

local function __combined_script_INDEX()
    local script = __findOriginal(ORIGINAL_ID)

    if not script then
        warn("[CombinedLocalScript] Missing original: ORIGINAL_NAME")
        return
    end

    -- Original LocalScript source follows.
ORIGINAL_SOURCE

end

task.spawn(__combined_script_INDEX)

]]

	block = block:gsub(
		"INDEX",
		tostring(index)
	)

	block = block:gsub(
		"ORIGINAL_ID",
		function()
			return string.format("%q", entry.id)
		end
	)

	block = block:gsub(
		"ORIGINAL_NAME",
		function()
			return string.format("%q", entry.name)
		end
	)

	-- Insert raw Luau source, not a quoted string.
	block = block:gsub(
		"ORIGINAL_SOURCE",
		function()
			return entry.source
		end
	)

	table.insert(output, block)
end

local combinedSource = table.concat(output, "\n")

-- Keep generated Source comfortably below the Studio limit.
if #combinedSource >= 190000 then
	warn(
		"Combined output is too large for one LocalScript: "
			.. #combinedSource .. " characters."
	)

	-- Restore original scripts since conversion cannot finish.
	for _, entry in ipairs(sources) do
		entry.original.Disabled = false
		entry.original:SetAttribute(ID_ATTRIBUTE, nil)
		entry.original:SetAttribute(DISABLED_ATTRIBUTE, nil)
	end

	return
end

-- Create the single combined LocalScript.
local combined = Instance.new("LocalScript")
combined.Name = OUTPUT_NAME
combined.Source = combinedSource
combined:SetAttribute(GENERATED_ATTRIBUTE, true)
combined.Parent = tool

print("============================================")
print("F3X SCRIPT COMBINATION COMPLETE")
print("Tool: " .. tool.Name)
print("LocalScripts combined: " .. #sources)
print("Output: " .. combined:GetFullName())
print("Characters: " .. #combinedSource)
print("============================================")


end

task.spawn(__combined_script_2)

