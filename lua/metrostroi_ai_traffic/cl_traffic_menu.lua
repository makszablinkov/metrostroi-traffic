--------------------------------------------------------------------------------
-- Metrostroi AI Traffic - Client Q-Menu Panel & Dispatcher HUD Banner
--------------------------------------------------------------------------------
if not CLIENT then return end

local activeBanner = nil
local voiceQueue = {}
local voicePlaying = false
local activeRadioChannel = nil

local function UrlEncode(str)
    if not str then return "" end
    str = string.gsub(str, "\n", " ")
    str = string.gsub(str, "([^%w %-%_%.%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    str = string.gsub(str, " ", "%%20")
    return str
end

local function PlayNextVoice()
    if voicePlaying or #voiceQueue == 0 then return end
    local cvarOn = GetConVar("metrostroi_traffic_voice")
    if cvarOn and not cvarOn:GetBool() then
        voiceQueue = {}
        return
    end

    local item = table.remove(voiceQueue, 1)
    voicePlaying = true

    local port = GetConVar("metrostroi_traffic_voice_port") and GetConVar("metrostroi_traffic_voice_port"):GetInt() or 18765
    local gender = GetConVar("metrostroi_traffic_voice_gender") and GetConVar("metrostroi_traffic_voice_gender"):GetString() or "male"
    local vol = GetConVar("metrostroi_traffic_voice_vol") and GetConVar("metrostroi_traffic_voice_vol"):GetFloat() or 0.95

    -- Train radio squelch click before voice
    surface.PlaySound("npc/metropolice/vo/on1.wav")

    local cleanText = item.text or ""
    cleanText = string.gsub(cleanText, "№", "номер ")
    cleanText = string.gsub(cleanText, "ст%.", "станции ")
    cleanText = string.gsub(cleanText, "км/ч", "километров в час")
    cleanText = string.gsub(cleanText, "ЧП", "происшествие")

    local url = string.format("http://127.0.0.1:%d/speak.wav?text=%s&voice=%s&alert=%s",
        port, UrlEncode(cleanText), UrlEncode(gender), item.isAlert and "1" or "0")

    timer.Simple(0.22, function()
        sound.PlayURL(url, "noblock", function(ch, errId, errName)
            if IsValid(ch) then
                activeRadioChannel = ch
                ch:SetVolume(math.Clamp(vol, 0.05, 1.5))
                ch:Play()
                local dur = math.Clamp(ch:GetLength() or 4, 1.2, 20)
                timer.Simple(dur + 0.15, function()
                    if IsValid(ch) then ch:Stop() end
                    surface.PlaySound("npc/metropolice/vo/off1.wav")
                    voicePlaying = false
                    PlayNextVoice()
                end)
            else
                voicePlaying = false
                PlayNextVoice()
            end
        end)
    end)
end

local function EnqueueDispatcherVoice(msg, isAlert)
    local cvarOn = GetConVar("metrostroi_traffic_voice")
    if cvarOn and not cvarOn:GetBool() then return end
    if #voiceQueue >= 3 then table.remove(voiceQueue, 1) end
    table.insert(voiceQueue, { text = msg, isAlert = isAlert })
    PlayNextVoice()
end

net.Receive("MetrostroiTraffic_DispatcherMsg", function()
    local msg = net.ReadString()
    local isAlert = net.ReadBool()

    if isAlert then
        chat.AddText(Color(255, 95, 70), "[Диспетчер — ЧП] ", Color(255, 240, 220), msg)
        surface.PlaySound("buttons/blip1.wav")
        activeBanner = {
            text = msg,
            dieTime = CurTime() + 9,
            isAlert = true,
        }
    else
        chat.AddText(Color(90, 200, 255), "[Диспетчер] ", Color(235, 245, 255), msg)
    end

    EnqueueDispatcherVoice(msg, isAlert)
end)

hook.Add("HUDPaint", "MetrostroiAITraffic_DispatcherBanner", function()
    if not activeBanner then return end
    if CurTime() > activeBanner.dieTime then
        activeBanner = nil
        return
    end

    local alpha = math.Clamp((activeBanner.dieTime - CurTime()) * 255, 0, 235)
    local w = math.min(ScrW() - 80, 760)
    local h = 52
    local x = (ScrW() - w) * 0.5
    local y = 26

    draw.RoundedBox(8, x, y, w, h, Color(24, 18, 22, alpha))
    surface.SetDrawColor(235, 75, 55, alpha)
    surface.DrawRect(x, y, 6, h)

    draw.SimpleText("ДИСПЕТЧЕР ЛИНИИ", "DermaDefaultBold", x + 18, y + 8, Color(255, 110, 85, alpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
    draw.SimpleText(activeBanner.text, "DermaDefault", x + 18, y + 27, Color(245, 245, 245, alpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
end)

local function SendTrafficCmd(cmd, arg)
    net.Start("MetrostroiTraffic_Command")
        net.WriteString(cmd or "")
        net.WriteString(arg or "")
    net.SendToServer()
end

hook.Add("PopulateToolMenu", "MetrostroiAITraffic_Menu", function()
    spawnmenu.AddToolMenuOption("Utilities", "Metrostroi", "MetrostroiAITraffic", "AI Трафик", "", "", function(panel)
        panel:ClearControls()

        panel:Help("Автоматический трафик поездов с машинистами, пассажирами, синхронизацией интервальных часов и случайными происшествиями.")

        panel:CheckBox("Включить AI трафик", "metrostroi_traffic_enabled")

        local mcombo = panel:ComboBox("Режим поездов", "metrostroi_traffic_mode")
        mcombo:AddChoice("Настоящие физические (реализм)", "real")
        mcombo:AddChoice("Облегчённые (много поездов)", "lite")

        panel:NumSlider("Количество составов", "metrostroi_traffic_count", 1, 12, 0)
        panel:NumSlider("Вагонов в составе", "metrostroi_traffic_wagons", 3, 8, 0)
        panel:NumSlider("Целевой интервал (сек)", "metrostroi_traffic_interval", 30, 300, 0)
        panel:NumSlider("Макс. скорость (км/ч)", "metrostroi_traffic_max_speed", 30, 85, 0)
        panel:NumSlider("Коррекция высоты (Z)", "metrostroi_traffic_z_offset", -60, 60, 0)

        local combo = panel:ComboBox("Модель поездов", "metrostroi_traffic_model")
        combo:AddChoice("81-717/714 «Номерной» (по умолчанию)", "nomernoy")
        combo:AddChoice("81-760Э «Чура»", "chura")
        combo:AddChoice("Смешанный (Чура + Номерной)", "mix")
        combo:AddChoice("Случайный (из всех установленных)", "random")

        local installed = MetrostroiTraffic.GetInstalledTrains and MetrostroiTraffic.GetInstalledTrains() or {}
        for _, info in ipairs(installed) do
            combo:AddChoice(info.name .. " (" .. string.gsub(info.class, "^gmod_subway_", "") .. ")", info.class)
        end

        local skinTrainBox = panel:ComboBox("Окраска кузова", "metrostroi_traffic_skin_train")
        local skinPassBox  = panel:ComboBox("Окраска салона", "metrostroi_traffic_skin_pass")
        local skinCabBox   = panel:ComboBox("Окраска кабины", "metrostroi_traffic_skin_cab")

        local function ResolveClassForSkins(val)
            val = string.lower(val or "")
            if val == "nomernoy" or val == "" then return "gmod_subway_81-717_mvm" end
            if val == "chura" then return "gmod_subway_81-765e" end
            return val
        end

        local function RefreshSkinCombos(modelVal)
            local cls = ResolveClassForSkins(modelVal)
            local function fill(box, field)
                box:Clear()
                box:AddChoice("Стандартная (по умолчанию)", "")
                local opts = MetrostroiTraffic.GetTrainSkinOptions and MetrostroiTraffic.GetTrainSkinOptions(cls, field) or {}
                for _, o in ipairs(opts) do
                    box:AddChoice(o.label, o.id)
                end
            end
            fill(skinTrainBox, "Texture")
            fill(skinPassBox,  "PassTexture")
            fill(skinCabBox,   "CabTexture")
        end

        local curModel = GetConVar("metrostroi_traffic_model") and GetConVar("metrostroi_traffic_model"):GetString() or "nomernoy"
        RefreshSkinCombos(curModel)

        local origOnSelect = combo.OnSelect
        combo.OnSelect = function(self, idx, val, data)
            if origOnSelect then origOnSelect(self, idx, val, data) end
            RefreshSkinCombos(data or val)
        end

        panel:CheckBox("Пассажиры на станциях", "metrostroi_traffic_passengers")
        panel:CheckBox("Синхронизация с сервером (поток пассажиров)", "metrostroi_traffic_sync_server")
        panel:CheckBox("Случайные происшествия (ЧП)", "metrostroi_traffic_incidents")
        panel:NumSlider("Среднее время между ЧП (сек)", "metrostroi_traffic_incident_rate", 60, 600, 0)
        panel:CheckBox("Сообщения диспетчера в чат", "metrostroi_traffic_chat_alerts")
        panel:CheckBox("Голос диспетчера по рации", "metrostroi_traffic_voice")
        panel:NumSlider("Громкость рации", "metrostroi_traffic_voice_vol", 0.1, 1.5, 2)

        local vcombo = panel:ComboBox("Голос диспетчера", "metrostroi_traffic_voice_gender")
        vcombo:AddChoice("Мужской (Дмитрий)", "male")
        vcombo:AddChoice("Женский (Светлана)", "female")

        local btnSig = panel:Button("Рация: Запросить разрешение на светофор")
        btnSig.DoClick = function()
            SendTrafficCmd("disp_signal", "")
        end

        local btnSit = panel:Button("Рация: Запросить обстановку на линии")
        btnSit.DoClick = function()
            SendTrafficCmd("disp_status", "")
        end

        local btnRespawn = panel:Button("Применить и перезапустить трафик")
        btnRespawn.DoClick = function()
            SendTrafficCmd("respawn", "")
        end

        local btnIncident = panel:Button("Устроить случайное ЧП сейчас")
        btnIncident.DoClick = function()
            SendTrafficCmd("incident", "")
        end

        local btnStatus = panel:Button("Показать статус поездов в чат")
        btnStatus.DoClick = function()
            SendTrafficCmd("status", "")
        end

        panel:Help("Рация (можно диктовать в чат через Hex): «Диспетчер, прошу разрешение на светофор», «Диспетчер, какая обстановка?», «Диспетчер, пригласительный».")
        panel:Help("Команды в чат: !traffic, !traffic count 8, !traffic interval 90, !traffic model chura, !traffic incident, !disp")
    end)
end)

--------------------------------------------------------------------------------
-- Client-Side Smart LOD, Phantom Pneumatic Hiss Mute & Driver Eye Fix
--------------------------------------------------------------------------------
local SILENCED_AI_SOUNDS = {
    "front_isolation", "rear_isolation", "parking_brake", "parking_brake_rel", "parking_brake_en",
    "release", "release1", "release2",
    "rvtb_leak", "rvtb_leak_start", "rvtb_leak_end",
    "valve_brake", "valve_brake_open", "valve_brake_l", "valve_brake_m", "valve_brake_h", "disconnect_valve",
    "emer_brake", "emer_brake_open", "emer_brake2",
    "crane013_release", "crane013_brake", "crane013_brake2", "crane013_brake_l",
    "crane334_brake", "crane334_brake_reflection", "crane334_brake_slow",
    "crane334_release", "crane334_release_2", "crane334_brake_low", "crane334_brake_high",
    "crane334_brake_2", "crane334_brake_eq_low", "crane334_brake_eq_high",
    "pneumo_disconnect1", "pneumo_disconnect2", "pneumo_TL_open", "pneumo_BL_disconnect", "pneumo_TL_disconnect",
    "brake", "brake_f", "brake_b", "PN2end",
    "epk_brake", "pneumo_TL", "pneumo_BL", "rt2",
    "ring_ppz", "ring_call", "ring", "ring_old", "ars_ring",
    "ring2", "ring3", "ring4", "ring5", "ring6",
}
local SILENCED_AI_SET = {}
for _, sName in ipairs(SILENCED_AI_SOUNDS) do SILENCED_AI_SET[sName] = true end

-- Clientside C_BaseFlex drivers keyed by EntIndex (NEVER by Entity userdata, which breaks cleanup when NULL!)
local ClientDrivers = {} -- [entIndex] = { head = Entity, cs = ClientsideModel, localPos = Vector, mdl = string }

local function PoseDriverArms(cs)
    -- Lower arms so hands rest naturally near controller/lap instead of clipping through the ARS panel
    local boneTweaks = {
        ["ValveBiped.Bip01_L_UpperArm"] = Angle(-10, 22, -18),
        ["ValveBiped.Bip01_R_UpperArm"] = Angle(10, 22, 18),
        ["ValveBiped.Bip01_L_Forearm"]  = Angle(0, -18, 0),
        ["ValveBiped.Bip01_R_Forearm"]  = Angle(0, -18, 0),
        ["ValveBiped.Bip01_Head1"]      = Angle(0, -4, 0),
    }
    for bName, ang in pairs(boneTweaks) do
        local bId = cs:LookupBone(bName)
        if bId and bId >= 0 then
            cs:ManipulateBoneAngles(bId, ang)
        end
    end
end

local function RemoveClientDriver(idx)
    local rec = ClientDrivers[idx]
    if rec then
        if IsValid(rec.cs) then rec.cs:Remove() end
        ClientDrivers[idx] = nil
    end
end

local function EnsureClientDriver(head)
    if not IsValid(head) or head:IsDormant() then return end
    local mdl = head:GetNW2String("AIDriverModel", "")
    if mdl == "" then return end
    local idx = head:EntIndex()
    if idx <= 0 then return end

    local rec = ClientDrivers[idx]
    if rec and rec.head == head and IsValid(rec.cs) and rec.mdl == mdl then return end
    RemoveClientDriver(idx)

    local cs = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
    if not IsValid(cs) then return end
    local seq = cs:LookupSequence("sit_rollercoaster")
    if not seq or seq < 0 then seq = cs:LookupSequence("drive_jeep") end
    if not seq or seq < 0 then seq = cs:LookupSequence("idle_all_01") end
    if seq and seq >= 0 then
        cs:ResetSequence(seq)
        cs:SetCycle(0.5)
    end
    PoseDriverArms(cs)
    ClientDrivers[idx] = {
        head = head,
        cs = cs,
        mdl = mdl,
        localPos = head:GetNW2Vector("AIDriverLocalPos", Vector(0, 0, 0)),
    }
end

hook.Add("EntityRemoved", "MetrostroiAITraffic_CleanupDriver", function(ent)
    if not IsValid(ent) then return end
    RemoveClientDriver(ent:EntIndex())
end)

hook.Add("PreDrawOpaqueRenderables", "MetrostroiAITraffic_UpdateDrivers", function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end
    local lpPos = lp:GetPos()
    for idx, rec in pairs(ClientDrivers) do
        local head = rec.head
        if not IsValid(head) or head:IsDormant() or head:GetNW2String("AIDriverModel", "") == "" then
            RemoveClientDriver(idx)
        elseif IsValid(rec.cs) then
            local cs = rec.cs
            if head:GetPos():DistToSqr(lpPos) > (3500 * 3500) then
                cs:SetNoDraw(true)
            else
                cs:SetNoDraw(false)
                local wPos = head:LocalToWorld(rec.localPos)
                local wAng = head:GetAngles()
                cs:SetPos(wPos)
                cs:SetAngles(wAng)
                -- Live per-frame EyeTarget in world space so eyes ALWAYS look straight down the tunnel!
                if cs.SetEyeTarget then
                    local attId = cs:LookupAttachment("eyes")
                    local att = attId and attId > 0 and cs:GetAttachment(attId)
                    if att then
                        cs:SetEyeTarget(att.Pos + wAng:Forward() * 400)
                    else
                        cs:SetEyeTarget(wPos + wAng:Forward() * 400 + Vector(0, 0, 42))
                    end
                end
            end
        else
            ClientDrivers[idx] = nil
        end
    end
end)

timer.Create("MetrostroiAITraffic_ClientLOD", 1.0, 0, function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end
    for _, ent in ipairs(ents.GetAll()) do
        if not IsValid(ent) then continue end

        -- Spawn/maintain clientside C_BaseFlex driver on AI lead wagons
        if ent:GetNW2String("AIDriverModel", "") ~= "" then
            EnsureClientDriver(ent)
        end

        -- Smart LOD + intercept SetSoundState AND PlayOnce directly so phantom crane/EPK/valve/underfloor air hisses can NEVER play!
        if not ent._AITrafficClientLOD and ent:GetNW2Bool("IsAITraffic", false) and ent.Think then
            ent._AITrafficClientLOD = true
            if ent.SetSoundState then
                local origSetSoundState = ent.SetSoundState
                ent.SetSoundState = function(self, name, volume, pitch, ...)
                    if SILENCED_AI_SET[name] then
                        return origSetSoundState(self, name, 0, pitch or 1, ...)
                    end
                    return origSetSoundState(self, name, volume, pitch, ...)
                end
                -- Immediately kill any already-playing phantom hiss channels (both single and triple-looped!)
                for _, sName in ipairs(SILENCED_AI_SOUNDS) do
                    origSetSoundState(ent, sName, 0, 1)
                    if istable(ent.Sounds) then
                        local ch = ent.Sounds[sName]
                        if type(ch) == "IGModAudioChannel" and IsValid(ch) then
                            ch:SetVolume(0)
                            ch:Pause()
                        end
                        if istable(ent.Sounds.loop) and istable(ent.Sounds.loop[sName]) then
                            for _, part in ipairs(ent.Sounds.loop[sName]) do
                                if istable(part) and IsValid(part.sound) then
                                    part.sound:SetVolume(0)
                                    part.sound:Pause()
                                end
                            end
                        end
                    end
                end
            end
            if ent.PlayOnce then
                local origPlayOnce = ent.PlayOnce
                ent.PlayOnce = function(self, soundid, ...)
                    if SILENCED_AI_SET[soundid] then return end
                    return origPlayOnce(self, soundid, ...)
                end
            end
            local origClThink = ent.Think
            ent._aiNextClThink = 0
            ent.Think = function(self, ...)
                local ply = LocalPlayer()
                local now = CurTime()
                if IsValid(ply) then
                    local d2 = ply:GetPos():DistToSqr(self:GetPos())
                    -- >45m away: throttle client Think to 4 Hz; nearby: cap to 30 Hz (smooth + big FPS boost!)
                    local step = (d2 > (2400 * 2400)) and 0.25 or 0.033
                    if now < (self._aiNextClThink or 0) then
                        return
                    end
                    self._aiNextClThink = now + step
                end
                return origClThink(self, ...)
            end
        end
    end
end)

-- Ensure Metrostroi's client-side train-body init starts even if the player uses !traffic tp before pressing WASD
timer.Simple(2, function()
    if MetrostroiStarted == nil then
        MetrostroiStarted = RealTime() - 9.5
    end
end)
