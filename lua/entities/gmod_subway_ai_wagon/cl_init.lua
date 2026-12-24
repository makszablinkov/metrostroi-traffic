--------------------------------------------------------------------------------
-- Lightweight AI Traffic Wagon Entity (Client Visuals, Driver, Sounds, VFX)
--------------------------------------------------------------------------------
include("shared.lua")

local function SafeCSModel(mdl)
    if not mdl or mdl == "" then return nil end
    if not file.Exists(mdl, "GAME") then return nil end
    local cs = ClientsideModel(mdl, RENDERGROUP_BOTH)
    if IsValid(cs) then
        cs:SetNoDraw(true)
        return cs
    end
    return nil
end

function ENT:Initialize()
    self:SetRenderBounds(Vector(-520, -100, -110), Vector(520, 100, 110))
    self.CSProps = {}
    self.DoorModels = {}
    self.DoorAnimL = 0
    self.DoorAnimR = 0
    self.NextSmokeTime = 0
    self.NextSparkTime = 0
    self.LastProfile = ""
    self.LastRole = -1
    self.MotorPatch = nil
    self.RollPatch = nil
end

function ENT:ClearVisuals()
    if self.CSProps then
        for _, ent in pairs(self.CSProps) do
            if IsValid(ent) then ent:Remove() end
        end
    end
    self.CSProps = {}
    self.DoorModels = {}
    if IsValid(self.DriverEnt) then
        self.DriverEnt:Remove()
        self.DriverEnt = nil
    end
end

function ENT:StopSounds()
    if self.MotorPatch then
        self.MotorPatch:Stop()
        self.MotorPatch = nil
    end
    if self.RollPatch then
        self.RollPatch:Stop()
        self.RollPatch = nil
    end
end

function ENT:OnRemove()
    self:ClearVisuals()
    self:StopSounds()
end

function ENT:BuildVisuals(profileKey, role)
    self:ClearVisuals()
    self.LastProfile = profileKey
    self.LastRole = role

    local prof = MetrostroiTraffic.Profiles[profileKey] or MetrostroiTraffic.Profiles.nomernoy
    local isHead = (role == 1 or role == 3)

    if profileKey == "chura" and file.Exists(prof.HeadModel, "GAME") then
        -- Chura 81-760E submodels (no broken cockpit.mdl)
        if isHead then
            self.CSProps.Cabin = SafeCSModel(prof.CabinModel)
            self.CSProps.CabLights = SafeCSModel(prof.CabLightsModel)
            self.CSProps.CabDoorL = SafeCSModel(prof.CabDoorL)
            self.CSProps.CabDoorR = SafeCSModel(prof.CabDoorR)
            self.CSProps.CabDoorS = SafeCSModel(prof.CabDoorS)
            self.CSProps.HeadOn = SafeCSModel(prof.HeadlightOnModel)
            self.CSProps.HeadRed = SafeCSModel(prof.HeadlightRedModel)
        end
        self.CSProps.Salon = SafeCSModel(prof.SalonModel)
        self.CSProps.SalonLights = SafeCSModel(prof.SalonLightModel)
        self.CSProps.Underwagon = SafeCSModel(prof.UnderwagonModel)

        -- 8 sliding doors (4 left, 4 right)
        if file.Exists(prof.DoorModel, "GAME") then
            for k = 1, 2 do
                local tbl = (k == 1) and self.LeftDoorPositions or self.RightDoorPositions
                for i = 1, 4 do
                    local pos = tbl[i]
                    local basePos = (k == 1) and (pos - tbl[1]) or (tbl[1] - Vector(-pos.x, pos.y, pos.z))
                    local baseAng = Angle(0, k == 1 and 0 or -180, 0)
                    local dmdl = SafeCSModel(prof.DoorModel)
                    if IsValid(dmdl) then
                        local idx = (k - 1) * 4 + i
                        self.CSProps["Door" .. idx] = dmdl
                        self.DoorModels[idx] = {
                            ent = dmdl,
                            side = (k == 1) and "L" or "R",
                            basePos = basePos,
                            baseAng = baseAng,
                        }
                    end
                end
            end
        end
    else
        -- Nomernoy 81-717/714 submodels
        if isHead then
            self.CSProps.Mask = SafeCSModel(prof.MaskModel)
            self.CSProps.HeadOn = SafeCSModel(prof.HeadlightOnModel)
            self.CSProps.HeadOn2 = SafeCSModel(prof.HeadlightOnModel2)
        end
    end

    -- Bogeys (front & rear)
    local bogeyMdl = file.Exists(prof.BogeyModel or "", "GAME") and prof.BogeyModel or prof.FallbackBogeyModel
    self.CSProps.FrontBogey = SafeCSModel(bogeyMdl)
    self.CSProps.RearBogey = SafeCSModel(bogeyMdl)

    -- Seated subway driver in lead cab
    if role == 1 and self:GetNW2Bool("HasDriver", true) then
        local dMdl = self:GetNW2String("DriverModel", "")
        if not file.Exists(dMdl, "GAME") then
            dMdl = MetrostroiTraffic.FallbackDriverModel
        end
        local drv = SafeCSModel(dMdl)
        if IsValid(drv) then
            local seq = drv:LookupSequence("sit_rollercoaster")
            if not seq or seq < 0 then seq = drv:LookupSequence("drive_jeep") end
            if not seq or seq < 0 then seq = drv:LookupSequence("idle_all_01") end
            if seq and seq >= 0 then
                drv:ResetSequence(seq)
                drv:SetCycle(0.5)
            end
            self.DriverEnt = drv
        end
    end
end

function ENT:Think()
    local profileKey = self:GetNW2String("ModelProfile", "chura")
    local role = self:GetNW2Int("CarRole", 2)

    if profileKey ~= self.LastProfile or role ~= self.LastRole then
        self:BuildVisuals(profileKey, role)
    end

    local dt = math.Clamp(FrameTime(), 0.001, 0.1)
    local targetL = self:GetNW2Bool("DoorsLeft", false) and 1 or 0
    local targetR = self:GetNW2Bool("DoorsRight", false) and 1 or 0
    self.DoorAnimL = math.Approach(self.DoorAnimL, targetL, dt * 1.15)
    self.DoorAnimR = math.Approach(self.DoorAnimR, targetR, dt * 1.15)

    local prof = MetrostroiTraffic.Profiles[profileKey] or MetrostroiTraffic.Profiles.nomernoy
    local ply = LocalPlayer()
    local distSqr = IsValid(ply) and ply:GetPos():DistToSqr(self:GetPos()) or 1e9

    -- Authentic gentle subway async inverter + rolling sound (no loud elektrichka pitch!)
    local speed = self:GetNW2Float("SpeedKMH", 0)
    if distSqr < 2200 * 2200 and speed > 1.5 and (role == 1 or role == 3) then
        -- Low-speed async inverter hum (fades out gently above 30 km/h like real 81-760E)
        if not self.MotorPatch and prof.MotorSound then
            self.MotorPatch = CreateSound(self, prof.MotorSound)
            if self.MotorPatch then
                self.MotorPatch:SetSoundLevel(74)
                self.MotorPatch:PlayEx(0.01, 85)
            end
        end
        if self.MotorPatch then
            local lowSpdFactor = math.Clamp(speed / 12, 0, 1) * (1 - math.Clamp((speed - 22) / 28, 0, 0.75))
            local vol = math.Clamp(lowSpdFactor * 0.28, 0.02, 0.28)
            local pitch = math.Clamp(82 + speed * 0.55, 82, 118)
            self.MotorPatch:ChangeVolume(vol, 0.12)
            self.MotorPatch:ChangePitch(pitch, 0.12)
        end

        -- Soft bogey rolling rumble
        if not self.RollPatch and prof.RollingSound then
            self.RollPatch = CreateSound(self, prof.RollingSound)
            if self.RollPatch then
                self.RollPatch:SetSoundLevel(76)
                self.RollPatch:PlayEx(0.01, 80)
            end
        end
        if self.RollPatch then
            local rVol = math.Clamp(speed / 70, 0.04, 0.36)
            local rPitch = math.Clamp(72 + speed * 0.75, 72, 125)
            self.RollPatch:ChangeVolume(rVol, 0.12)
            self.RollPatch:ChangePitch(rPitch, 0.12)
        end
    else
        if self.MotorPatch then
            self.MotorPatch:ChangeVolume(0, 0.25)
            if speed <= 0.5 or distSqr >= 2600 * 2600 then
                self.MotorPatch:Stop()
                self.MotorPatch = nil
            end
        end
        if self.RollPatch then
            self.RollPatch:ChangeVolume(0, 0.25)
            if speed <= 0.5 or distSqr >= 2600 * 2600 then
                self.RollPatch:Stop()
                self.RollPatch = nil
            end
        end
    end

    -- Soft interior salon illumination when player is nearby
    if distSqr < 1400 * 1400 then
        local sl = DynamicLight(self:EntIndex() + 8192)
        if sl then
            sl.pos = self:LocalToWorld(Vector(0, 0, 20))
            sl.r, sl.g, sl.b = 225, 232, 245
            sl.brightness = 1.1
            sl.Size = 320
            sl.Decay = 1200
            sl.DieTime = CurTime() + 0.12
        end
    end

    -- Dynamic headlight beam & hazard flash (only when reasonably close to player)
    local hlMode = self:GetNW2Int("HeadlightsMode", 0)
    if distSqr < 3200 * 3200 and (role == 1 or role == 3) and hlMode > 0 then
        local dlight = DynamicLight(self:EntIndex())
        if dlight then
            local blink = (math.floor(CurTime() * 3) % 2) == 0
            local lp = prof.HeadlightPos or Vector(480, 0, -20)
            dlight.pos = self:LocalToWorld(lp)
            if hlMode == 1 then
                dlight.r, dlight.g, dlight.b = 255, 248, 225
                dlight.brightness = 2.4
                dlight.Size = 480
            elseif hlMode == 2 then
                dlight.r, dlight.g, dlight.b = 255, 35, 25
                dlight.brightness = 1.2
                dlight.Size = 180
            elseif hlMode == 3 then
                if blink then
                    dlight.r, dlight.g, dlight.b = 255, 140, 20
                    dlight.brightness = 2.6
                    dlight.Size = 360
                else
                    dlight.r, dlight.g, dlight.b = 255, 30, 20
                    dlight.brightness = 0.8
                    dlight.Size = 160
                end
            end
            dlight.Decay = 1000
            dlight.DieTime = CurTime() + 0.12
        end
    end

    -- Smoke & sparks VFX during INCIDENT_SMOKE
    local incident = self:GetNW2Int("IncidentType", 0)
    if incident == MetrostroiTraffic.INCIDENT_SMOKE and distSqr < 3500 * 3500 then
        local now = CurTime()
        if now >= self.NextSmokeTime then
            self.NextSmokeTime = now + 0.14
            local emitter = ParticleEmitter(self:GetPos())
            if emitter then
                local sideY = (math.random() > 0.5) and 58 or -58
                local pos = self:LocalToWorld(Vector(math.random(-220, 220), sideY, -58))
                local p = emitter:Add("particle/smokesprites_000" .. math.random(1, 9), pos)
                if p then
                    p:SetVelocity(Vector(math.Rand(-25, 25), math.Rand(-25, 25), math.Rand(45, 95)))
                    p:SetDieTime(math.Rand(1.8, 3.0))
                    p:SetStartAlpha(170)
                    p:SetEndAlpha(0)
                    p:SetStartSize(18)
                    p:SetEndSize(75)
                    p:SetRoll(math.Rand(-2, 2))
                    p:SetColor(55, 55, 60)
                end
                emitter:Finish()
            end
        end
        if now >= self.NextSparkTime then
            self.NextSparkTime = now + math.Rand(0.35, 0.9)
            local ed = EffectData()
            ed:SetOrigin(self:LocalToWorld(Vector(math.random(-200, 200), (math.random() > 0.5) and 50 or -50, -64)))
            ed:SetMagnitude(2)
            ed:SetScale(1.5)
            ed:SetRadius(3)
            util.Effect("Sparks", ed)
        end
    end

    self:SetNextClientThink(CurTime() + 0.04)
    return true
end

function ENT:Draw()
    self:DrawModel()

    local profileKey = self:GetNW2String("ModelProfile", "chura")
    local role = self:GetNW2Int("CarRole", 2)
    local hlMode = self:GetNW2Int("HeadlightsMode", 0)
    local blink = (math.floor(CurTime() * 3) % 2) == 0
    local prof = MetrostroiTraffic.Profiles[profileKey] or MetrostroiTraffic.Profiles.nomernoy

    local origin = self:GetPos()
    local ang = self:GetAngles()

    local function DrawAttached(ent, lpos, lang)
        if not IsValid(ent) then return end
        local wpos, wang = LocalToWorld(lpos or vector_origin, lang or angle_zero, origin, ang)
        ent:SetPos(wpos)
        ent:SetAngles(wang)
        ent:SetupBones()
        ent:DrawModel()
    end

    -- Body submodels
    DrawAttached(self.CSProps.Cabin)
    DrawAttached(self.CSProps.CabLights)
    DrawAttached(self.CSProps.CabDoorL)
    DrawAttached(self.CSProps.CabDoorR)
    DrawAttached(self.CSProps.CabDoorS)
    DrawAttached(self.CSProps.Salon)
    DrawAttached(self.CSProps.SalonLights)
    DrawAttached(self.CSProps.Underwagon)
    DrawAttached(self.CSProps.Mask)

    -- Headlights / Taillights
    if role == 1 or role == 3 then
        if hlMode == 1 or (hlMode == 3 and blink) then
            DrawAttached(self.CSProps.HeadOn)
            DrawAttached(self.CSProps.HeadOn2)
        elseif hlMode == 2 or (hlMode == 3 and not blink) then
            DrawAttached(self.CSProps.HeadRed)
        end
    end

    -- Bogeys
    local bogeyZ = (profileKey == "chura") and -70 or -80
    DrawAttached(self.CSProps.FrontBogey, Vector(315, 0, bogeyZ), Angle(0, 180, 0))
    DrawAttached(self.CSProps.RearBogey, Vector(-315, 0, bogeyZ), Angle(0, 0, 0))

    -- Sliding doors (Chura: pose param 0 = open, 1 = closed -> invert!)
    for _, d in pairs(self.DoorModels) do
        if IsValid(d.ent) then
            local openFrac = (d.side == "L") and self.DoorAnimL or self.DoorAnimR
            d.ent:SetPoseParameter("position", 1 - openFrac)
            d.ent:InvalidateBoneCache()
            DrawAttached(d.ent, d.basePos, d.baseAng)
        end
    end

    -- Seated driver in lead cab
    if IsValid(self.DriverEnt) and role == 1 then
        DrawAttached(self.DriverEnt, prof.DriverPos or Vector(440, 10, -42), prof.DriverAng or Angle(0, 0, 0))
    end
end
