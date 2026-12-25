--------------------------------------------------------------------------------
-- Metrostroi AI Traffic - Shared Configuration & ConVars
--------------------------------------------------------------------------------
MetrostroiTraffic = MetrostroiTraffic or {}

MetrostroiTraffic.ConVars = {
    Enabled      = CreateConVar("metrostroi_traffic_enabled", "1", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Включить/выключить ИИ-трафик (0/1)"),
    Mode         = CreateConVar("metrostroi_traffic_mode", "real", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Режим трафика: real (физические поезда) / lite (облегчённые)"),
    Count        = CreateConVar("metrostroi_traffic_count", "2", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Количество составов ИИ-трафика (1-12)", 1, 12),
    Wagons       = CreateConVar("metrostroi_traffic_wagons", "4", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Количество вагонов в составе (3-8)", 3, 8),
    Model        = CreateConVar("metrostroi_traffic_model", "nomernoy", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Модель составов: nomernoy, chura, mix, random или класс gmod_subway_*"),
    SkinTrain    = CreateConVar("metrostroi_traffic_skin_train", "", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Окраска кузова (Texture) или пусто = стандартная"),
    SkinPass     = CreateConVar("metrostroi_traffic_skin_pass", "", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Окраска салона (PassTexture) или пусто = стандартная"),
    SkinCab      = CreateConVar("metrostroi_traffic_skin_cab", "", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Окраска кабины (CabTexture) или пусто = стандартная"),
    Interval     = CreateConVar("metrostroi_traffic_interval", "90", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Целевой интервал движения в секундах (30-300)", 30, 300),
    MaxSpeed     = CreateConVar("metrostroi_traffic_max_speed", "70", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Максимальная скорость трафика, км/ч (30-85)", 30, 85),
    Incidents    = CreateConVar("metrostroi_traffic_incidents", "1", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Случайные происшествия у трафика (0/1)"),
    IncidentRate = CreateConVar("metrostroi_traffic_incident_rate", "180", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Среднее время между происшествиями, сек (60-900)", 60, 900),
    Passengers   = CreateConVar("metrostroi_traffic_passengers", "1", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Пассажиры на станциях и посадка (0/1)"),
    SyncServer   = CreateConVar("metrostroi_traffic_sync_server", "1", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Синхронизация стоянок и режима с сервером (metrostroi_passengers_scale) (0/1)"),
    ChatAlerts   = CreateConVar("metrostroi_traffic_chat_alerts", "0", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Сообщения диспетчера в чат (0/1)"),
    ZOffsetAdjust = CreateConVar("metrostroi_traffic_z_offset", "0", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Коррекция высоты поездов над рельсами (-60..60)", -60, 60),
    VoiceEnabled = CreateConVar("metrostroi_traffic_voice", "0", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Голосовой диспетчер по рации (0/1)"),
    VoiceVol     = CreateConVar("metrostroi_traffic_voice_vol", "0.95", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Громкость рации диспетчера (0.1-1.5)", 0.1, 1.5),
    VoiceGender  = CreateConVar("metrostroi_traffic_voice_gender", "male", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Голос диспетчера: male / female"),
    VoicePort    = CreateConVar("metrostroi_traffic_voice_port", "18765", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Порт локального сервера озвучки диспетчера"),
}

-- Train visual & geometric profiles
MetrostroiTraffic.Profiles = {
    chura = {
        Name = "81-760Э «Чура»",
        HeadModel = "models/metrostroi_train/81-760e/81_760e_body.mdl",
        IntModel  = "models/metrostroi_train/81-760e/81_761e_body.mdl",
        FallbackHead = "models/metrostroi_train/81-717/81-717_mvm.mdl",
        FallbackInt  = "models/metrostroi_train/81-717/81-714_mvm.mdl",
        CabinModel = "models/metrostroi_train/81-765/cabin.mdl",
        CabLightsModel = "models/metrostroi_train/81-765/cablights_on.mdl",
        CabDoorL = "models/metrostroi_train/81-765/ldoor.mdl",
        CabDoorR = "models/metrostroi_train/81-765/rdoor.mdl",
        CabDoorS = "models/metrostroi_train/81-765/sdoor.mdl",
        SalonModel = "models/metrostroi_train/81-760/81_761a_int.mdl",
        SalonLightModel = "models/metrostroi_train/81-760/81_761_lamp_int_full.mdl",
        UnderwagonModel = "models/metrostroi_train/81-760/81_760_underwagon.mdl",
        HeadlightOnModel = "models/metrostroi_train/81-765/headlights_main_on.mdl",
        HeadlightRedModel = "models/metrostroi_train/81-765/headlights_main_red.mdl",
        DoorModel = "models/metrostroi_train/81-760e/81_760e_door.mdl",
        BogeyModel = "models/metrostroi_train/bogey/metro_bogey_async.mdl",
        FallbackBogeyModel = "models/metrostroi_train/bogey/metro_bogey_717.mdl",
        WagonLengthMeters = 18.4,
        TrackZOffset = 14,
        DriverPos = Vector(452, 14, -22),
        DriverAng = Angle(0, 0, 0),
        HeadlightPos = Vector(500, 0, -20),
        MotorSound = "subway_trains/765/rumble/engines/inverter.wav",
        RollingSound = "subway_trains/765/rumble/rolling/rolling_10.wav",
        DoorOpenSound = "subway_trains/765/doors/door_open_start1.mp3",
        DoorCloseSound = "subway_trains/765/doors/door_close_end1.mp3",
        DoorAlarmSound = "subway_trains/765/doors/door_alarm_fast.mp3",
        HornSound = "subway_trains/common/pneumatic/release_2.wav",
        BrakeSound = "subway_trains/765/rumble/bogey/braking_async1.wav",
    },
    nomernoy = {
        Name = "81-717/714 «Номерной»",
        HeadModel = "models/metrostroi_train/81-717/81-717_mvm.mdl",
        IntModel  = "models/metrostroi_train/81-717/81-714_mvm.mdl",
        FallbackHead = "models/metrostroi_train/81-717/81-717_mvm.mdl",
        FallbackInt  = "models/metrostroi_train/81-717/81-714_mvm.mdl",
        MaskModel = "models/metrostroi_train/81-717/mask_222.mdl",
        HeadlightOnModel = "models/metrostroi_train/81-717/lamps/headlights_222_group1.mdl",
        HeadlightOnModel2 = "models/metrostroi_train/81-717/lamps/headlights_222_group2.mdl",
        BogeyModel = "models/metrostroi_train/bogey/metro_bogey_717.mdl",
        WagonLengthMeters = 18.5,
        TrackZOffset = 48,
        DriverPos = Vector(417, 0, -40),
        DriverAng = Angle(0, 0, 0),
        HeadlightPos = Vector(470, 0, -20),
        MotorSound = "subway_trains/717/engines/engine_16.wav",
        RollingSound = "subway_trains/bogey/noise_mid_01.wav",
        DoorOpenSound = "subway_trains/common/door/door_open_start1.mp3",
        DoorCloseSound = "subway_trains/common/door/door_close_end1.mp3",
        DoorAlarmSound = "subway_trains/717/door_close_warn.mp3",
        HornSound = "subway_trains/common/pneumatic/release_2.wav",
        BrakeSound = "subway_trains/common/pneumatic/release_2.wav",
    }
}

MetrostroiTraffic.DriverModels = {
    "models/player/metrodriver/metrodriver_02.mdl",
    "models/player/metrodriver/metrodriver_04.mdl",
    "models/player/metrodriver/metrodriver_05.mdl",
    "models/player/metrodriver/metrodriver_06.mdl",
    "models/player/metrodriver/metrodriver_07.mdl",
    "models/player/metrodriver/metrodriver_08.mdl",
    "models/player/metrodriver/metrodriver_09.mdl",
}

MetrostroiTraffic.FallbackDriverModel = "models/player/group01/male_07.mdl"

MetrostroiTraffic.PassengerModels = {
    "models/Humans/Group01/male_01.mdl",
    "models/Humans/Group01/male_02.mdl",
    "models/Humans/Group01/male_04.mdl",
    "models/Humans/Group01/male_06.mdl",
    "models/Humans/Group01/male_07.mdl",
    "models/Humans/Group01/male_09.mdl",
    "models/Humans/Group01/female_01.mdl",
    "models/Humans/Group01/female_02.mdl",
    "models/Humans/Group01/female_04.mdl",
    "models/Humans/Group01/female_06.mdl",
}

-- Officially supported Metrostroi trains (Nomernoy & Rusich only)
MetrostroiTraffic.AllowedTrains = {
    ["gmod_subway_81-717_mvm"] = true,
    ["gmod_subway_81-7401"]    = true,
    ["gmod_subway_81-7404"]    = true,
}

function MetrostroiTraffic.GetInstalledTrains()
    local list = {}
    for cls, stored in pairs(scripted_ents.GetList()) do
        local t = stored and stored.t
        if t and t.Spawner and MetrostroiTraffic.AllowedTrains[cls] then
            local name = t.PrintName
            if not name or name == "" then
                name = string.gsub(cls, "^gmod_subway_", "")
            end
            table.insert(list, {
                class = cls,
                name = name,
                interim = t.Spawner.interim,
                hasSpawnFunc = isfunction(t.Spawner.spawnfunc),
            })
        end
    end
    table.sort(list, function(a, b) return a.class < b.class end)
    return list
end

function MetrostroiTraffic.GetTrainSkinOptions(trainClass, fieldName)
    local out = {}
    if not trainClass or trainClass == "" then return out end
    local stored = scripted_ents.GetStored(trainClass)
    local t = stored and stored.t
    if not t or not t.Spawner then return out end

    for _, opt in ipairs(t.Spawner) do
        if istable(opt) and opt[1] == fieldName and opt[3] == "List" then
            local raw = opt[4]
            if isfunction(raw) then
                local ok, res = pcall(raw)
                if ok and istable(res) then raw = res else raw = nil end
            end
            if istable(raw) then
                for k, v in pairs(raw) do
                    if isstring(k) then
                        table.insert(out, { id = k, label = isstring(v) and v or k })
                    elseif isstring(v) then
                        table.insert(out, { id = v, label = v })
                    end
                end
            end
            break
        end
    end
    table.sort(out, function(a, b) return tostring(a.label) < tostring(b.label) end)
    return out
end

-- Incident types
MetrostroiTraffic.INCIDENT_NONE       = 0
MetrostroiTraffic.INCIDENT_DOOR_JAM   = 1
MetrostroiTraffic.INCIDENT_BREAKDOWN  = 2
MetrostroiTraffic.INCIDENT_SMOKE      = 3
MetrostroiTraffic.INCIDENT_STOP_CRANE = 4

if SERVER then
    AddCSLuaFile()
    AddCSLuaFile("metrostroi_ai_traffic/cl_traffic_menu.lua")
    util.AddNetworkString("MetrostroiTraffic_DispatcherMsg")
    util.AddNetworkString("MetrostroiTraffic_Command")
    include("metrostroi_ai_traffic/sv_traffic_manager.lua")
    include("metrostroi_ai_traffic/sv_real_traffic.lua")
else
    include("metrostroi_ai_traffic/cl_traffic_menu.lua")
end
