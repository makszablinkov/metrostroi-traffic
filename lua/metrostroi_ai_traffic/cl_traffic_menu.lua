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
        combo:AddChoice("81-760Э «Чура»", "chura")
        combo:AddChoice("81-717/714 «Номерной»", "nomernoy")
        combo:AddChoice("Смешанный (Чура + Номерной)", "mix")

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
    "front_isolation", "rear_isolation", "parking_brake", "release",
    "rvtb_leak", "rvtb_leak_start", "rvtb_leak_end",
    "valve_brake", "valve_brake_open", "emer_brake", "emer_brake_open",
    "crane013_release", "crane013_brake", "crane013_brake2",
    "epk_brake", "pneumo_TL", "pneumo_BL", "rt2",
    "ring_ppz", "ring_call",
}

timer.Create("MetrostroiAITraffic_ClientLOD", 1.2, 0, function()
    local lp = LocalPlayer()
    if not IsValid(lp) then return end
    for _, ent in ipairs(ents.GetAll()) do
        if not IsValid(ent) then continue end

        -- Fix white/rolled-up HL2 eyes on seated AI drivers (use exact "eyes" attachment height!)
        if ent:GetNW2Bool("IsAIDriver", false) and ent.SetEyeTarget then
            local attId = ent:LookupAttachment("eyes")
            local att = attId and attId > 0 and ent:GetAttachment(attId)
            if att then
                ent:SetEyeTarget(att.Pos + ent:GetForward() * 300)
            else
                ent:SetEyeTarget(ent:LocalToWorld(Vector(300, 0, 42)))
            end
        end

        -- Smart LOD + mute phantom pneumatic/EPK air hisses on AI wagons
        if not ent._AITrafficClientLOD and ent:GetNW2Bool("IsAITraffic", false) and ent.Think then
            ent._AITrafficClientLOD = true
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
                local ret = origClThink(self, ...)
                if self.SetSoundState then
                    for i = 1, #SILENCED_AI_SOUNDS do
                        self:SetSoundState(SILENCED_AI_SOUNDS[i], 0, 1)
                    end
                end
                return ret
            end
        end
    end
end)
