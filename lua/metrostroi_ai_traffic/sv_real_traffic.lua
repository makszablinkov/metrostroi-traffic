--------------------------------------------------------------------------------
-- Metrostroi AI Traffic - Real Physical Train Spawner & AI Driver
-- Spawns 100% genuine physical Metrostroi trains (81-765e Chura / 81-717 MVM)
-- coupled with real couplers, rerailed on real rails, driven smoothly via real
-- bogey physics (MotorPower & BrakeCylinderPressure), with real doors, lights,
-- seated driver, passengers, signaling/ARS, interval clocks, and incidents.
--------------------------------------------------------------------------------
if not SERVER then return end

MetrostroiTraffic = MetrostroiTraffic or {}
local MT = MetrostroiTraffic

MT.RealTrains = MT.RealTrains or {}

local function IsClassAvailable(cls)
    return scripted_ents.GetStored(cls) ~= nil
end

local function ResolveKindFromClass(cls)
    if cls == "gmod_subway_81-765e" then return "chura" end
    if string.find(cls, "81%-717", 1, false) then return "nomernoy" end
    return "generic"
end

local function PickRealTrainClasses(pref)
    pref = string.lower(string.Trim(pref or "nomernoy"))
    local hasChura = IsClassAvailable("gmod_subway_81-765e") and IsClassAvailable("gmod_subway_81-766e")
    local has717 = IsClassAvailable("gmod_subway_81-717_mvm") and IsClassAvailable("gmod_subway_81-714_mvm")

    -- Built-in presets
    if pref == "nomernoy" and has717 then
        return "nomernoy", "gmod_subway_81-717_mvm", "gmod_subway_81-714_mvm", "81-717/714 «Номерной»", nil
    elseif pref == "chura" and hasChura then
        return "chura", "gmod_subway_81-765e", "gmod_subway_81-766e", "81-760Э «Чура»", nil
    elseif pref == "mix" and hasChura and has717 then
        if math.random() > 0.45 then
            return "chura", "gmod_subway_81-765e", "gmod_subway_81-766e", "81-760Э «Чура»", nil
        else
            return "nomernoy", "gmod_subway_81-717_mvm", "gmod_subway_81-714_mvm", "81-717/714 «Номерной»", nil
        end
    end

    -- Dynamic lookup across ALL installed Metrostroi trains (random, exact class, or substring!)
    local installed = MT.GetInstalledTrains and MT.GetInstalledTrains() or {}
    local picked = nil
    if pref == "random" and #installed > 0 then
        picked = installed[math.random(1, #installed)]
    else
        for _, info in ipairs(installed) do
            if string.lower(info.class) == pref then
                picked = info
                break
            end
        end
        if not picked then
            for _, info in ipairs(installed) do
                if string.find(string.lower(info.class), pref, 1, true)
                    or string.find(string.lower(info.name), pref, 1, true) then
                    picked = info
                    break
                end
            end
        end
    end

    if picked then
        local stored = scripted_ents.GetStored(picked.class)
        local t = stored and stored.t
        local sp = t and t.Spawner
        local interim = (sp and sp.interim and IsClassAvailable(sp.interim)) and sp.interim or picked.class
        local sfunc = (sp and isfunction(sp.spawnfunc)) and sp.spawnfunc or nil
        return ResolveKindFromClass(picked.class), picked.class, interim, picked.name, sfunc
    end

    -- Safe fallback if requested preset is missing on this server
    if has717 then
        return "nomernoy", "gmod_subway_81-717_mvm", "gmod_subway_81-714_mvm", "81-717/714 «Номерной»", nil
    elseif hasChura then
        return "chura", "gmod_subway_81-765e", "gmod_subway_81-766e", "81-760Э «Чура»", nil
    elseif #installed > 0 then
        local fb = installed[1]
        local sp = scripted_ents.GetStored(fb.class).t.Spawner
        local interim = (sp and sp.interim and IsClassAvailable(sp.interim)) and sp.interim or fb.class
        return ResolveKindFromClass(fb.class), fb.class, interim, fb.name, (sp and isfunction(sp.spawnfunc)) and sp.spawnfunc or nil
    end
    return nil
end

local function HasSkinOption(cls, field, wantId)
    if not wantId or wantId == "" then return false end
    if not MT.GetTrainSkinOptions then return true end
    local opts = MT.GetTrainSkinOptions(cls, field)
    if not opts or #opts == 0 then return false end
    for _, o in ipairs(opts) do
        if o.id == wantId or o.label == wantId then return true end
    end
    return false
end

local function ApplyConfiguredSkins(ent)
    if not IsValid(ent) or not MT.ConVars then return end
    local cls = ent:GetClass()
    local tex = MT.ConVars.SkinTrain and string.Trim(MT.ConVars.SkinTrain:GetString()) or ""
    local passTex = MT.ConVars.SkinPass and string.Trim(MT.ConVars.SkinPass:GetString()) or ""
    local cabTex = MT.ConVars.SkinCab and string.Trim(MT.ConVars.SkinCab:GetString()) or ""
    local changed = false
    if tex ~= "" and HasSkinOption(cls, "Texture", tex) then
        ent:SetNW2String("Texture", tex)
        changed = true
    end
    if passTex ~= "" and HasSkinOption(cls, "PassTexture", passTex) then
        ent:SetNW2String("PassTexture", passTex)
        changed = true
    end
    if cabTex ~= "" and HasSkinOption(cls, "CabTexture", cabTex) then
        ent:SetNW2String("CabTexture", cabTex)
        changed = true
    end
    if changed and ent.TrainSpawnerUpdate then
        pcall(function() ent:TrainSpawnerUpdate() end)
    end
end

--------------------------------------------------------------------------------
-- Power Up Lights, Battery & Seated Driver on Real Train
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Boot Real Train Electric Systems (Battery, KRO, Lights, Saloon, Doors, Driver)
--------------------------------------------------------------------------------
local function SetupRealTrainSystems(train)
    local head = train.wagons[1]
    local tail = train.wagons[#train.wagons]

    for idx, w in ipairs(train.wagons) do
        if not IsValid(w) then continue end
        w.IsAITraffic = true
        w:SetNW2Bool("IsAITraffic", true)
        w.AITrainRef = train
        w.IgnoreEngine = true

        if train.kind == "chura" then
            pcall(function()
                -- Native Chura quick-boot (MUST pass number 1, not boolean true, for Turbostroi SendMessage!)
                if w.Electric then w.Electric:TriggerInput("Power", 1) end
                if w.GV then w.GV:TriggerInput("Set", 1) end
                if w.BBE then w.BBE:TriggerInput("Set", 1) end
                if w.BBER then w.BBER:TriggerInput("Set", 1) end
                if w.PassLight then w.PassLight:TriggerInput("Set", 1) end
                if w.Compressor then w.Compressor:TriggerInput("Set", 1) end
                w:SetNW2Int("VVVFSound", 1) -- Стоковый 81-760 (чистый родной звук 81-760Э «Чура», без «электрички»)

                if idx == 1 then
                    if w.RV then w.RV:TriggerInput("KROSet", 1) end
                    w.WrenchMode = 1
                    if w.HeadlightsSwitch then w.HeadlightsSwitch:TriggerInput("Set", 2) end
                    if w.CabLight then w.CabLight:TriggerInput("Set", 1) end
                    if w.CabLightStrength then w.CabLightStrength:TriggerInput("Set", 1) end
                    timer.Simple(2.5, function()
                        if not IsValid(w) then return end
                        if w.Electric then w.Electric:TriggerInput("Power", 1) end
                        if w.RV then w.RV:TriggerInput("KROSet", 1) end
                        w.WrenchMode = 1
                        if w.HeadlightsSwitch then w.HeadlightsSwitch:TriggerInput("Set", 2) end
                        if w.PassLight then w.PassLight:TriggerInput("Set", 1) end
                        if w.CabLight then w.CabLight:TriggerInput("Set", 1) end
                    end)
                end
            end)

            -- Helper: exact 3D platform side for THIS specific wagon (works for head, middle, AND 180°-flipped tail!)
            local function GetWagonPlatformSides(wag, tr)
                if not tr or tr.removed or not (tr.doorsWantLeft or tr.doorsWantRight) then
                    return false, false
                end
                local st = tr.currentStation
                if st and IsValid(st.ent) and IsValid(wag) then
                    local toPlat = (st.ent:GetPos() - wag:GetPos()):Dot(wag:GetAngles():Right())
                    return (toPlat < 0), (toPlat >= 0) -- wLeft, wRight
                end
                return tr.doorsWantLeft and true or false, tr.doorsWantRight and true or false
            end

            -- Wrap BUD.Think directly so we run AFTER BUV:Think() and IMMEDIATELY BEFORE BUD:Think()!
            -- This guarantees BUV/BUKP can NEVER overwrite door side on the flipped tail car!
            if w.BUD and not w.BUD._AITrafficWrapped and w.BUD.Think then
                w.BUD._AITrafficWrapped = true
                local origBUDThink = w.BUD.Think
                w.BUD.Think = function(bud, dT, ...)
                    local wag = bud.Train
                    local tr = IsValid(wag) and wag.AITrainRef
                    if tr and not tr.removed then
                        local wLeft, wRight = GetWagonPlatformSides(wag, tr)
                        -- Clear reserve door train wires 37/38 so opposite side NEVER opens
                        wag:WriteTrainWire(37, 0)
                        wag:WriteTrainWire(38, 0)
                        if wag.Electric then wag.Electric.KM = 1 end

                        if wLeft or wRight then
                            wag:WriteTrainWire(39, 0)
                            if wag.BUV then
                                wag.BUV.BUDWork = true
                                wag.BUV.ZeroSpeed = 1
                                wag.BUV.BupActive = true
                                wag.BUV.Power = 1
                                wag.BUV.AddressDoors = false
                                wag.BUV.SelectLeft = wLeft
                                wag.BUV.SelectRight = wRight
                                wag.BUV.OpenLeft = wLeft
                                wag.BUV.OpenRight = wRight
                                wag.BUV.CloseDoors = false
                            end
                            bud.DoorLeft = wLeft
                            bud.DoorRight = wRight
                            if istable(bud.Working) and istable(bud.DoorCommand) then
                                for d = 1, 8 do
                                    bud.Working[d] = true
                                    if istable(bud.AutoReverse) then bud.AutoReverse[d] = nil end
                                    local isL = (d <= 4)
                                    bud.DoorCommand[d] = (isL and wLeft) or ((not isL) and wRight) or false
                                end
                            end
                        else
                            wag:WriteTrainWire(39, 1)
                            if wag.BUV then
                                wag.BUV.BUDWork = true
                                wag.BUV.ZeroSpeed = 1
                                wag.BUV.Power = 1
                                wag.BUV.AddressDoors = false
                                wag.BUV.SelectLeft = false
                                wag.BUV.SelectRight = false
                                wag.BUV.OpenLeft = false
                                wag.BUV.OpenRight = false
                                wag.BUV.CloseDoors = true
                            end
                            bud.DoorLeft = false
                            bud.DoorRight = false
                            if istable(bud.Working) and istable(bud.DoorCommand) then
                                for d = 1, 8 do
                                    bud.Working[d] = true
                                    if istable(bud.AutoReverse) then bud.AutoReverse[d] = nil end
                                    bud.DoorCommand[d] = false
                                end
                            end
                        end
                    end
                    return origBUDThink(bud, dT, ...)
                end
            end

            -- Wrap Think ONCE: smart distance LOD (10x less CPU when far) + cached NW2/lights (zero per-tick spam!)
            if not w._AITrafficThinkWrapped and w.Think then
                w._AITrafficThinkWrapped = true
                local origThink = w.Think
                local isLead = (idx == 1)
                local isTail = (idx == #train.wagons and idx > 1)
                w._aiLastLed = {}
                w._aiLastLightKey = nil
                w._aiNextFarThink = 0
                w.Think = function(self, ...)
                    local tr = self.AITrainRef
                    if not tr or tr.removed then
                        return origThink(self, ...)
                    end

                    local now = CurTime()
                    local isNear = (tr.isNearPlayer ~= false)
                    -- When >80m from every player, throttle heavy wagon Think to ~6.5 Hz (10x CPU savings!)
                    if not isNear then
                        if now < (self._aiNextFarThink or 0) then
                            self:NextThink(now + 0.15)
                            return true
                        end
                        self._aiNextFarThink = now + 0.15
                    end

                    -- Feed real bogey speed into wagon before origThink (IgnoreEngine=true skips native copy!)
                    local liveKMH = (tr.speed or 0) * 3.6
                    self.Speed = liveKMH
                    self.SpeedSign = (liveKMH > 0.2) and 1 or 0

                    local ret = origThink(self, ...)
                    self:SetPackedRatio("Speed", math.Clamp(liveKMH / 100, 0, 1))

                    -- Live cab voltmeters & silence ALL phantom pneumatic/EPK/valve air hisses
                    self:SetPackedRatio("LV", 78 / 150)
                    self:SetPackedRatio("HV", 780 / 1000)
                    self:SetPackedRatio("FrontLeak", 0)
                    self:SetPackedRatio("RearLeak", 0)
                    self:SetPackedRatio("ParkingBrakePressure_dPdT", 0)
                    self:SetPackedRatio("BrakeCylinderPressure_dPdT", 0)
                    self:SetPackedRatio("Crane_dPdT", 0)
                    self:SetPackedRatio("EmergencyValveEPK_dPdT", 0)
                    self:SetPackedRatio("EmergencyBrakeValve_dPdT", 0)
                    self:SetPackedRatio("EmergencyValve_dPdT", 0)
                    self:SetPackedBool("BUKPRing", false)
                    self:SetPackedBool("CallRing", false)

                    -- Cached Chura door LED strips (only calls SetNW2String when state actually changes!)
                    local wLeft, wRight = GetWagonPlatformSides(self, tr)
                    local isClosingNow = (tr.state == "closing_doors")
                    local closeLeft, closeRight = false, false
                    if isClosingNow and tr.currentStation and IsValid(tr.currentStation.ent) then
                        local toPlat = (tr.currentStation.ent:GetPos() - self:GetPos()):Dot(self:GetAngles():Right())
                        closeLeft  = (toPlat < 0)
                        closeRight = (toPlat >= 0)
                    end
                    for d = 1, 8 do
                        local isL = (d <= 4)
                        local isActiveSide = (isL and wLeft) or ((not isL) and wRight)
                        local ledState = "Moving" -- neutral/OFF outside, soft white inside!
                        if isActiveSide then
                            ledState = "Open"
                        elseif isClosingNow and ((isL and closeLeft) or ((not isL) and closeRight)) then
                            ledState = "Closing"
                        end
                        if self:GetNW2String("DoorAnnounceState" .. d) ~= ledState then
                            self:SetNW2String("DoorAnnounceState" .. d, ledState)
                        end
                    end

                    -- Smooth, stutter-free VVVF async traction audio (only when near a player)
                    if isNear then
                        local spdKMH = (tr.speed or 0) * 3.6
                        local aState = tr.smoothAsyncState or 0
                        local aCurr  = (tr.smoothAsyncCurr or 0) * math.Clamp(spdKMH / 6, 0, 1)
                        self:SetPackedRatio("asynccurrent", aCurr)
                        self:SetPackedRatio("asyncstate", aState)
                        self:SetPackedRatio("chopper", (aState > 0.1 and spdKMH > 2) and 0.35 or 0)
                    end

                    -- Keep headlights, red tail lights & saloon bulbs ALWAYS visibly lit (zero FPS cost for mesh/bools!)
                    -- Only toggle heavy dynamic SetLightPower() lamps by distance (~140m LOD)
                    local hlOn = not tr.headlightsBlinkOff
                    self:SetPackedBool("SalonLighting1", true)
                    self:SetPackedBool("SalonLighting2", true)
                    if isLead then
                        self:SetPackedBool("HeadlightsEnabled2", hlOn)
                        self:SetPackedBool("HeadlightsEnabled1", false)
                        self:SetPackedRatio("Headlights", hlOn and 1 or 0)
                        self:SetPackedBool("BacklightsEnabled", false)
                    elseif isTail then
                        self:SetPackedBool("HeadlightsEnabled2", false)
                        self:SetPackedRatio("Headlights", 0)
                        self:SetPackedBool("BacklightsEnabled", true)
                    end

                    -- Smart LOD dynamic entity lights (only call SetLightPower when near/far or blink changes!)
                    local lightKey = (isNear and "N" or "F") .. (hlOn and "1" or "0")
                    if self._aiLastLightKey ~= lightKey then
                        self._aiLastLightKey = lightKey
                        self:SetLightPower(11, isNear, isNear and 0.9 or 0)
                        self:SetLightPower(12, isNear, isNear and 0.9 or 0)
                        self:SetLightPower(13, isNear, isNear and 0.9 or 0)
                        if isLead then
                            self:SetLightPower(1, isNear and hlOn, (isNear and hlOn) and 1 or 0)
                            self:SetLightPower(2, isNear and hlOn, (isNear and hlOn) and 1 or 0)
                            self:SetLightPower(3, false)
                            self:SetLightPower(4, false)
                        elseif isTail then
                            self:SetLightPower(1, false)
                            self:SetLightPower(2, false)
                            self:SetLightPower(3, isNear, isNear and 0.85 or 0)
                            self:SetLightPower(4, isNear, isNear and 0.85 or 0)
                        end
                    end
                    return ret
                end
            end
        else
            pcall(function()
                w:TriggerInput("VBSet", 1)
                w:TriggerInput("BatterySet", 1)
                w:TriggerInput("L_1Set", 1)
                w:TriggerInput("L_2Set", 1)
                w:TriggerInput("L_3Set", 1)
                w:TriggerInput("L_4Set", 1)
                w:TriggerInput("SalonLightingSet", 1)
                w:TriggerInput("Headlights1Set", 1)
                w:TriggerInput("Headlights2Set", 1)
                w:TriggerInput("BPSNonSet", 1)
                w:TriggerInput("VMKSet", 1)
                w:TriggerInput("VUD1Set", 1)
                w:TriggerInput("VUD2Set", 1)
                w:TriggerInput("KDLKSet", 0)
                w:TriggerInput("KDPKSet", 0)
                if idx == 1 then
                    w.KVWrenchMode = 1
                    if w.KV then
                        w.KV:TriggerInput("Enabled", 1)
                        w.KV:TriggerInput("ReverserSet", 1)
                    end
                    w:TriggerInput("ARSSet", 1)
                    w:TriggerInput("ALSSet", 1)
                    w:TriggerInput("RC1Set", 1)
                    w:TriggerInput("EPKSet", 1)
                    w:TriggerInput("DriverValveBLDisconnectSet", 1)
                    w:TriggerInput("DriverValveTLDisconnectSet", 1)
                    w:TriggerInput("PneumaticBrakeSet", 2)
                    w:TriggerInput("VozvratRPSet", 1)
                    w:TriggerInput("R_UNchSet", 1)
                    w:TriggerInput("R_ZSSet", 1)
                    w:TriggerInput("R_GSet", 1)
                    w:TriggerInput("R_RadioSet", 1)
                    w:TriggerInput("R_VPRSet", 1)
                    w:TriggerInput("R_ASNPOnSet", 1)
                    w:TriggerInput("VUSSet", 1)
                    w:TriggerInput("V_1Set", 1)
                    w:TriggerInput("V_2Set", 1)
                    w:TriggerInput("RedLightRightSet", 0)
                    w:TriggerInput("RedLightLeftSet", 0)
                    timer.Simple(0.8, function()
                        if IsValid(w) then
                            w.KVWrenchMode = 1
                            if w.KV then
                                w.KV:TriggerInput("Enabled", 1)
                                w.KV:TriggerInput("ReverserSet", 1)
                            end
                            w:TriggerInput("EPKSet", 1)
                            w:TriggerInput("DriverValveBLDisconnectSet", 1)
                            w:TriggerInput("DriverValveTLDisconnectSet", 1)
                            w:TriggerInput("PneumaticBrakeSet", 2)
                            w:TriggerInput("VozvratRPSet", 0)
                        end
                    end)
                elseif idx == #train.wagons then
                    w:TriggerInput("RedLightRightSet", 1)
                    w:TriggerInput("RedLightLeftSet", 1)
                end
                -- Turn on cab breakers, saloon lighting, reverser & BUP ("Витязь" + БАРС) for trains like Rusich (81-740.1/4)
                if w.Systems then
                    for sf = 1, 22 do
                        if w.Systems["SF" .. sf] then
                            w:TriggerInput("SF" .. sf .. "Set", 1)
                        end
                    end
                    if w.Systems.PassLight then w:TriggerInput("PassLightSet", 1) end
                end
                if idx == 1 then
                    if w.RV then w.RV:TriggerInput("KROSet", 1) end
                    if w.BUP then
                        w:SetNW2Int("BUPVersion", 1)
                        w:SetNW2Int("VityazType", 0)
                        w.BUP.State = 6
                        w.BUP.State2 = 0
                        w.BUP.Active = true
                        w.BUP.Initialized = true
                        w.BUP.SignOfDirection = true
                        w.BUP.RouteNumber = string.format("%02d", (tonumber(train.id) or 1) % 100)
                    end
                end
            end)

            -- Auto-detect headlight, red tail-light, and saloon light IDs from ENT.Lights (works on ALL 19+ trains!)
            local hlIds, redIds, saloonIds = {}, {}, {}
            if istable(w.Lights) then
                for lid, ldef in pairs(w.Lights) do
                    if istable(ldef) and isstring(ldef[1]) and isvector(ldef[2]) then
                        local ltype, lpos, lcol = ldef[1], ldef[2], ldef[4]
                        local r = lcol and lcol.r or 255
                        local g = lcol and lcol.g or 255
                        if ltype == "headlight" then
                            table.insert(hlIds, lid)
                        elseif ltype == "light" and lpos.x > 220 then
                            if r > 100 and g < 60 then
                                table.insert(redIds, lid)
                            elseif g > 100 then
                                table.insert(hlIds, lid)
                            end
                        elseif ltype == "dynamiclight" and lpos.x < 260 and g > 120 then
                            table.insert(saloonIds, lid)
                        end
                    end
                end
            end
            if #hlIds == 0 then hlIds = { 30, 31, 32 } end
            if #redIds == 0 then redIds = { 8, 9 } end
            if #saloonIds == 0 then saloonIds = { 11, 12, 13 } end

            -- Smart server-side LOD + guaranteed headlights/taillights & pneumatic door air for all non-Chura trains!
            if not w._AITrafficThinkWrapped and w.Think then
                w._AITrafficThinkWrapped = true
                local origThink = w.Think
                local isLead = (idx == 1)
                local isTail = (idx == #train.wagons and idx > 1)
                w._aiNextFarThink = 0
                w.Think = function(self, ...)
                    local tr = self.AITrainRef
                    if tr and not tr.removed then
                        -- Auto-detect 1/5 vs 2/6 ALS frequency system on ANY map!
                        if isLead and self.ALSCoil and self.ALSFreq then
                            if ((self.ALSCoil.F6 or 0) > 0 or (self.ALSCoil.F5 or 0) > 0) and self.ALSFreq.Value == 0 then
                                self:TriggerInput("ALSFreqSet", 1)
                            end
                        end
                        if self.Pneumatic then
                            if (self.Pneumatic.TrainLinePressure or 0) < 6.5 then
                                self.Pneumatic.TrainLinePressure = 7.8
                            end
                            -- Keep BrakeLinePressure healthy and prevent internal Pneumatic valve from venting/hissing forever!
                            if (self.Pneumatic.BrakeLinePressure or 0) < 4.8 then
                                self.Pneumatic.BrakeLinePressure = 5.2
                            end
                            self.Pneumatic.BrakeCylinderPressure = 0
                            -- Direct per-wagon 3D platform-side door drive for 81-717/714 (100% reliable on head, middle & flipped tail!)
                            local wLeft, wRight = false, false
                            if (tr.doorsWantLeft or tr.doorsWantRight) and tr.currentStation and IsValid(tr.currentStation.ent) then
                                local toPlat = (tr.currentStation.ent:GetPos() - self:GetPos()):Dot(self:GetAngles():Right())
                                wLeft  = (toPlat < 0)
                                wRight = (toPlat >= 0)
                            end
                            if wLeft or wRight then
                                self.Pneumatic.DoorLeft  = wLeft
                                self.Pneumatic.DoorRight = wRight
                                if self.VDOL then self.VDOL:TriggerInput("Set", wLeft and 1 or 0) end
                                if self.VDOP then self.VDOP:TriggerInput("Set", wRight and 1 or 0) end
                                if self.VDZ  then self.VDZ:TriggerInput("Set", 0) end
                            else
                                self.Pneumatic.DoorLeft  = false
                                self.Pneumatic.DoorRight = false
                                if self.VDOL then self.VDOL:TriggerInput("Set", 0) end
                                if self.VDOP then self.VDOP:TriggerInput("Set", 0) end
                                if self.VDZ  then self.VDZ:TriggerInput("Set", 1) end
                            end
                        end
                        local liveKMH = (tr.speed or 0) * 3.6
                        self.Speed = liveKMH
                        self.SpeedSign = (liveKMH > 0.2) and 1 or 0
                        if tr.isNearPlayer == false then
                            local now = CurTime()
                            if now < (self._aiNextFarThink or 0) then
                                self:NextThink(now + 0.08)
                                return true
                            end
                            self._aiNextFarThink = now + 0.08
                        end
                    end
                    local ret = origThink(self, ...)
                    if tr and not tr.removed then
                        local liveKMH = (tr.speed or 0) * 3.6
                        self:SetPackedRatio("Speed", math.Clamp(liveKMH / 100, 0, 1))
                        -- Drive async traction inverter sound (ONIX/VVVF) on Rusich / Yauza / Yubileiny / Moskva!
                        if self.BUP or self.AsyncInverter then
                            self:SetPackedRatio("asyncstate", tr.smoothAsyncState or 0)
                            self:SetPackedRatio("asynccurrent", tr.smoothAsyncCurr or 0)
                        end
                        -- Keep pneumatic/EPK/crane air hisses 100% silent on Nomernoy too
                        self:SetPackedRatio("BrakeCylinderPressure_dPdT", 0)
                        self:SetPackedRatio("BrakeLinePressure_dPdT", 0)
                        self:SetPackedRatio("TrainLinePressure_dPdT", 0)
                        self:SetPackedRatio("ReservoirPressure_dPdT", 0)
                        self:SetPackedRatio("Crane_dPdT", 0)
                        self:SetPackedRatio("EmergencyValveEPK_dPdT", 0)
                        self:SetPackedRatio("EmergencyBrakeValve_dPdT", 0)
                        self:SetPackedRatio("EmergencyValve_dPdT", 0)
                        self:SetPackedRatio("FrontLeak", 0)
                        self:SetPackedRatio("RearLeak", 0)
                        self:SetPackedRatio("RVTB_dPdT", 0)
                        self:SetPackedRatio("ParkingBrakePressure_dPdT", 0)
                        self:SetPackedBool("ParkingBrakeLeak", false)
                        self:SetPackedRatio("Release_dPdT", 0)
                        if isLead and self.BUP and self.BARS then
                            if self.BUP.State < 6 then
                                self.BUP.State = 6
                                self.BUP.State2 = 0
                                self.BUP.Active = true
                                self.BUP.Initialized = true
                            end
                            self.BUP.SignOfDirection = true
                            self:SetPackedBool("BARSRingEnabled", false)
                            self:SetPackedBool("BUPRingEnabled", false)
                        end
                        local isNear = (tr.isNearPlayer ~= false)
                        -- Keep saloon lighting brightly lit when near players (auto-detected per train model!)
                        if isNear then
                            for _, sid in ipairs(saloonIds) do self:SetLightPower(sid, true, 0.9) end
                            if self.SetPackedBool then
                                self:SetPackedBool("PanelLights", true)
                            end
                        else
                            for _, sid in ipairs(saloonIds) do self:SetLightPower(sid, false, 0) end
                        end
                        if isLead then
                            local hlOn = isNear and (not tr.headlightsBlinkOff)
                            self:SetPackedBool("Headlights1", hlOn)
                            self:SetPackedBool("Headlights2", hlOn)
                            self:SetPackedBool("Headlights1Enabled", hlOn)
                            self:SetPackedBool("Headlights2Enabled", hlOn)
                            self:SetPackedBool("RedLights", false)
                            for _, hid in ipairs(hlIds) do self:SetLightPower(hid, hlOn, hlOn and 1 or 0) end
                            for _, rid in ipairs(redIds) do self:SetLightPower(rid, false, 0) end
                        elseif isTail then
                            self:SetPackedBool("Headlights1", false)
                            self:SetPackedBool("Headlights2", false)
                            self:SetPackedBool("Headlights1Enabled", false)
                            self:SetPackedBool("Headlights2Enabled", false)
                            self:SetPackedBool("RedLights", isNear)
                            for _, hid in ipairs(hlIds) do self:SetLightPower(hid, false, 0) end
                            for _, rid in ipairs(redIds) do self:SetLightPower(rid, isNear, isNear and 1 or 0) end
                        end
                    end
                    return ret
                end
            end
        end
    end

    -- Apply traffic route number (00 -> train.id) on cab route plates & configure ASNP announcer
    local routeNum = (tonumber(train.id) or 1) % 100
    for idx, w in ipairs(train.wagons) do
        if IsValid(w) and (idx == 1 or idx == #train.wagons) then
            if w.RouteNumber then
                local maxDigits = w.RouteNumber.Max or 2
                local rnStr = (maxDigits == 2) and string.format("%02d0", routeNum) or string.format("%03d", routeNum)
                w.RouteNumber.RouteNumber = rnStr
                w:SetNW2String("RouteNumber", rnStr)
            end
        end
    end

    timer.Simple(1.5, function()
        if not train or train.removed then return end
        local lead = train.wagons and train.wagons[1]
        if not IsValid(lead) or not lead.ASNP then return end
        local asnp = lead.ASNP
        local ann = lead:GetNW2Int("Announcer", 1)
        -- Auto-skip missing announcer packs (e.g. Crossline pack #1 MakichOS without audio files!)
        if Metrostroi.AnnouncementsASNP then
            local function AnnExists(idx)
                local a = Metrostroi.AnnouncementsASNP[idx]
                if not a then return false end
                local p = (istable(a.odz) and a.odz[1]) or (istable(a.click1) and a.click1[1]) or nil
                return p and file.Exists("sound/" .. p, "GAME") or false
            end
            if not AnnExists(ann) then
                for i = 1, #Metrostroi.AnnouncementsASNP do
                    if AnnExists(i) and Metrostroi.ASNPSetup and Metrostroi.ASNPSetup[i] then
                        ann = i
                        lead:SetNW2Int("Announcer", ann)
                        break
                    end
                end
            end
        end
        local stbl = Metrostroi.ASNPSetup and Metrostroi.ASNPSetup[ann]
        if not stbl or not stbl[1] then return end

        local route = train.route
        local rStations = route and route.stations or {}
        local firstId = rStations[1] and rStations[1].stationIndex
        local lastId = rStations[#rStations] and rStations[#rStations].stationIndex

        local lineIdx = 1
        local firstIdx, lastIdx
        for li, ltbl in ipairs(stbl) do
            if type(ltbl) == "table" then
                local fI, lI
                for si, sEntry in ipairs(ltbl) do
                    if type(sEntry) == "table" then
                        if firstId and sEntry[1] == firstId then fI = si end
                        if lastId and sEntry[1] == lastId then lI = si end
                    end
                end
                if fI and lI then
                    lineIdx, firstIdx, lastIdx = li, fI, lI
                    break
                end
            end
        end

        local ltbl = stbl[lineIdx]
        if type(ltbl) ~= "table" or #ltbl == 0 then return end
        firstIdx = firstIdx or 1
        lastIdx = lastIdx or #ltbl

        local pathBool = false
        if firstIdx > lastIdx then
            pathBool = true
            firstIdx, lastIdx = lastIdx, firstIdx
        end

        local curIdx = pathBool and lastIdx or firstIdx
        local bestDist = 1e9
        for _, st in ipairs(rStations) do
            local d = math.abs((st.stopX or 0) - (train.x or 0))
            if d < bestDist then
                bestDist = d
                for si, sEntry in ipairs(ltbl) do
                    if type(sEntry) == "table" and sEntry[1] == st.stationIndex then
                        curIdx = si
                        break
                    end
                end
            end
        end

        asnp.Line = lineIdx
        asnp.Path = pathBool
        asnp.FirstStation = firstIdx
        asnp.LastStation = lastIdx
        asnp.Station = curIdx
        asnp.Arrived = true
        asnp.RouteNumber = routeNum
        asnp.State = 7
        asnp.StopMessage = false
        pcall(function() asnp:UpdateBoards() end)
        pcall(function() asnp:SyncASNP() end)

        -- Activate Sarmat (BUCIK) & top running LED destination board on Rusich (81-740.1/4) via native ToBack button
        if lead.BUCIK and lead.ToBack then
            lead.BUCIK.Line = lineIdx
            lead.BUCIK.Path = pathBool
            lead.ToBack:TriggerInput("Set", 1)
            timer.Simple(0.3, function()
                if IsValid(lead) and lead.ToBack then
                    lead.ToBack:TriggerInput("Set", 0)
                end
            end)
        end
    end)

    -- Mark lead head for clientside C_BaseFlex seated driver (real working eyes + poseable arms + 0 server entity overhead!)
    if IsValid(head) and IsValid(head.DriverSeat) then
        local drvMdl = MT.DriverModels[math.random(1, #MT.DriverModels)]
        if not file.Exists(drvMdl, "GAME") then
            drvMdl = MT.FallbackDriverModel
        end
        local localSeatPos = head:WorldToLocal(head.DriverSeat:LocalToWorld(Vector(-3, 0, 1)))
        head:SetNW2String("AIDriverModel", drvMdl)
        head:SetNW2Vector("AIDriverLocalPos", localSeatPos)
    end
end

local function SyncTrainASNPStation(train, station, arrived)
    if not train or not station or not train.wagons then return end
    local lead = train.wagons[1]
    if not IsValid(lead) or not lead.ASNP then return end
    local asnp = lead.ASNP
    if asnp.State ~= 7 then return end
    local ann = lead:GetNW2Int("Announcer", 1)
    local ltbl = Metrostroi.ASNPSetup and Metrostroi.ASNPSetup[ann] and Metrostroi.ASNPSetup[ann][asnp.Line or 1]
    if type(ltbl) ~= "table" then return end
    for si, sEntry in ipairs(ltbl) do
        if type(sEntry) == "table" and sEntry[1] == station.stationIndex then
            asnp.Station = si
            asnp.Arrived = arrived and true or false
            pcall(function() asnp:UpdateBoards() end)
            pcall(function() asnp:SyncASNP() end)
            if lead.BUCIK and lead.BUCIK.State == 3 then
                lead.BUCIK.Selected = si
                lead.BUCIK.Station = si
                lead.BUCIK.Arrived = arrived and true or false
                pcall(function() lead.BUCIK:UpdateBoards() end)
            end
            break
        end
    end
end

local function SetRealDoors(train, leftOpen, rightOpen)
    local head = train.wagons[1]
    if not IsValid(head) then return end

    train.doorsWantLeft  = leftOpen and true or false
    train.doorsWantRight = rightOpen and true or false
    train.doorsActuallyOpen = (leftOpen or rightOpen) and true or false
    train.doorsCommandClose = not train.doorsActuallyOpen

    if train.kind == "chura" then
        -- Chura doors are driven cleanly per-wagon inside the BUD.Think wrapper (no conflicting BUKP/BUV side flip!)
        return
    else
        pcall(function()
            if leftOpen or rightOpen then
                head:TriggerInput("KDLKSet", 0)
                head:TriggerInput("KDPKSet", 0)
                head:TriggerInput("VUD2Set", 1)
                head:TriggerInput("VUD1Set", 0)
                head:TriggerInput("DoorSelectSet", rightOpen and 1 or 0)
                head:TriggerInput("DoorSelectLSet", leftOpen and 1 or 0)
                head:TriggerInput("DoorSelectRSet", rightOpen and 1 or 0)
                if leftOpen then
                    head:TriggerInput("KDLSet", 1)
                    head:TriggerInput("DoorLeftSet", 1)
                end
                if rightOpen then
                    head:TriggerInput("KDPSet", 1)
                    head:TriggerInput("DoorRightSet", 1)
                end
                timer.Simple(0.65, function()
                    if IsValid(head) then
                        head:TriggerInput("KDLSet", 0)
                        head:TriggerInput("KDPSet", 0)
                        head:TriggerInput("DoorLeftSet", 0)
                        head:TriggerInput("DoorRightSet", 0)
                    end
                end)
            else
                head:TriggerInput("VUD1Set", 1)
                head:TriggerInput("DoorCloseSet", 1)
                timer.Simple(0.4, function()
                    if IsValid(head) then head:TriggerInput("DoorCloseSet", 0) end
                end)
            end
        end)
    end
end

--------------------------------------------------------------------------------
-- Realistic Metro Details: Typhon (Horn), Pneumatic Release ("Siphon"),
-- Person-on-Track Emergency Brake, and Oncoming Headlight Greeting
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Door Obstacle Detection & Full-Train Door Closure Verification (LSD)
--------------------------------------------------------------------------------
local function IsAnyoneBlockingDoors(train)
    -- Only check obstacle if doors were actually opened!
    if not train.doorsActuallyOpen then return false end
    local side = train.currentStation and train.currentStation.side or "left"
    local players = player.GetAll()

    for idx, w in ipairs(train.wagons) do
        if not IsValid(w) then continue end

        -- 1. Check Chura native BUD AutoReverse (door pinch sensor)
        if w.BUD and istable(w.BUD.AutoReverse) then
            for i = 1, 8 do
                if w.BUD.AutoReverse[i] then
                    return true
                end
            end
        end

        -- 2. Check if any player is standing literally INSIDE an open doorway (<= 40 units)
        local isRearCar = (idx == #train.wagons and idx > 1)
        local wSide = isRearCar and ((side == "left") and "right" or "left") or side
        local doorList = (wSide == "left") and w.LeftDoorPositions or w.RightDoorPositions
        if istable(doorList) then
            for _, dLocal in ipairs(doorList) do
                local dWorld = w:LocalToWorld(dLocal)
                for _, ply in ipairs(players) do
                    if IsValid(ply) and ply:Alive() and not ply:InVehicle() and ply:GetMoveType() ~= MOVETYPE_NOCLIP then
                        local pCenter = ply:GetPos() + Vector(0, 0, 36)
                        if pCenter:DistToSqr(dWorld) < (40 * 40) then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

local function AreAllDoorsClosed(train)
    for _, w in ipairs(train.wagons) do
        if not IsValid(w) then continue end
        if w.BUD and istable(w.BUD.DoorClosed) then
            for i = 1, 8 do
                if w.BUD.DoorClosed[i] == false then
                    return false
                end
            end
        elseif w.LeftDoorsOpen or w.RightDoorsOpen then
            return false
        end
    end
    return true
end

--------------------------------------------------------------------------------
-- Universal Server Schedule Synchronization (uses standard Metrostroi ConVars)
--------------------------------------------------------------------------------
local function GetServerPassengerScale()
    local cv = GetConVar("metrostroi_passengers_scale")
    return cv and cv:GetFloat() or 25
end

local function IsServerMetroClosed()
    if not MT.ConVars.SyncServer or not MT.ConVars.SyncServer:GetBool() then return false end
    return GetServerPassengerScale() <= 0
end

local function GetServerStationDwell()
    if not MT.ConVars.SyncServer or not MT.ConVars.SyncServer:GetBool() then
        return math.Rand(14, 18)
    end
    local scale = GetServerPassengerScale()
    if scale >= 45 then
        return math.Rand(19, 25) -- Peak / Rush Hour on any server
    elseif scale < 10 then
        return math.Rand(10, 13) -- Quiet evening
    end
    return math.Rand(14, 18) -- Normal daytime
end

local function PlayTrainHorn(train, duration)
    local head = train.wagons[1]
    if not IsValid(head) then return end
    duration = math.Clamp(duration or 0.4, 0.25, 0.9)

    -- Use ONLY native train horn button (never raw looped horn3_start.wav!)
    pcall(function()
        if train.kind == "chura" then
            if head.HornB then head.HornB:TriggerInput("Set", 1) end
            timer.Simple(duration, function()
                if IsValid(head) and head.HornB then head.HornB:TriggerInput("Set", 0) end
            end)
        else
            head:TriggerInput("HornSet", 1)
            timer.Simple(duration, function()
                if IsValid(head) then head:TriggerInput("HornSet", 0) end
            end)
        end
    end)
end

local function PlayPneumaticRelease(train)
    -- Disabled: subway_trains/common/pneumatic/release_2.wav contains an embedded WAV 'cue ' loop marker,
    -- so Entity:EmitSound() loops it infinitely in Source Engine even after the train is removed.
end

local function FlashHeadlightsGreeting(train)
    train.headlightsBlinkOff = true
    timer.Simple(0.18, function() train.headlightsBlinkOff = false end)
    timer.Simple(0.36, function() train.headlightsBlinkOff = true end)
    timer.Simple(0.54, function() train.headlightsBlinkOff = false end)
end

local function IsPlayerOnTrackAhead(train)
    local head = train.wagons[1]
    if not IsValid(head) then return false end
    local hPos = head:GetPos()
    local hFwd = head:GetAngles():Forward()
    local hRight = head:GetAngles():Right()

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() and not ply:InVehicle() and ply:GetMoveType() ~= MOVETYPE_NOCLIP then
            local delta = ply:GetPos() - hPos
            local fwdDist = delta:Dot(hFwd) * 0.01905 -- meters ahead of train center
            local sideDist = math.abs(delta:Dot(hRight)) * 0.01905
            local zDiff = math.abs(delta.z) * 0.01905
            -- Head car nose is ~9.5m ahead of center; detect person 10..95m ahead right between rails
            if fwdDist > 10 and fwdDist < 95 and sideDist < 1.75 and zDiff < 2.2 then
                return true
            end
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- Spawn Real Coupled Multi-Car Train on Track
--------------------------------------------------------------------------------
function MT.RemoveRealTrain(train)
    if not train then return end
    if IsValid(train.driverEnt) then train.driverEnt:Remove() end
    if train.wagons then
        for _, w in ipairs(train.wagons) do
            if IsValid(w) then w:Remove() end
        end
    end
    train.removed = true
end

function MT.ClearAllRealTrains()
    for _, t in ipairs(MT.RealTrains) do
        MT.RemoveRealTrain(t)
    end
    MT.RealTrains = {}
end

function MT.SpawnRealTrain(routeIdx, startX, skipStations, fixedRouteNum)
    local route = MT.Routes[routeIdx]
    if not route then return nil end

    local kind, headClass, intClass, displayName, spawnFunc = PickRealTrainClasses(MT.ConVars.Model:GetString())
    if not kind then return nil end

    local maxMapWagons = 8
    local minPlatLen = 1e9
    for _, plat in ipairs(ents.FindByClass("gmod_track_platform")) do
        if IsValid(plat) and plat.PlatformStart and plat.PlatformEnd then
            local lenM = plat.PlatformStart:Distance(plat.PlatformEnd) * 0.01905
            if lenM >= 45 and lenM < minPlatLen then
                minPlatLen = lenM
            end
        end
    end
    if minPlatLen < 1e8 then
        maxMapWagons = math.Clamp(math.floor((minPlatLen + 3) / 19.5), 3, 8)
    end
    local wagCount = math.min(math.Clamp(MT.ConVars.Wagons:GetInt(), 3, 8), maxMapWagons)
    -- Articulated Rusich (81-740.1 / 81-740.4): 1 spawned car = 2 accordion-joined sections!
    local isRusich = string.find(string.lower(headClass or ""), "81%-740", 1, false) ~= nil
    if isRusich then
        wagCount = math.Clamp(math.floor(wagCount / 2), 2, 4)
    end
    local routeNum = tonumber(fixedRouteNum) or MT.NextRouteNum
    if not tonumber(fixedRouteNum) then
        MT.NextRouteNum = (MT.NextRouteNum >= 89) and 10 or (MT.NextRouteNum + 1)
    end

    local pos, fdir = Metrostroi.GetTrackPosition(route.path, math.Clamp(startX, 80, route.length - 80))
    if not pos or not fdir then return nil end
    local travelDir = (route.dir >= 0) and fdir:GetNormalized() or (-fdir:GetNormalized())
    local headAng = travelDir:Angle()

    -- Snap to a clean, UNOCCUPIED straight station track (skip stations already marked bad during this spawn!)
    local bestSt = nil
    local bestD = 1e9
    for _, st in ipairs(route.stations or {}) do
        if skipStations and skipStations[st] then continue end
        local stX = st.stopX or 0
        local sp = Metrostroi.GetTrackPosition(route.path, math.Clamp(stX, 80, route.length - 80))
        if not sp then continue end
        local occupied = false
        for tr in pairs(Metrostroi.SpawnedTrains or {}) do
            if IsValid(tr) and tr:GetPos():DistToSqr(sp) < 4500 * 4500 then
                occupied = true
                break
            end
        end
        if not occupied then
            for _, rt in ipairs(MT.RealTrains or {}) do
                if rt and not rt.removed and rt.wagons and IsValid(rt.wagons[1]) then
                    if rt.wagons[1]:GetPos():DistToSqr(sp) < 4500 * 4500 then
                        occupied = true
                        break
                    end
                end
            end
        end
        if occupied then continue end
        local d = math.abs(stX - startX)
        if d < bestD then bestD = d; bestSt = st end
    end
    if not bestSt then
        -- Never fall back to spawning on top of another train! Caller's EnsureRealRespawn will retry cleanly.
        return nil
    end
    if bestSt then
        local stX = bestSt.stopX
        local sp, sd = Metrostroi.GetTrackPosition(route.path, math.Clamp(stX, 80, route.length - 80))
        if sp and sd then
            pos, fdir = sp, sd
            startX = stX
            travelDir = (route.dir >= 0) and fdir:GetNormalized() or (-fdir:GetNormalized())
            headAng = travelDir:Angle()
        end
    end

    local wagons = {}
    local lastEnt = nil
    local lastRot = false

    for i = 1, wagCount do
        local isFront = (i == 1)
        local isRear  = (i == wagCount)
        local cls = (isFront or isRear) and headClass or intClass
        local rot = isRear

        if isfunction(spawnFunc) then
            local ok, sfCls, sfRot = pcall(spawnFunc, i, wagCount, rot)
            if ok and isstring(sfCls) and IsClassAvailable(sfCls) then
                cls = sfCls
                if isbool(sfRot) then rot = sfRot end
            end
        end

        local ent = ents.Create(cls)
        if not IsValid(ent) then
            for _, w in ipairs(wagons) do if IsValid(w) then w:Remove() end end
            return nil
        end

        -- Some custom trains (e.g. 81-740.1 Rusich sys_81_740_bup) crash in Spawn() if ent.Owner is nil
        local dummyOwner = {
            IsValid = function() return true end,
            GetInfo = function(_, _, def) return def or "61" end,
            GetInfoNum = function(_, _, def) return tonumber(def) or 0 end,
        }
        ent.Owner = player.GetAll()[1] or dummyOwner

        if i == 1 then
            -- Spawn slightly ABOVE track centerline so RerailTrain's downward trace ALWAYS hits rail tops cleanly on EVERY map!
            ent:SetPos(pos + Vector(0, 0, 22))
            ent:SetAngles(headAng)
            ent:Spawn()
            ent:Activate()
            ent.Owner = nil
            ApplyConfiguredSkins(ent)
            if not Metrostroi.RerailTrain(ent) then
                print("[Metrostroi AI Traffic] RerailTrain failed for lead wagon at x=" .. tostring(math.floor(startX)))
                ent:Remove()
                if bestSt then
                    skipStations = skipStations or {}
                    skipStations[bestSt] = true
                    return MT.SpawnRealTrain(routeIdx, startX, skipStations, fixedRouteNum)
                end
                return nil
            end
        else
            -- Pre-position roughly behind previous car before Spawn() so colliders never overlap on tick 0
            local carSpacing = isRusich and 28.5 or 19.2
            local approxX = math.Clamp(startX - route.dir * (i - 1) * carSpacing, 20, route.length - 20)
            local approxPos = Metrostroi.GetTrackPosition(route.path, approxX) or (pos - travelDir * ((i - 1) * 1000))
            ent:SetPos(approxPos + Vector(0, 0, 10))
            ent:SetAngles(lastEnt:LocalToWorldAngles(Angle(0, rot ~= lastRot and 180 or 0, 0)))
            ent:Spawn()
            ent:Activate()
            ent.Owner = nil
            ApplyConfiguredSkins(ent)

            -- Exact Metrostroi train_spawner.lua coupler/bogey placement math
            local bogeyL1 = lastRot and lastEnt.FrontBogey or lastEnt.RearBogey
            local couplL1 = lastRot and lastEnt.FrontCouple or lastEnt.RearCouple
            local bogeyE1, bogeyE2, couplE1, couplE2
            if rot then
                bogeyE1, bogeyE2 = ent.RearBogey, ent.FrontBogey
                couplE1, couplE2 = ent.FrontCouple, ent.RearCouple
            else
                bogeyE1, bogeyE2 = ent.FrontBogey, ent.RearBogey
                couplE1, couplE2 = ent.RearCouple, ent.FrontCouple
            end

            if IsValid(couplL1) and IsValid(couplE1) and IsValid(couplE2) and couplL1.CouplingPointOffset and couplE1.CouplingPointOffset then
                if IsValid(bogeyE1) and bogeyE1.SpawnAng then
                    bogeyE1:SetAngles(ent:LocalToWorldAngles(bogeyE1.SpawnAng))
                    if IsValid(bogeyE2) then bogeyE2:SetAngles(ent:LocalToWorldAngles(bogeyE1.SpawnAng)) end
                end
                couplE1:SetPos(couplL1:LocalToWorld(Vector(
                    couplL1.CouplingPointOffset.x * 1.1 + couplE1.CouplingPointOffset.x * 1.1,
                    couplL1.CouplingPointOffset.y - couplE1.CouplingPointOffset.y,
                    couplL1.CouplingPointOffset.z - couplE1.CouplingPointOffset.z
                )))
                couplE1:SetAngles(couplL1:LocalToWorldAngles(Angle(0, 180, 0)))
                couplE2:SetAngles(couplE1:LocalToWorldAngles(Angle(0, 180, 0)))
                ent:SetPos(couplE1:LocalToWorld(couplE1.SpawnPos * Vector(rot and -1 or 1, -1, -1)))
                ent:SetAngles(lastEnt:LocalToWorldAngles(Angle(0, rot ~= lastRot and 180 or 0, 0)))

                if IsValid(bogeyE1) and bogeyE1.SpawnPos then
                    bogeyE1:SetPos(ent:LocalToWorld(bogeyE1.SpawnPos))
                    bogeyE1:SetAngles(ent:LocalToWorldAngles(bogeyE1.SpawnAng))
                end
                if IsValid(bogeyE2) and bogeyE2.SpawnPos then
                    bogeyE2:SetPos(ent:LocalToWorld(bogeyE2.SpawnPos))
                    bogeyE2:SetAngles(ent:LocalToWorldAngles(bogeyE1 and bogeyE1.SpawnAng or bogeyE2.SpawnAng))
                end
            elseif IsValid(bogeyL1) and IsValid(bogeyE1) and IsValid(bogeyE2) and bogeyL1.CouplingPointOffset and bogeyE1.CouplingPointOffset then
                bogeyE1:SetPos(bogeyL1:LocalToWorld(Vector(
                    bogeyL1.CouplingPointOffset.x * 1.1 + bogeyE1.CouplingPointOffset.x * 1.05,
                    bogeyL1.CouplingPointOffset.y - bogeyE1.CouplingPointOffset.y,
                    bogeyL1.CouplingPointOffset.z - bogeyE1.CouplingPointOffset.z
                )))
                bogeyE1:SetAngles(bogeyL1:LocalToWorldAngles(Angle(0, 180, 0)))
                bogeyE2:SetAngles(bogeyE1:LocalToWorldAngles(Angle(0, 180, 0)))
                ent:SetPos(bogeyE1:LocalToWorld(bogeyE1.SpawnPos * Vector(rot and -1 or 1, -1, -1)))
                ent:SetAngles(lastEnt:LocalToWorldAngles(Angle(0, rot ~= lastRot and 180 or 0, 0)))
                bogeyE2:SetPos(ent:LocalToWorld(bogeyE2.SpawnPos))
            end

            ent:SetPos(ent:GetPos() + Vector(0, 0, 12))
            if not Metrostroi.RerailTrain(ent) then
                print("[Metrostroi AI Traffic] RerailTrain failed for wagon #" .. i .. ", trying next station.")
                ent:Remove()
                for _, w in ipairs(wagons) do if IsValid(w) then w:Remove() end end
                if bestSt then
                    skipStations = skipStations or {}
                    skipStations[bestSt] = true
                    return MT.SpawnRealTrain(routeIdx, startX, skipStations, fixedRouteNum)
                end
                return nil
            end
        end

        ent.FrontAutoCouple = (i > 1 and i < wagCount)
        ent.RearAutoCouple = true
        ent.IgnoreEngine = true

        -- Unified 81-717.5 (ЛВЗ, маска 1-4-1, АРС Тип 1, кран 334, новые сиденья) + единые дефолтные окраски на все поезда
        if cls == "gmod_subway_81-717_mvm" or cls == "gmod_subway_81-714_mvm" then
            ent.CustomSettings = true
            ent:SetNW2Int("Type", 2)       -- 81-717.5
            ent:SetNW2Int("BodyType", 2)   -- ЛВЗ
            ent:SetNW2Int("MaskType", 3)   -- 1-4-1 (4 фары в центре)
            ent:SetNW2Int("Cran", 1)       -- 334
            ent:SetNW2Int("SeatType", 3)   -- Новые сиденья
            ent:SetNW2Int("ARSType", 2)    -- Панель АРС: Тип 1
            ent:SetNW2Int("LampType", 1)   -- Случайно
            ent:SetNW2Int("RingType", 1)   -- Случайно
            ent:SetNW2Int("BPSNType", 1)   -- Случайно
            ent:SetNW2Bool("HasMezhvag", false)
            ent:SetNW2Bool("wifi_antenna", false)
            ent:SetNW2Bool("Flipper_antenna", false)

            -- Единая дефолтная окраска кузова, салона и кабины на все поезда и вагоны
            local skins = Metrostroi and Metrostroi.Skins
            local defBody = (skins and skins.train and skins.train["Def_717MSKClassic1"]) and "Def_717MSKClassic1" or ""
            local defPass = (skins and skins.pass and skins.pass["Def_717MSKWhite"]) and "Def_717MSKWhite" or ""
            local defCab  = (skins and skins.cab and skins.cab["blue_classic"]) and "blue_classic"
                or ((skins and skins.cab and skins.cab["Def_ClassicG"]) and "Def_ClassicG" or "")
            if defBody ~= "" then ent:SetNW2String("Texture", defBody) end
            if defPass ~= "" then ent:SetNW2String("PassTexture", defPass) end
            if defCab ~= ""  then ent:SetNW2String("CabTexture", defCab) end
        end

        if ent.TrainSpawnerUpdate then
            pcall(function() ent:TrainSpawnerUpdate() end)
        end
        if kind == "chura" then
            ent:SetNW2Int("VVVFSound", 1) -- Стоковый 81-760 (чистый родной звук 81-760Э «Чура»)
        end
        local bogeys = { ent.FrontBogey, ent.RearBogey }
        for _, b in ipairs(bogeys) do
            if IsValid(b) then
                b.MotorForce = 14000
                b.PneumaticBrakeForce = 45000
                b.DisableParking = true
                b.ParkingBrakePressure = 0
                b.BrakeCylinderPressure = 3.5
                b.MotorPower = 0
            end
        end

        wagons[i] = ent
        lastEnt = ent
        lastRot = rot
    end

    -- Very gentle coupling nudge right after RerailTrain's 1.0s solid-reset unfreezes physics (never rams cars off rails!)
    timer.Simple(1.25, function()
        local lead = wagons[1]
        if not IsValid(lead) then return end
        local fwd = lead:GetAngles():Forward()
        for i = 2, #wagons do
            local w = wagons[i]
            if not IsValid(w) then continue end
            for _, b in ipairs({ w.FrontBogey, w.RearBogey }) do
                if IsValid(b) then
                    b.DisableParking = true
                    b.ParkingBrakePressure = 0
                    b.BrakeCylinderPressure = 0
                    b.Reversed = (b:GetAngles():Forward():Dot(fwd) > 0)
                    b.MotorPower = 0.22
                end
            end
        end
    end)

    -- Guarantee rock-solid coupling: if any adjacent couplers didn't auto-latch, call Couple() directly!
    timer.Simple(2.5, function()
        for i = 1, #wagons - 1 do
            local w1, w2 = wagons[i], wagons[i + 1]
            if not IsValid(w1) or not IsValid(w2) then continue end
            local c1 = w1.RearCouple
            local c2 = (i + 1 == #wagons) and w2.RearCouple or w2.FrontCouple
            if IsValid(c1) and IsValid(c2) and not IsValid(c1.CoupledBogey) and c1.Couple then
                pcall(function() c1:Couple(c2) end)
            end
        end
    end)

    local train = {
        id = routeNum,
        isReal = true,
        kind = kind,
        profile = { Name = displayName, WagonLengthMeters = 18.6 },
        routeIndex = routeIdx,
        route = route,
        dir = route.dir,
        x = startX,
        speed = 0,
        wagons = wagons,
        state = "coupling",
        stateTimer = CurTime() + 3.4,
        currentStation = nil,
        lastStationIdx = nil,
        incidentType = MT.INCIDENT_NONE,
        incidentEnd = 0,
    }

    timer.Simple(1.8, function()
        if not train.removed then
            SetupRealTrainSystems(train)
        end
    end)

    table.insert(MT.RealTrains, train)
    return train
end

--------------------------------------------------------------------------------
-- Physical Bogey Drive Controller
--------------------------------------------------------------------------------
local function ApplyBogeyDrive(train, targetMS, emergencyBrake)
    local curMS = train.speed or 0
    local err = targetMS - curMS
    local motorPower = 0
    local brakeCyl = 0

    local lead = train.wagons[1]
    if not IsValid(lead) then return end
    local fwdZ = lead:GetAngles():Forward().z -- positive fwdZ = climbing uphill!
    local uphillBoost = (fwdZ > 0.012) and math.Clamp(fwdZ * 10.0, 0, 0.35) or 0

    if emergencyBrake then
        motorPower = 0
        brakeCyl = 3.8
        train.accelRamp = 0
    elseif targetMS <= 0.1 and curMS < 0.6 then
        -- Hold firmly once nearly stopped (no squeal at 0 km/h)
        motorPower = 0
        brakeCyl = 2.6
        train.accelRamp = 0
    elseif targetMS <= 0.1 then
        -- Smooth progressive final stop (no violent emergency slam!)
        motorPower = 0
        brakeCyl = math.Clamp(curMS * 0.85, 1.4, 3.0)
        train.accelRamp = 0
    elseif err > ((targetMS < 2.5) and 0.15 or 0.35) then
        -- Smooth, crisp Moscow Metro acceleration (~1.0 m/s²), with automatic uphill grade boost so trains never sluggishly crawl out of stations!
        train.accelRamp = math.min(1, (train.accelRamp or 0) + 0.18)
        local maxPwr = (targetMS < 2.5) and (0.45 + uphillBoost * 0.5) or (((curMS < 3.0) and 0.90 or 0.80) + uphillBoost)
        maxPwr = math.min(maxPwr, 1.0)
        local rawPower = math.Clamp(err * 0.18 + uphillBoost * 0.6, 0.16, maxPwr)
        motorPower = rawPower * (0.40 + 0.60 * train.accelRamp)
        brakeCyl = 0
    elseif err < ((targetMS < 2.8) and -0.10 or -0.20) then
        -- Closed-loop service braking with plenty of headroom (up to 3.0 bar, smoothly rate-limited) so heavy trains NEVER fall behind the braking curve!
        motorPower = 0
        if targetMS < 2.8 then
            brakeCyl = math.Clamp((-err) * 1.15, 0.60, 3.0)
        else
            local maxCyl = (targetMS < 7.0) and 2.8 or 2.4
            brakeCyl = math.Clamp((-err) * 0.75, 0.40, maxCyl)
        end
        train.accelRamp = 0
    else
        motorPower = (targetMS < 1.0) and 0.02 or 0.04
        brakeCyl = 0
    end

    -- Rate-limit motor & brake transitions so server micro-stutters NEVER slam Havok bogeys off the rails!
    local prevM = train.smoothMotorPower or 0
    local prevB = train.smoothBrakeCyl or 0
    local maxStepM = (motorPower > prevM) and 0.07 or 0.14
    local maxStepB = emergencyBrake and 0.45 or ((brakeCyl > prevB) and 0.25 or 0.28)
    motorPower = math.Clamp(motorPower, prevM - maxStepM, prevM + maxStepM)
    brakeCyl   = math.Clamp(brakeCyl,   prevB - maxStepB, prevB + maxStepB)
    train.smoothMotorPower = motorPower
    train.smoothBrakeCyl   = brakeCyl

    local lead = train.wagons[1]
    if not IsValid(lead) then return end
    local travelFwd = lead:GetAngles():Forward()
    local speedKMH = curMS * 3.6

    -- Physically move the cab controller handle (KV765 / KV) so NPC visibly drives the train!
    local desiredKV = 4 -- 0 (coast)
    if emergencyBrake or brakeCyl >= 2.2 then
        desiredKV = 7 -- full brake
    elseif brakeCyl >= 1.2 then
        desiredKV = 6 -- T2
    elseif brakeCyl >= 0.4 then
        desiredKV = 5 -- T1
    elseif motorPower >= 0.65 then
        desiredKV = 1 -- X3
    elseif motorPower >= 0.35 then
        desiredKV = 2 -- X2
    elseif motorPower >= 0.12 then
        desiredKV = 3 -- X1
    end
    if (train.lastKVPos ~= desiredKV or (lead.Panel and lead.Panel.Controller ~= nil)) and CurTime() >= (train.nextKVChange or 0) then
        local map717 = { 3, 2, 1, 0, -1, -2, -3 }
        local kvTarget = map717[desiredKV] or 0
        if lead.Panel and lead.Panel.Controller ~= nil and train.kind ~= "chura" then
            local cur = math.Round(lead.Panel.Controller or 0)
            if cur ~= kvTarget then
                train.nextKVChange = CurTime() + 0.28
                pcall(function()
                    if cur < kvTarget then
                        lead:TriggerInput("PanelKVUp", 1)
                        lead:TriggerInput("PanelKVUp", 0)
                    else
                        lead:TriggerInput("PanelKVDown", 1)
                        lead:TriggerInput("PanelKVDown", 0)
                    end
                end)
            end
            train.lastKVPos = desiredKV
        else
            train.lastKVPos = desiredKV
            train.nextKVChange = CurTime() + 0.75
            pcall(function()
                if train.kind == "chura" then
                    lead:TriggerInput("KV765Set" .. desiredKV, 1)
                elseif lead.KV then
                    lead.KV:TriggerInput("ControllerSet", kvTarget)
                else
                    lead:TriggerInput("KVSet", kvTarget)
                end
            end)
        end
    end

    -- Smooth VVVF async audio targets (applied every tick inside w.Think wrapper — zero stutter!)
    local isDriving = (motorPower > 0.10 and speedKMH > 1.0)
    local isElecBraking = (not isDriving and brakeCyl > 0.35 and speedKMH > 4.0)
    local tgtState = (isDriving or isElecBraking) and 0.85 or 0
    local tgtCurr = isDriving and math.Clamp(motorPower * 0.75, 0.15, 0.85)
        or (isElecBraking and math.Clamp(brakeCyl / 2.2, 0.2, 0.75) or 0)
    train.smoothAsyncState = Lerp(0.45, train.smoothAsyncState or 0, tgtState)
    train.smoothAsyncCurr  = Lerp(0.45, train.smoothAsyncCurr or 0, tgtCurr)

    -- Gentle, tickrate-stable bogey forces (never over-multiply on 22-tick Havok steps!)
    local tickScale = math.Clamp(engine.TickInterval() * 66, 1.0, 2.5)
    local isChura = (train.kind == "chura")
    local mForce = isChura and (20000 * math.min(tickScale, 1.75)) or (12500 * math.min(tickScale, 1.35))
    local bForce = isChura and (105000 * math.min(tickScale, 1.5)) or (76000 * math.min(tickScale, 1.35))

    for i = 1, #train.wagons do
        local w = train.wagons[i]
        if not IsValid(w) then continue end
        w.IgnoreEngine = true
        for _, b in ipairs({ w.FrontBogey, w.MiddleBogey, w.RearBogey }) do
            if IsValid(b) then
                b.MotorForce = mForce
                b.PneumaticBrakeForce = bForce
                b.DisableParking = true
                b.ParkingBrakePressure = 0
                b.BrakeCylinderPressure_dPdT = 0
                b.Reversed = (b:GetAngles():Forward():Dot(travelFwd) > 0)
                b.MotorPower = motorPower
                b.BrakeCylinderPressure = brakeCyl
                if motorPower > 0.1 and curMS < 1.0 then
                    local phys = b:GetPhysicsObject()
                    if IsValid(phys) and phys:IsAsleep() then phys:Wake() end
                end
            end
        end
    end
end

local function IsTrainDerailed(train)
    if not train or not train.wagons then return false end
    local r = train.route
    for i, w in ipairs(train.wagons) do
        if IsValid(w) then
            local ang = w:GetAngles()
            if math.abs(ang.r) > 18 or math.abs(ang.p) > 20 then
                return true
            end
            -- Catch flat sideways derailments (even while moving!): measure PERPENDICULAR offset from track centerline
            if i == 1 and r and r.path and train.x and Metrostroi and Metrostroi.GetTrackPosition then
                local tp, td = Metrostroi.GetTrackPosition(r.path, math.Clamp(train.x, 10, (r.length or 1000) - 10))
                if tp and td then
                    local wp = w:GetPos()
                    local right = Vector(-td.y, td.x, 0)
                    local rl = right:Length2D()
                    if rl > 0.001 then
                        local lat = math.abs((wp.x - tp.x) * (right.x / rl) + (wp.y - tp.y) * (right.y / rl))
                        if lat > 65 then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

local lastDerailAnnounce = 0

-- Prevent players from sitting on top of the AI driver in DriverSeat
hook.Add("CanPlayerEnterVehicle", "MetrostroiAITraffic_BlockDriverSeat", function(ply, veh)
    if not IsValid(veh) then return end
    local parent = veh:GetParent()
    if IsValid(parent) and parent.IsAITraffic and parent.DriverSeat == veh then
        return false
    end
end)

local function GetCurveSpeedLimitKMH(train, maxKMH)
    local now = CurTime()
    if train._cachedCurveKMH and now < (train._nextCurveCheck or 0) then
        return train._cachedCurveKMH
    end
    train._nextCurveCheck = now + 0.30

    local lim = maxKMH
    local r = train.route
    if r and r.path and train.x and Metrostroi and Metrostroi.GetTrackPosition then
        local len = r.length or 1000
        local x0 = math.Clamp(train.x, 20, len - 20)
        local x1 = math.Clamp(train.x + (train.dir or 1) * 35, 20, len - 20)
        local x2 = math.Clamp(train.x + (train.dir or 1) * 85, 20, len - 20)
        local x3 = math.Clamp(train.x + (train.dir or 1) * 135, 20, len - 20)
        local _, d0 = Metrostroi.GetTrackPosition(r.path, x0)
        local _, d1 = Metrostroi.GetTrackPosition(r.path, x1)
        local _, d2 = Metrostroi.GetTrackPosition(r.path, x2)
        local _, d3 = Metrostroi.GetTrackPosition(r.path, x3)
        if d0 and d1 and d2 and d3 then
            local v0 = Vector(d0.x, d0.y, 0):GetNormalized()
            local v1 = Vector(d1.x, d1.y, 0):GetNormalized()
            local v2 = Vector(d2.x, d2.y, 0):GetNormalized()
            local v3 = Vector(d3.x, d3.y, 0):GetNormalized()
            local a1 = math.deg(math.acos(math.Clamp(v0:Dot(v1), -1, 1)))
            local a2 = math.deg(math.acos(math.Clamp(v0:Dot(v2), -1, 1)))
            local a3 = math.deg(math.acos(math.Clamp(v1:Dot(v3), -1, 1)))
            if a1 > 26 or a2 > 54 then
                lim = math.min(lim, 45)
            elseif a1 > 18 or a3 > 48 then
                lim = math.min(lim, 50)
            elseif a1 > 13 or a2 > 38 then
                lim = math.min(lim, 58)
            end
        end
    end

    train._cachedCurveKMH = lim
    return lim
end

util.AddNetworkString("MetrostroiTraffic_TabSync")

local function BroadcastTabData(jsonStr)
    MT._lastTabJSON = jsonStr or ""
    net.Start("MetrostroiTraffic_TabSync")
        net.WriteString(MT._lastTabJSON)
    net.Broadcast()
end

hook.Add("PlayerInitialSpawn", "MetrostroiTraffic_SyncTabOnJoin", function(ply)
    timer.Simple(3, function()
        if IsValid(ply) and MT._lastTabJSON and MT._lastTabJSON ~= "" then
            net.Start("MetrostroiTraffic_TabSync")
                net.WriteString(MT._lastTabJSON)
            net.Send(ply)
        end
    end)
end)

function MT.ThinkRealTrains()
    if #MT.RealTrains == 0 then
        if MT._hadTabData then
            MT._hadTabData = false
            BroadcastTabData("")
        end
        return
    end
    local now = CurTime()
    -- Run AI driver logic at 10 Hz (0.10s) instead of 66 Hz: 6.6x less main-thread CPU & zero LuaJIT GC spikes!
    if now < (MT.NextRealThink or 0) then return end
    MT.NextRealThink = now + 0.10

    for idx = #MT.RealTrains, 1, -1 do
        local train = MT.RealTrains[idx]
        local head = train.wagons[1]
        if train.removed or not IsValid(head) then
            MT.RemoveRealTrain(train)
            table.remove(MT.RealTrains, idx)
            continue
        end

        -- Read real physical position on track & real velocity
        local posData = Metrostroi.TrainPositions and Metrostroi.TrainPositions[head]
        if posData and posData[1] then
            train.x = posData[1].x
        end
        local velMS = head:GetVelocity():Dot(head:GetAngles():Forward()) * 0.01905
        train.speed = math.max(0, velMS)

        -- Update smart LOD proximity flag every 0.25s (7500u ~ 140m radius around any player)
        if now >= (train.nextNearCheck or 0) then
            train.nextNearCheck = now + 0.25
            local hPos = head:GetPos()
            local tPos = IsValid(train.wagons[#train.wagons]) and train.wagons[#train.wagons]:GetPos() or hPos
            local near = false
            for _, ply in ipairs(player.GetAll()) do
                if IsValid(ply) then
                    local pPos = ply:GetPos()
                    if pPos:DistToSqr(hPos) < (7500 * 7500) or pPos:DistToSqr(tPos) < (7500 * 7500) then
                        near = true
                        break
                    end
                end
            end
            train.isNearPlayer = near
        end

        -- Incident expiry
        if train.incidentType ~= MT.INCIDENT_NONE and now >= train.incidentEnd then
            train.incidentType = MT.INCIDENT_NONE
            train.incidentEnd = 0
            if train.state == "incident" then train.state = "running" end
            MT.BroadcastDispatcher(string.format("Состав №%d — неисправность устранена, возобновляет движение.", train.id), false)
        end

local function EnsureRealRespawn(rIdx, sx, fixedId)
    if MT.SpawnRealTrain(rIdx, sx, nil, fixedId) then return end
    timer.Simple(15, function()
        if not MT.ConVars or not MT.ConVars.Enabled:GetBool() then return end
        local want = MT.ConVars.Count:GetInt()
        if #MT.RealTrains < want then
            EnsureRealRespawn(rIdx, sx, fixedId)
        end
    end)
end

        -- Clean derailment cleanup: if a train ever derails, stop it and remove/respawn after 30s with the same route number
        if train.state == "derailed" then
            ApplyBogeyDrive(train, 0, true)
            if now >= (train.stateTimer or 0) then
                local rIdx = train.routeIndex
                local r = train.route
                local rawX = (r.dir == 1) and (r.minX + 160) or (r.maxX - 160)
                local sx = MT.FindSafeStraightSpawnX and MT.FindSafeStraightSpawnX(r, rawX, #train.wagons) or rawX
                local oldId = train.id
                MT.RemoveRealTrain(train)
                table.remove(MT.RealTrains, idx)
                EnsureRealRespawn(rIdx, sx, oldId)
            end
            continue
        elseif train.state ~= "coupling" then
            if IsTrainDerailed(train) then
                train.derailSince = train.derailSince or now
                if (now - train.derailSince) >= 2.0 then
                    ApplyBogeyDrive(train, 0, true)
                    train.state = "derailed"
                    train.stateTimer = now + 30
                    continue
                end
            else
                train.derailSince = nil
            end
        end

        if train.state == "coupling" then
            if now >= train.stateTimer then
                ApplyBogeyDrive(train, 0, false)
                train.state = "running"
            end

        elseif train.state == "incident" then
            ApplyBogeyDrive(train, 0, true)

        elseif train.state == "stopping_at_station" then
            -- Smooth progressive service stop right at the stop marker (no violent emergency slam!)
            ApplyBogeyDrive(train, 0, false)
            if train.speed < 0.15 or now >= train.stateTimer then
                PlayPneumaticRelease(train)
                train.state = "stopped_opening"
                train.stateTimer = now + 0.65
            end

        elseif train.state == "stopped_opening" then
            -- Brief 0.6s pause after full stop before opening doors (just like a real driver)
            ApplyBogeyDrive(train, 0, false)
            if now >= train.stateTimer then
                local st = train.currentStation
                if st then
                    -- Dynamically detect exact platform side (left OR right!) from real lead car orientation
                    local side = st.side or "left"
                    if IsValid(st.ent) and IsValid(head) then
                        local toPlat = (st.ent:GetPos() - head:GetPos()):Dot(head:GetAngles():Right())
                        side = (toPlat >= 0) and "right" or "left"
                        st.side = side
                    end
                    SetRealDoors(train, side == "left", side == "right")
                    hook.Run("MetrostroiTraffic_TrainArrived", train, st)
                end
                train.state = "boarding"
                train.doorObstacleRetries = 0
                train.stateTimer = now + GetServerStationDwell()
            end

        elseif train.state == "boarding" then
            ApplyBogeyDrive(train, 0, false)
            if train.incidentType == MT.INCIDENT_NONE and now >= train.stateTimer then
                -- Stage 1 of departure: play ASNP "Осторожно, двери закрываются!" ~2.5s BEFORE closing doors!
                if MT.PlayStationAnnouncement and train.currentStation and now >= (train.nextAnnounceTime or 0) then
                    SyncTrainASNPStation(train, train.currentStation, false)
                    train.nextAnnounceTime = now + 8.5
                    MT.PlayStationAnnouncement(train, train.currentStation, true)
                end
                train.state = "announcing_depart"
                train.stateTimer = now + 2.5
            end

        elseif train.state == "announcing_depart" then
            -- Doors remain OPEN while the departure announcement plays (~2.5s)
            ApplyBogeyDrive(train, 0, false)
            if now >= train.stateTimer then
                SetRealDoors(train, false, false)
                train.state = "closing_doors"
                train.closeStartTime = now
                train.stateTimer = now + 3.4 -- minimum physical door close time
            end

        elseif train.state == "closing_doors" then
            ApplyBogeyDrive(train, 0, false)
            -- Real obstacle / stuck-person check: if anyone is in a doorway, re-open!
            if now > (train.closeStartTime or 0) + 0.6 and IsAnyoneBlockingDoors(train) then
                local st = train.currentStation
                if st then
                    SetRealDoors(train, st.side == "left", st.side == "right")
                end
                train.doorObstacleRetries = (train.doorObstacleRetries or 0) + 1
                if train.doorObstacleRetries == 2 then
                    MT.BroadcastDispatcher(string.format(
                        "Состав №%d на станции «%s»: пассажиры, освободите дверной проём! Двери не закрываются.",
                        train.id, st and st.name or "станция"
                    ), false)
                end
                train.state = "door_obstacle"
                train.stateTimer = now + 3.5
                continue
            end

            -- Wait until minimum close time elapsed AND all doors on ALL wagons are physically closed
            local minDone = (now >= train.stateTimer)
            local maxTimeout = (now >= (train.closeStartTime or now) + 8.5)
            if (minDone and AreAllDoorsClosed(train)) or maxTimeout then
                train.state = "door_check"
                train.stateTimer = now + 1.2 -- 1.2s LSD control-lamp verification pause before departing
            end

        elseif train.state == "door_obstacle" then
            -- Doors were re-opened because someone was stuck; wait 3.5s, re-announce, then close again
            ApplyBogeyDrive(train, 0, false)
            if now >= train.stateTimer then
                if MT.PlayStationAnnouncement and train.currentStation and now >= (train.nextAnnounceTime or 0) then
                    SyncTrainASNPStation(train, train.currentStation, false)
                    train.nextAnnounceTime = now + 8.5
                    MT.PlayStationAnnouncement(train, train.currentStation, true)
                end
                train.state = "announcing_depart"
                train.stateTimer = now + 2.2
            end

        elseif train.state == "door_check" then
            -- All doors closed: hold brakes for 1.2s (LSD green lamp check), trigger interval clocks, then go!
            ApplyBogeyDrive(train, 0, false)
            if now >= train.stateTimer then
                if MT.TriggerNearbyIntervalClocks and IsValid(head) then
                    MT.TriggerNearbyIntervalClocks(head:GetPos())
                end
                if train.currentStation then
                    hook.Run("MetrostroiTraffic_TrainDeparted", train, train.currentStation)
                end
                -- Pneumatic brake release hiss ("сифон") + occasional short departure typhon
                PlayPneumaticRelease(train)
                if math.random() < 0.25 then
                    PlayTrainHorn(train, 0.35)
                end
                train.state = "running"
            end

        elseif train.state == "turnback" then
            ApplyBogeyDrive(train, 0, false)
            if now >= train.stateTimer then
                -- Respawn cleanly on the opposite track terminal
                local nextRoute = (#MT.Routes >= 2) and ((train.routeIndex == 1) and 2 or 1) or 1
                local nr = MT.Routes[nextRoute]
                local rawX = (nr.dir == 1) and (nr.minX + 160) or (nr.maxX - 160)
                local sx = MT.FindSafeStraightSpawnX and MT.FindSafeStraightSpawnX(nr, rawX, #train.wagons) or rawX
                local oldId = train.id
                MT.RemoveRealTrain(train)
                table.remove(MT.RealTrains, idx)
                EnsureRealRespawn(nextRoute, sx, oldId)
                continue
            end

        else
            -- Running physically along track!
            local maxKMH = MT.ConVars.MaxSpeed:GetFloat()
            local sigKMH = MT.GetSignalSpeedLimitKMH(train)
            -- Drive comfortably below the ARS limit (e.g. 64 km/h under 70, 74 under 80) + auto slow-down for curves!
            local cruiseSigKMH = (sigKMH > 25) and (sigKMH - 6) or sigKMH
            local curveKMH = GetCurveSpeedLimitKMH(train, maxKMH)
            local targetMS = math.min(maxKMH, cruiseSigKMH, curveKMH) / 3.6

            -- Distance to any train ahead (AI or player)
            local distAhead = MT.GetDistanceToTrainAhead(train)
            local safeGap = distAhead - 65
            if safeGap <= 0 then
                targetMS = 0
            elseif safeGap < 280 then
                targetMS = math.min(targetMS, math.sqrt(2 * 0.75 * safeGap))
            end

            -- Physical red light signal (semaphore) ahead: smooth braking to stop ~6-7m BEFORE the red signal
            -- (train.x is the center of the lead car, nose protrudes ~9.5m ahead -> stop train.x at 17m!)
            local redDist, redName, redInvation, redSig = MT.GetNextRedSignal(train)
            local stoppingForRed = false
            train.waitingRedSignal = nil
            if redDist then
                if redInvation then
                    -- Permissive blinking white signal (ПС): pass cautiously at <= 20 km/h
                    targetMS = math.min(targetMS, 20 / 3.6)
                    train.redWaitStart = nil
                elseif redDist <= 17.0 then
                    targetMS = 0
                    stoppingForRed = true
                    train.waitingRedSignal = redName
                else
                    local redTarget = math.sqrt(2 * 0.30 * math.max(0, redDist - 16.5))
                    targetMS = math.min(targetMS, redTarget)
                    if redDist < 28 then train.waitingRedSignal = redName end
                end
            else
                train.redWaitStart = nil
            end

            -- Dead ARS-0 blind-spot recovery: if ARS reads 0 while there is NO red signal and NO train ahead,
            -- creep forward cautiously at 20 km/h after 3s so the train never freezes and queues traffic behind it!
            if sigKMH == 0 and not stoppingForRed and not redDist and safeGap > 120 then
                train.arsZeroSince = train.arsZeroSince or now
                if (now - train.arsZeroSince) >= 3.0 then
                    targetMS = math.max(targetMS, 20 / 3.6)
                end
            else
                train.arsZeroSince = nil
            end

            -- Auto-open closed route signal (like !sopen) silently ONLY if the track ahead is clear
            -- and no player train is AHEAD of / on the switch (ignore player trains waiting BEHIND us!)
            if stoppingForRed and train.speed < 0.6 and IsValid(redSig) then
                train.redWaitStart = train.redWaitStart or now
                if (now - train.redWaitStart) >= 3.0 and now >= (train.nextDispCall or 0) then
                    local function IsPlayerTrainBlockingAhead(sig)
                        if not IsValid(sig) or not IsValid(head) then return false end
                        local sp = sig:GetPos()
                        local fwd = head:GetAngles():Forward()
                        for trEnt in pairs(Metrostroi.SpawnedTrains or {}) do
                            if IsValid(trEnt) and not trEnt.IsAITraffic then
                                local delta = trEnt:GetPos() - sp
                                if delta:LengthSqr() < (8400 * 8400) and delta:Dot(fwd) > -400 then
                                    return true
                                end
                            end
                        end
                        return false
                    end

                    if safeGap > 220 and not IsPlayerTrainBlockingAhead(redSig) then
                        train.nextDispCall = now + 20
                        redSig.Close = false
                        local bestRoute = nil
                        if istable(redSig.Routes) then
                            -- Prefer a straight main-line route (no diverging '-' switches)
                            for k, r in ipairs(redSig.Routes) do
                                if r.NextSignal and r.NextSignal ~= "" and r.NextSignal ~= "X" and not r.Emer then
                                    if not (isstring(r.Switches) and string.find(r.Switches, "-", 1, true)) then
                                        bestRoute = k
                                        break
                                    end
                                end
                            end
                            -- Fallback: first non-emergency route
                            if not bestRoute then
                                for k, r in ipairs(redSig.Routes) do
                                    if r.NextSignal and r.NextSignal ~= "" and r.NextSignal ~= "X" and not r.Emer then
                                        bestRoute = k
                                        break
                                    end
                                end
                            end
                        end
                        if bestRoute and redSig.OpenRoute then
                            pcall(function() redSig:OpenRoute(bestRoute) end)
                        end
                        -- Fallback: if signal stays red after 4s and track ahead is still clear of player trains, allow cautious pass
                        local sigRef = redSig
                        timer.Simple(4, function()
                            if train.removed or not IsValid(head) then return end
                            if IsValid(sigRef) and (sigRef.Red or sigRef.Close or sigRef.Occupied) then
                                if not IsPlayerTrainBlockingAhead(sigRef) then
                                    sigRef.InvationSignal = true
                                    sigRef.AutostopOverride = true
                                    timer.Simple(25, function()
                                        if IsValid(sigRef) then
                                            sigRef.InvationSignal = false
                                            sigRef.AutostopOverride = nil
                                        end
                                    end)
                                end
                            end
                        end)
                    else
                        train.nextDispCall = now + 5
                    end
                end
            end

            -- Diverging switch protection (handles blue/ARS-only route signals like ZN194 where a switch is thrown off-route!):
            -- If a switch ahead on our main path is thrown to AlternateTrack, safely align it straight if no player/train uses it,
            -- and brake before the switch until the blades finish moving so the train NEVER enters the wrong track.
            do
                local rPath = train.route and train.route.path
                if rPath and train.x then
                    local bestSw, bestSwDist = nil, 185
                    for _, sw in ipairs(ents.FindByClass("gmod_track_switch")) do
                        if not IsValid(sw) or not sw.AlternateTrack then continue end
                        local tp = sw.TrackPosition
                        if not tp or tp.path ~= rPath then continue end
                        local d = (tp.x - train.x) * (train.dir or 1)
                        if d > 8 and d < bestSwDist then
                            bestSwDist = d
                            bestSw = sw
                        end
                    end

                    if IsValid(bestSw) then
                        -- Hold/brake before the diverging switch until it aligns straight
                        if bestSwDist <= 26 then
                            targetMS = 0
                        else
                            targetMS = math.min(targetMS, math.sqrt(2 * 0.55 * math.max(0, bestSwDist - 24)))
                        end

                        if now >= (train.nextSwitchFix or 0) then
                            train.nextSwitchFix = now + 3.0
                            local swPos = bestSw:GetPos()
                            local fwd = head:GetAngles():Forward()
                            local swBusy = false
                            for trEnt in pairs(Metrostroi.SpawnedTrains or {}) do
                                if not IsValid(trEnt) then continue end
                                -- Ignore our own wagons
                                local isMine = false
                                for _, mw in ipairs(train.wagons) do
                                    if mw == trEnt then isMine = true; break end
                                end
                                if isMine then continue end

                                local delta = trEnt:GetPos() - swPos
                                local dSqr = delta:LengthSqr()
                                if dSqr < (2200 * 2200) then
                                    swBusy = true
                                    break
                                elseif not trEnt.IsAITraffic and dSqr < (6000 * 6000) and delta:Dot(fwd) > -400 then
                                    swBusy = true
                                    break
                                end
                            end

                            if not swBusy then
                                local swName = bestSw.Name or ""
                                local openedViaSig = false
                                if swName ~= "" then
                                    for _, sig in ipairs(ents.FindByClass("gmod_track_signal")) do
                                        if not IsValid(sig) or not istable(sig.Routes) or not sig.OpenRoute then continue end
                                        local sp = sig.TrackPosition
                                        if not sp or sp.path ~= rPath then continue end
                                        local sDist = (bestSw.TrackPosition.x - sp.x) * (train.dir or 1)
                                        if sDist < -15 or sDist > 120 then continue end
                                        for k, rt in ipairs(sig.Routes) do
                                            if not rt.Emer and isstring(rt.Switches)
                                                and string.find(rt.Switches, swName .. "+", 1, true)
                                                and not string.find(rt.Switches, "-", 1, true) then
                                                sig.Close = false
                                                pcall(function() sig:OpenRoute(k) end)
                                                openedViaSig = true
                                                break
                                            end
                                        end
                                        if openedViaSig then break end
                                    end
                                end
                                if not openedViaSig and bestSw.SendSignal then
                                    pcall(function()
                                        bestSw:SendSignal("main", 2)
                                        bestSw:SendSignal("main", 1)
                                    end)
                                end
                            end
                        end
                    end
                end
            end

            -- Live driver reaction: person standing on tracks ahead -> long typhon + emergency brake!
            if IsPlayerOnTrackAhead(train) then
                if (train.lastTrackWarn or 0) < now - 6 then
                    train.lastTrackWarn = now
                    PlayTrainHorn(train, 1.1)
                    MT.BroadcastDispatcher(string.format(
                        "Внимание! Посторонний на путях перед составом №%d, применено экстренное торможение!",
                        train.id
                    ), true)
                end
                ApplyBogeyDrive(train, 0, true)
                continue
            end

            -- Friendly headlight flash when passing an oncoming player train!
            if (train.lastGreetTime or 0) < now - 15 and train.speed > 5 then
                for _, ply in ipairs(player.GetAll()) do
                    if IsValid(ply) and ply:InVehicle() and ply:GetPos():DistToSqr(head:GetPos()) < (1800 * 1800) then
                        local veh = ply:GetVehicle()
                        if IsValid(veh) and veh:GetAngles():Forward():Dot(head:GetAngles():Forward()) < -0.5 then
                            train.lastGreetTime = now
                            FlashHeadlightsGreeting(train)
                            if math.random() < 0.4 then PlayTrainHorn(train, 0.32) end
                            break
                        end
                    end
                end
            end

            -- Next station smooth braking + ±2s pre-arrival ASNP announcement + station-entry typhon
            local nextSt, stDist = MT.GetNextStation(train)
            if nextSt then
                -- If server metro is closed (metrostroi_passengers_scale == 0), run reserve pass-through!
                if IsServerMetroClosed() then
                    if stDist <= 65 and stDist > 40 and train.hornStation ~= nextSt.stationIndex then
                        train.hornStation = nextSt.stationIndex
                        PlayTrainHorn(train, 0.65)
                    end
                    if stDist <= 12 then
                        train.lastStationIdx = nextSt.stationIndex
                        if MT.TriggerNearbyIntervalClocks and IsValid(head) then
                            MT.TriggerNearbyIntervalClocks(head:GetPos())
                        end
                    elseif stDist < 120 then
                        targetMS = math.min(targetMS, 40 / 3.6) -- pass station at 40 km/h reserve
                    end
                else
                    -- Occasional station-entry typhon (always if a player is standing near the platform edge!)
                    if stDist <= 85 and stDist > 60 and train.hornStation ~= nextSt.stationIndex then
                        train.hornStation = nextSt.stationIndex
                        local playerNearPlat = false
                        if IsValid(nextSt.ent) then
                            for _, ply in ipairs(player.GetAll()) do
                                if IsValid(ply) and not ply:InVehicle() and ply:GetPos():DistToSqr(nextSt.ent:GetPos()) < (1400 * 1400) then
                                    playerNearPlat = true
                                    break
                                end
                            end
                        end
                        if playerNearPlat or math.random() < 0.35 then
                            PlayTrainHorn(train, 0.45)
                        end
                    end

                    -- Play arrival announcement ~2 seconds (20m) BEFORE full stop
                    if stDist <= 20 and train.announcedArriveStation ~= nextSt.stationIndex then
                        train.announcedArriveStation = nextSt.stationIndex
                        if MT.PlayStationAnnouncement then
                            SyncTrainASNPStation(train, nextSt, true)
                            MT.PlayStationAnnouncement(train, nextSt, false)
                        end
                    end

                    -- Closed-loop precision braking ("ПрОст"): tracks EXACT front nose-to-marker distance (stDist)
                    -- all the way down to 0.40m at ~1.2 km/h so every train stops dead-level with the рейка (±0.2m)!
                    local aBrake = (train.kind == "chura") and 0.38 or 0.30
                    local brakeZone = math.max(360, ((train.speed * train.speed) / (2 * aBrake)) + 90)
                    if (stDist <= 0.40) or (stoppingForRed and train.speed < 0.3 and stDist <= 28 and train.lastStationIdx ~= nextSt.stationIndex) then
                        train.currentStation = nextSt
                        train.lastStationIdx = nextSt.stationIndex
                        train.state = "stopping_at_station"
                        train.stateTimer = now + 5.0
                        ApplyBogeyDrive(train, 0, false)
                        continue
                    elseif stDist <= 12.0 then
                        -- Phase 2: closed-loop proportional glide right up to the stop marker (never overshoots or stops 5m short!)
                        local glideTarget = math.Clamp(stDist * 0.52, 0.32, 3.6)
                        targetMS = math.min(targetMS, glideTarget)
                    elseif stDist < brakeZone then
                        -- Phase 1: smooth deceleration curve into the 12m precision glide window
                        local stTarget = math.sqrt(2 * aBrake * math.max(0, stDist - 0.5))
                        targetMS = math.min(targetMS, stTarget)
                    end
                end
            end

            -- End of line turnback (only trigger AFTER stopping at the terminal station, never mid-platform!)
            local endDist = (train.dir == 1) and (train.route.maxX - train.x) or (train.x - train.route.minX)
            if not nextSt and endDist <= 30 then
                train.state = "turnback"
                train.stateTimer = now + 40
                ApplyBogeyDrive(train, 0, false)
                continue
            elseif not nextSt and endDist < 150 then
                targetMS = math.min(targetMS, math.sqrt(2 * 0.65 * math.max(0, endDist)))
            end

            -- Anti-stuck watchdog (also catches flat sideways bogey derailments where roll stays ~0-4 deg!):
            -- 8s: wake sleeping Havok bogey physics + release brakes
            -- 12s: try in-place Metrostroi.RerailTrain on all wagons
            -- 20s: remove & respawn cleanly on a free station with the same route number
            if targetMS > 2.0 and safeGap > 40 and not stoppingForRed and train.speed < 0.35 then
                train.stuckSince = train.stuckSince or now
                local stuckTime = now - train.stuckSince
                if stuckTime > 8 and not train.stuckWoken then
                    train.stuckWoken = true
                    for _, w in ipairs(train.wagons) do
                        if IsValid(w) then
                            local wp = w:GetPhysicsObject()
                            if IsValid(wp) then wp:Wake() end
                            for _, b in ipairs({ w.FrontBogey, w.RearBogey }) do
                                if IsValid(b) then
                                    b.DisableParking = true
                                    b.ParkingBrakePressure = 0
                                    b.BrakeCylinderPressure = 0
                                    b.MotorPower = 0.95
                                    local bp = b:GetPhysicsObject()
                                    if IsValid(bp) then bp:Wake() end
                                end
                            end
                        end
                    end
                elseif stuckTime > 20 then
                    local rIdx = train.routeIndex
                    local r = train.route
                    local sx = (r.dir == 1) and (r.minX + 120) or (r.maxX - 120)
                    print(string.format("[Metrostroi AI Traffic] Train #%d stuck at x=%.0f for >20s, recovering cleanly.", train.id, train.x))
                    local oldId = train.id
                    MT.RemoveRealTrain(train)
                    table.remove(MT.RealTrains, idx)
                    EnsureRealRespawn(rIdx, sx, oldId)
                    continue
                end
            else
                train.stuckSince = nil
                train.stuckWoken = nil
            end

            ApplyBogeyDrive(train, targetMS, (safeGap < 15 or (stoppingForRed and train.speed > 4.0)) and targetMS == 0)
        end
    end

    -- Broadcast lightweight AI traffic telemetry for MScoreboard Pro (Tab) every 1.0s
    if now >= (MT._nextTabSync or 0) then
        MT._nextTabSync = now + 1.0
        local list = {}
        for _, t in ipairs(MT.RealTrains) do
            local head = t.wagons and t.wagons[1]
            if IsValid(head) then
                local spd = math.floor(head:GetVelocity():Length() * 0.01905 * 3.6 + 0.5)
                local rIdx = t.routeIndex or 1
                local prefix = "[" .. rIdx .. " путь] "
                local loc = prefix .. "Перегон"
                if (t.state == "stopping_at_station" or t.state == "boarding" or t.state == "announcing_depart" or t.state == "closing_doors" or t.state == "door_obstacle" or t.state == "door_check" or t.state == "departing") and t.currentStation then
                    loc = prefix .. (t.currentStation.name or "Станция")
                elseif t.state == "turnback" then
                    loc = prefix .. "Оборот"
                else
                    local nextSt = MT.GetNextStation and MT.GetNextStation(t)
                    local prevSt = nil
                    if nextSt and t.route and t.route.stations then
                        for si, st in ipairs(t.route.stations) do
                            if st == nextSt and si > 1 then
                                prevSt = t.route.stations[si - 1]
                                break
                            end
                        end
                    end
                    if prevSt and nextSt then
                        loc = prefix .. (prevSt.name or "?") .. " - " .. (nextSt.name or "?")
                    elseif nextSt then
                        loc = prefix .. (nextSt.name or "?")
                    elseif t.currentStation then
                        loc = prefix .. (t.currentStation.name or "Конечная")
                    end
                end
                local modelName = t.class or "81-717"
                if modelName == "gmod_subway_81-717_mvm" then modelName = "81-717"
                elseif modelName == "gmod_subway_81-7401" then modelName = "81-740.1 Русич"
                elseif modelName == "gmod_subway_81-7404" then modelName = "81-740.4 Русич"
                else modelName = string.gsub(modelName, "^gmod_subway_", "") end
                list[#list + 1] = {
                    id = t.id or 0,
                    r = rIdx,
                    w = #(t.wagons or {}),
                    m = modelName,
                    s = spd,
                    loc = loc,
                    dm = head:GetNW2String("AIDriverModel", ""),
                }
            end
        end
        MT._hadTabData = (#list > 0)
        BroadcastTabData(#list > 0 and util.TableToJSON(list) or "")
    end
end
