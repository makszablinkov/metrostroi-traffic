--------------------------------------------------------------------------------
-- Metrostroi AI Traffic - Server Traffic Manager
-- Features:
--  * Automatic path & station discovery (Nekrasovskaya Line & all Metrostroi maps)
--  * Full signaling/ARS compliance & real player collision avoidance
--  * Interval spacing & gmod_track_clock_interval synchronization
--  * Station stops, platform-side door opening, built-in + visual passengers
--  * 4 random realistic incidents with Russian dispatcher alerts
--  * Chat & console commands
--------------------------------------------------------------------------------
if not SERVER then return end

MetrostroiTraffic = MetrostroiTraffic or {}
local MT = MetrostroiTraffic

MT.Trains = MT.Trains or {}
MT.Routes = MT.Routes or {}
MT.StationNames = MT.StationNames or {}
MT.NextIncidentTime = CurTime() + 90
MT.Initialized = false
MT.NextRouteNum = 10

--------------------------------------------------------------------------------
-- Dispatcher Chat & HUD Broadcast
--------------------------------------------------------------------------------
function MT.BroadcastDispatcher(text, isAlert)
    if not MT.ConVars.ChatAlerts:GetBool() then return end
    net.Start("MetrostroiTraffic_DispatcherMsg")
        net.WriteString(text)
        net.WriteBool(isAlert and true or false)
    net.Broadcast()
end

function MT.PrintToPlayer(ply, msg)
    if IsValid(ply) then
        ply:ChatPrint("[AI Трафик] " .. msg)
    else
        print("[Metrostroi AI Traffic] " .. msg)
    end
end

--------------------------------------------------------------------------------
-- Station Name Lookup from Metrostroi Announcers / Configs
--------------------------------------------------------------------------------
function MT.BuildStationNames()
    MT.StationNames = {}
    if not Metrostroi then return end

    -- Read from ASNPSetup (most maps including Nekrasovskaya Line define Russian names here)
    if istable(Metrostroi.ASNPSetup) then
        for _, ann in pairs(Metrostroi.ASNPSetup) do
            if istable(ann) then
                for _, line in pairs(ann) do
                    if istable(line) then
                        for _, st in ipairs(line) do
                            if istable(st) and tonumber(st[1]) and isstring(st[2]) then
                                MT.StationNames[tonumber(st[1])] = st[2]
                            end
                        end
                    end
                end
            end
        end
    end

    -- Fallback: StationConfigurations
    if istable(Metrostroi.StationConfigurations) then
        for id, cfg in pairs(Metrostroi.StationConfigurations) do
            if tonumber(id) and istable(cfg) and istable(cfg.names) and cfg.names[1] then
                MT.StationNames[tonumber(id)] = MT.StationNames[tonumber(id)] or cfg.names[1]
            end
        end
    end
end

function MT.GetStationName(stIdx)
    return MT.StationNames[stIdx] or ("Станция " .. tostring(stIdx))
end

--------------------------------------------------------------------------------
-- Route & Station Discovery
--------------------------------------------------------------------------------
function MT.DiscoverRoutes()
    MT.Routes = {}
    if not Metrostroi or not Metrostroi.Paths or not Metrostroi.Stations then return false end

    MT.BuildStationNames()

    local pathStations = {}
    local seenEnts = {}

    local function AddPlatformToRoute(stIdx, platIdx, path, x1, x2, ent)
        if not path or not IsValid(ent) or seenEnts[ent] then return end
        seenEnts[ent] = true
        local pid = path.id
        pathStations[pid] = pathStations[pid] or {
            path = path,
            pathId = pid,
            length = path.length or (path[#path] and path[#path].x) or 0,
            stations = {},
        }

        local forward = (x2 >= x1)
        -- Initial stopX (re-aligned to route.dir after majority vote below!)
        local markerX = forward and math.max(x1, x2) or math.min(x1, x2)
        local stopX = forward and (markerX - 8.5) or (markerX + 8.5)
        local midX = (x1 + x2) * 0.5

        -- Determine which side the platform is on relative to train travel direction
        local pCenter = ent:GetPos()
        local trackPos, trackDir = Metrostroi.GetTrackPosition(path, midX)
        local side = "left"
        if trackPos and trackDir then
            local travelDir = forward and trackDir or -trackDir
            local rightVec = travelDir:Cross(Vector(0, 0, 1)):GetNormalized()
            local toPlat = (pCenter - trackPos):Dot(rightVec)
            side = (toPlat >= 0) and "right" or "left"
        elseif ent.InvertSides then
            side = "right"
        end

        table.insert(pathStations[pid].stations, {
            stationIndex = stIdx,
            platformIndex = platIdx,
            name = MT.GetStationName(stIdx),
            xStart = x1,
            xEnd = x2,
            markerX = markerX,
            stopX = stopX,
            midX = midX,
            forward = forward,
            side = side,
            ent = ent,
            isLast = ent.PlatformLast and true or false,
        })
    end

    for stIdx, platforms in pairs(Metrostroi.Stations) do
        for platIdx, pdata in pairs(platforms) do
            if istable(pdata) and pdata.node_start and pdata.node_start.path and IsValid(pdata.ent) then
                AddPlatformToRoute(stIdx, platIdx, pdata.node_start.path, pdata.x_start or 0, pdata.x_end or pdata.x_start or 0, pdata.ent)
            end
        end
    end

    -- Also scan raw gmod_track_platform entities to catch map bugs where two platforms share the same PlatformIndex
    -- (e.g. Berezovaya Rosha on gm_metro_nsk_line_2_v6, where both tracks have PlatformIndex=2 and overwrite each other!)
    for _, ent in ipairs(ents.FindByClass("gmod_track_platform")) do
        if IsValid(ent) and not seenEnts[ent] and ent.PlatformStart and ent.PlatformEnd and ent.StationIndex then
            local ps = Metrostroi.GetPositionOnTrack(ent.PlatformStart)
            local pe = Metrostroi.GetPositionOnTrack(ent.PlatformEnd)
            if ps and ps[1] and pe and pe[1] and ps[1].path and ps[1].path == pe[1].path then
                AddPlatformToRoute(ent.StationIndex, ent.PlatformIndex or 1, ps[1].path, ps[1].x or 0, pe[1].x or 0, ent)
            end
        end
    end

    -- Collect valid main routes (paths with >= 2 stations)
    local candidates = {}
    for _, r in pairs(pathStations) do
        if #r.stations >= 2 then
            -- Determine overall direction of travel on this path by majority of platform directions
            local fwdVotes, bwdVotes = 0, 0
            for _, st in ipairs(r.stations) do
                if st.forward then fwdVotes = fwdVotes + 1 else bwdVotes = bwdVotes + 1 end
            end
            r.dir = (fwdVotes >= bwdVotes) and 1 or -1

            -- Align every station's stop marker ("рейка") strictly to the route's true travel direction r.dir
            -- (fixes maps where a single platform has xStart/xEnd flipped!), and snap to PA stop markers if present
            local paMarkers = ents.FindByClass("gmod_track_pa_marker")
            for _, st in ipairs(r.stations) do
                local mX = (r.dir == 1) and math.max(st.xStart, st.xEnd) or math.min(st.xStart, st.xEnd)
                for _, pm in ipairs(paMarkers) do
                    if IsValid(pm) and pm.TrackPosition and pm.TrackPosition.path == r.path then
                        local px = pm.TrackPosition.x
                        if px and math.abs(px - mX) <= 12 then
                            mX = px
                            break
                        end
                    end
                end
                st.markerX = mX
                st.stopX = mX - r.dir * 8.5
            end

            -- Sort stations along direction of travel
            table.sort(r.stations, function(a, b)
                if r.dir == 1 then return a.stopX < b.stopX else return a.stopX > b.stopX end
            end)

            -- Compute usable min/max x (never clamp BEFORE a terminal platform's stopX!)
            r.minX = math.max(12, math.min(r.stations[1].stopX, r.stations[#r.stations].stopX) - 18)
            r.maxX = math.min((r.length or 5000) - 12, math.max(r.stations[1].stopX, r.stations[#r.stations].stopX) + 18)
            table.insert(candidates, r)
        end
    end

    -- Sort by station count descending, then length descending
    table.sort(candidates, function(a, b)
        if #a.stations ~= #b.stations then return #a.stations > #b.stations end
        return a.length > b.length
    end)

    -- Keep up to 2 main running tracks (Track 1 & Track 2)
    for i = 1, math.min(2, #candidates) do
        MT.Routes[i] = candidates[i]
        MT.Routes[i].routeIndex = i
    end

    if #MT.Routes > 0 then
        print(string.format("[Metrostroi AI Traffic] Discovered %d main track(s) on %s:", #MT.Routes, game.GetMap()))
        for i, r in ipairs(MT.Routes) do
            print(string.format("  Route %d -> Path #%d (dir=%d, %d stations, %.0fm)", i, r.pathId, r.dir, #r.stations, r.length))
        end
        return true
    end

    return false
end

--------------------------------------------------------------------------------
-- Helper: Safe Track Position & Orientation
--------------------------------------------------------------------------------
local function GetTrackPose(path, x, dir, zOffset)
    local maxX = (path[#path] and path[#path].x) or path.length or 1000
    local clampedX = math.Clamp(x, 1, math.max(1, maxX - 1))
    local pos, fdir, node = Metrostroi.GetTrackPosition(path, clampedX)
    if not pos or not fdir then return nil end
    local travelDir = (dir >= 0) and fdir:GetNormalized() or (-fdir:GetNormalized())
    local ang = travelDir:Angle()
    local zAdj = MT.ConVars.ZOffsetAdjust and MT.ConVars.ZOffsetAdjust:GetFloat() or 0
    local worldPos = pos + Vector(0, 0, (zOffset or 44) + zAdj)
    return worldPos, ang, node, clampedX
end

--------------------------------------------------------------------------------
-- Visual Platform Passengers (Lightweight, Player-Proximity Culled)
--------------------------------------------------------------------------------
local function CleanupTrainPassengers(train)
    if not train.VisualPassengers then return end
    for _, p in ipairs(train.VisualPassengers) do
        if IsValid(p.ent) then p.ent:Remove() end
    end
    train.VisualPassengers = {}
end

local function IsAnyPlayerNear(pos, maxDist)
    local sq = maxDist * maxDist
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:GetPos():DistToSqr(pos) <= sq then
            return true
        end
    end
    return false
end

local function SpawnBoardingPassengers(train, station)
    CleanupTrainPassengers(train)
    if not MT.ConVars.Passengers:GetBool() then return end
    if not station or not IsValid(station.ent) then return end

    local head = train.wagons[1]
    if not IsValid(head) then return end
    if not IsAnyPlayerNear(head:GetPos(), 2400) then return end

    train.VisualPassengers = {}
    local count = math.random(4, 7)
    local sideMult = (station.side == "right") and -1 or 1 -- right vector in LocalToWorld is -Y in Source

    for i = 1, count do
        local wag = train.wagons[math.random(1, #train.wagons)]
        if not IsValid(wag) then continue end

        local doorList = (station.side == "left") and wag.LeftDoorPositions or wag.RightDoorPositions
        local doorLocal = doorList[math.random(1, #doorList)]
        local doorWorld = wag:LocalToWorld(Vector(doorLocal.x, doorLocal.y, -58))
        local platWorld = wag:LocalToWorld(Vector(doorLocal.x + math.Rand(-45, 45), doorLocal.y + sideMult * math.Rand(75, 130), -58))

        -- Ground trace so passenger stands cleanly on platform floor
        local tr = util.TraceLine({
            start = platWorld + Vector(0, 0, 60),
            endpos = platWorld - Vector(0, 0, 120),
            mask = MASK_SOLID_BRUSHONLY,
        })
        if tr.Hit then
            platWorld.z = tr.HitPos.z
            doorWorld.z = tr.HitPos.z
        end

        local boarding = (math.random() > 0.45)
        local startPos = boarding and platWorld or doorWorld
        local endPos   = boarding and doorWorld or platWorld

        local ent = ents.Create("prop_dynamic")
        if IsValid(ent) then
            local mdl = MT.PassengerModels[math.random(1, #MT.PassengerModels)]
            ent:SetModel(mdl)
            ent:SetPos(startPos)
            local walkDir = (endPos - startPos)
            walkDir.z = 0
            ent:SetAngles(walkDir:Angle())
            ent:SetSolid(SOLID_NONE)
            ent:Spawn()
            ent:ResetSequence("walk_all")
            ent:SetPlaybackRate(1.0)
            table.insert(train.VisualPassengers, {
                ent = ent,
                startPos = startPos,
                endPos = endPos,
                progress = 0,
                speed = math.Rand(0.18, 0.30),
                delay = math.Rand(0.2, 2.5),
                boarding = boarding,
            })
        end
    end
end

local function UpdateVisualPassengers(train, dt)
    if not train.VisualPassengers or #train.VisualPassengers == 0 then return end
    for i = #train.VisualPassengers, 1, -1 do
        local p = train.VisualPassengers[i]
        if not IsValid(p.ent) then
            table.remove(train.VisualPassengers, i)
            continue
        end
        if p.delay > 0 then
            p.delay = p.delay - dt
            continue
        end
        p.progress = math.min(1, p.progress + p.speed * dt)
        local pos = LerpVector(p.progress, p.startPos, p.endPos)
        p.ent:SetPos(pos)
        p.ent:FrameAdvance(dt)
        if p.progress >= 1 then
            if p.boarding then
                -- Passenger entered the wagon
                p.ent:Remove()
                table.remove(train.VisualPassengers, i)
            else
                -- Passenger exited onto platform, switch to idle
                if not p.idled then
                    p.idled = true
                    p.ent:ResetSequence("idle_all_01")
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Interval Clock Sync Fallback (for unlinked gmod_track_clock_interval)
--------------------------------------------------------------------------------
function MT.TriggerNearbyIntervalClocks(pos)
    for _, clk in ipairs(ents.FindInSphere(pos, 1800)) do
        if IsValid(clk) and clk:GetClass() == "gmod_track_clock_interval" then
            clk.IntervalReset = false
            clk:Fire("Reset", "", 0)
        end
    end
end

--------------------------------------------------------------------------------
-- Train Spawning & Removal
--------------------------------------------------------------------------------
function MT.PickProfileKey()
    local pref = string.lower(MT.ConVars.Model:GetString() or "chura")
    local hasChura = file.Exists(MT.Profiles.chura.HeadModel, "GAME")

    if pref == "nomernoy" then return "nomernoy" end
    if pref == "mix" then
        if hasChura and math.random() > 0.4 then return "chura" end
        return "nomernoy"
    end
    return hasChura and "chura" or "nomernoy"
end

function MT.RemoveTrain(train)
    if not train then return end
    CleanupTrainPassengers(train)
    if train.wagons then
        for _, w in ipairs(train.wagons) do
            if IsValid(w) then w:Remove() end
        end
    end
    train.removed = true
end

function MT.GetAllActiveTrains()
    local all = {}
    for _, t in ipairs(MT.Trains or {}) do if not t.removed then table.insert(all, t) end end
    for _, t in ipairs(MT.RealTrains or {}) do if not t.removed then table.insert(all, t) end end
    return all
end

function MT.ClearAllTrains()
    MT._spawnGen = (MT._spawnGen or 0) + 1
    for _, t in ipairs(MT.GetAllActiveTrains()) do
        MT.RemoveTrain(t)
    end
    MT.Trains = {}
    if MT.ClearAllRealTrains then
        MT.ClearAllRealTrains()
    end
end

function MT.SpawnTrain(routeIdx, startX, profileKey)
    local route = MT.Routes[routeIdx]
    if not route then return nil end

    profileKey = profileKey or MT.PickProfileKey()
    local prof = MT.Profiles[profileKey] or MT.Profiles.nomernoy
    local wagonCount = math.Clamp(MT.ConVars.Wagons:GetInt(), 3, 8)
    local routeNum = MT.NextRouteNum
    MT.NextRouteNum = (MT.NextRouteNum >= 89) and 10 or (MT.NextRouteNum + 1)

    local driverMdl = MT.DriverModels[math.random(1, #MT.DriverModels)]
    if not file.Exists(driverMdl, "GAME") then
        driverMdl = MT.FallbackDriverModel
    end

    local train = {
        id = routeNum,
        routeIndex = routeIdx,
        route = route,
        dir = route.dir,
        x = startX,
        speed = 0, -- m/s
        targetSpeed = 0,
        profileKey = profileKey,
        profile = prof,
        wagons = {},
        state = "running", -- running, stopping, boarding, turnback, incident
        stateTimer = 0,
        currentStation = nil,
        lastStationIdx = nil,
        incidentType = MT.INCIDENT_NONE,
        incidentEnd = 0,
        doorJamAttempts = 0,
        VisualPassengers = {},
        driverModel = driverMdl,
    }

    local headMdl = file.Exists(prof.HeadModel, "GAME") and prof.HeadModel or prof.FallbackHead
    local intMdl  = file.Exists(prof.IntModel, "GAME") and prof.IntModel or prof.FallbackInt

    for i = 1, wagonCount do
        local isFront = (i == 1)
        local isRear  = (i == wagonCount)
        local role = isFront and 1 or (isRear and 3 or 2)
        local wx = startX - train.dir * (i - 1) * prof.WagonLengthMeters
        local pos, ang = GetTrackPose(route.path, wx, train.dir, prof.TrackZOffset)
        if not pos then
            MT.RemoveTrain(train)
            return nil
        end
        if isRear then
            ang:RotateAroundAxis(ang:Up(), 180)
        end

        local wag = ents.Create("gmod_subway_ai_wagon")
        if not IsValid(wag) then
            MT.RemoveTrain(train)
            return nil
        end
        wag.DesiredModel = (isFront or isRear) and headMdl or intMdl
        wag:SetPos(pos)
        wag:SetAngles(ang)
        wag:Spawn()
        wag:Activate()

        wag:SetNW2String("ModelProfile", profileKey)
        wag:SetNW2Int("CarRole", role)
        wag:SetNW2Int("RouteNumber", routeNum)
        wag:SetNW2Bool("HasDriver", isFront)
        wag:SetNW2String("DriverModel", driverMdl)
        wag:SetNW2Int("HeadlightsMode", isFront and 1 or (isRear and 2 or 0))
        wag:SetNW2Int("IncidentType", MT.INCIDENT_NONE)

        wag.AITrainRef = train
        train.wagons[i] = wag
    end

    table.insert(MT.Trains, train)
    return train
end

local function IsTrackSpanStraight(path, headX, dir, spanMeters)
    local p1, d1 = Metrostroi.GetTrackPosition(path, headX)
    local p2, d2 = Metrostroi.GetTrackPosition(path, headX - dir * (spanMeters * 0.35))
    local p3, d3 = Metrostroi.GetTrackPosition(path, headX - dir * (spanMeters * 0.70))
    local p4, d4 = Metrostroi.GetTrackPosition(path, headX - dir * spanMeters)
    if not (p1 and d1 and p2 and d2 and p3 and d3 and p4 and d4) then return false end
    d1, d2, d3, d4 = d1:GetNormalized(), d2:GetNormalized(), d3:GetNormalized(), d4:GetNormalized()
    return (d1:Dot(d2) > 0.998) and (d2:Dot(d3) > 0.998) and (d3:Dot(d4) > 0.998) and (d1:Dot(d4) > 0.996)
end

function MT.FindSafeStraightSpawnX(route, desiredX, wagCount)
    local spanM = ((wagCount or 6) * 19.5) + 18
    local minAllowed = route.minX + ((route.dir == 1) and (spanM + 20) or 30)
    local maxAllowed = route.maxX - ((route.dir == 1) and 30 or (spanM + 20))

    -- 1. Prefer the nearest station platform (stations are guaranteed straight & flat on every Metrostroi map!)
    local bestStX, bestStDist = nil, 1e18
    for _, st in ipairs(route.stations or {}) do
        if st.stopX then
            local d = math.abs(st.stopX - desiredX)
            if d < bestStDist and d < 1200 and IsTrackSpanStraight(route.path, st.stopX, route.dir, spanM - 15) then
                bestStDist = d
                bestStX = st.stopX
            end
        end
    end
    if bestStX then return bestStX end

    if minAllowed > maxAllowed then
        return math.Clamp(desiredX, route.minX + 100, route.maxX - 100)
    end
    local base = math.Clamp(desiredX, minAllowed, maxAllowed)
    if IsTrackSpanStraight(route.path, base, route.dir, spanM) then
        return base
    end
    for delta = 25, 1200, 25 do
        local c1 = base + delta
        if c1 <= maxAllowed and IsTrackSpanStraight(route.path, c1, route.dir, spanM) then return c1 end
        local c2 = base - delta
        if c2 >= minAllowed and IsTrackSpanStraight(route.path, c2, route.dir, spanM) then return c2 end
    end
    return base
end

function MT.RespawnTraffic()
    MT.ClearAllTrains()
    if not MT.ConVars.Enabled:GetBool() then return end

    if #MT.Routes == 0 then
        if not MT.DiscoverRoutes() then
            print("[Metrostroi AI Traffic] No Metrostroi routes/stations found on this map.")
            return
        end
    end

    local isReal = (string.lower(MT.ConVars.Mode:GetString() or "real") == "real")
    local maxCount = isReal and 8 or 12
    local totalCount = math.Clamp(MT.ConVars.Count:GetInt(), 1, maxCount)
    local wagCount = math.Clamp(MT.ConVars.Wagons:GetInt(), 3, 8)
    local numRoutes = #MT.Routes
    local perRoute = {}
    for i = 1, numRoutes do perRoute[i] = 0 end
    for i = 1, totalCount do
        local rIdx = ((i - 1) % numRoutes) + 1
        perRoute[rIdx] = perRoute[rIdx] + 1
    end

    local myGen = MT._spawnGen or 0
    -- Space trains evenly across the entire route span, snapped to 100% straight track segments!
    local spawnDelay = 0
    for rIdx, count in ipairs(perRoute) do
        local route = MT.Routes[rIdx]
        local span = math.max(300, route.maxX - route.minX - 240)
        local step = span / math.max(1, count)
        for k = 1, count do
            local offset = (k - 1) * step + 160
            local rawX = (route.dir == 1) and (route.minX + offset) or (route.maxX - offset)
            local sx = isReal and MT.FindSafeStraightSpawnX(route, rawX, wagCount) or math.Clamp(rawX, route.minX + 100, route.maxX - 100)

            -- Avoid spawning directly on top of a player's train
            local pos = GetTrackPose(route.path, sx, route.dir, 14)
            local blocked = false
            if pos then
                for tr in pairs(Metrostroi.SpawnedTrains or {}) do
                    if IsValid(tr) and not tr.IsAITraffic and tr:GetPos():DistToSqr(pos) < 1800 * 1800 then
                        blocked = true
                        break
                    end
                end
            end
            if not blocked then
                if isReal and MT.SpawnRealTrain then
                    local d = spawnDelay
                    spawnDelay = spawnDelay + 1.4
                    timer.Simple(d, function()
                        if myGen ~= MT._spawnGen then return end
                        if MT.ConVars.Enabled:GetBool() then
                            MT.SpawnRealTrain(rIdx, sx)
                        end
                    end)
                else
                    MT.SpawnTrain(rIdx, sx)
                end
            end
        end
    end

    MT.NextIncidentTime = CurTime() + math.max(60, MT.ConVars.IncidentRate:GetFloat() * 0.7)
    local modeLabel = isReal and "реальные физические" or "облегчённые"
    MT.BroadcastDispatcher(string.format("Автотрафик запущен: %d состав(ов) (%s), интервал ~%d сек.", totalCount, modeLabel, MT.ConVars.Interval:GetInt()), false)
end

--------------------------------------------------------------------------------
-- Obstacle, Signal & Interval Lookahead
--------------------------------------------------------------------------------
function MT.GetDistanceToTrainAhead(train)
    local bestDist = 99999
    local route = train.route
    local myX = train.x
    local dir = train.dir

    -- 1. Check other AI trains (both lite & real) on same route
    for _, other in ipairs(MT.GetAllActiveTrains()) do
        if other ~= train and not other.removed and other.routeIndex == train.routeIndex then
            local tailX = other.x - other.dir * (#other.wagons * other.profile.WagonLengthMeters)
            local d = (tailX - myX) * dir
            if d > -15 and d < bestDist then
                bestDist = d
            end
        end
    end

    -- 2. Check all real player trains on same path
    if Metrostroi and Metrostroi.TrainPositions then
        for ent, posList in pairs(Metrostroi.TrainPositions) do
            if IsValid(ent) and not ent.IsAITraffic and istable(posList) and posList[1] then
                local p = posList[1]
                if p.path == route.path then
                    local d = (p.x - myX) * dir - 22 -- margin for player wagon length
                    if d > -15 and d < bestDist then
                        bestDist = d
                    end
                end
            end
        end
    end

    return bestDist
end

local function DecodeARSLimitKMH(ars, maxSpd)
    if not IsValid(ars) or not ars.GetMaxARS then return maxSpd end
    local lim = ars:GetMaxARS()
    if not lim then return maxSpd end
    if lim == 0 or lim == 2 then
        return 0
    elseif lim >= 20 then
        -- Metrostroi GetMaxARS() returns km/h directly (40, 60, 70, 80); stay 3 km/h below limit like real drivers!
        return math.min(maxSpd, math.max(0, lim - 3))
    elseif lim >= 4 then
        return math.min(maxSpd, math.max(0, lim * 10 - 3))
    end
    return maxSpd
end

local ARS_LOOKAHEADS = { 0, 90 }

function MT.GetSignalSpeedLimitKMH(train)
    local maxSpd = MT.ConVars.MaxSpeed:GetFloat()
    if not Metrostroi or not Metrostroi.GetARSJoint then return maxSpd end

    local now = CurTime()
    if train._cachedSigKMH and now < (train._nextSigCheck or 0) then
        return math.min(maxSpd, train._cachedSigKMH)
    end
    train._nextSigCheck = now + 0.35

    local best = maxSpd
    -- Check current block AND 90m ahead (staying within route bounds so dead-end ARS=0 doesn't freeze trains on platforms!)
    for i = 1, 2 do
        local lookAhead = ARS_LOOKAHEADS[i]
        local probeX = train.x + train.dir * lookAhead
        if lookAhead > 0 and (probeX < (train.route.minX + 15) or probeX > (train.route.maxX - 15)) then
            continue
        end
        local _, _, node = GetTrackPose(train.route.path, probeX, train.dir, 106)
        if node then
            local ars = Metrostroi.GetARSJoint(node, probeX, train.dir == 1)
            local lim = DecodeARSLimitKMH(ars, maxSpd)
            -- Don't let a far lookahead ARS=0 dead-stop the train while the current block is open (>= 40)
            if lookAhead > 0 and lim == 0 and best >= 40 then
                continue
            end
            if lim < best then best = lim end
        end
    end

    train._cachedSigKMH = best
    return best
end

-- Pre-indexed list of physical light signals per track path (refreshed every 30s — signals don't move!)
MT.CachedSignalsByPath = MT.CachedSignalsByPath or {}
MT.CachedSignalsTime = MT.CachedSignalsTime or 0

local function GetPhysicalSignalsForPath(path)
    local now = CurTime()
    if now - (MT.CachedSignalsTime or 0) > 30 or not next(MT.CachedSignalsByPath) then
        MT.CachedSignalsTime = now
        MT.CachedSignalsByPath = {}
        for _, sig in ipairs(ents.FindByClass("gmod_track_signal")) do
            if IsValid(sig) and not sig.ARSOnly and sig.TrackPosition and sig.TrackPosition.path then
                local p = sig.TrackPosition.path
                MT.CachedSignalsByPath[p] = MT.CachedSignalsByPath[p] or {}
                table.insert(MT.CachedSignalsByPath[p], sig)
            end
        end
    end
    return MT.CachedSignalsByPath[path]
end

-- Returns: distToSigMeters (or nil), signalName, isInvationPermissive (bool)
function MT.GetNextRedSignal(train)
    if not train or not train.route or not train.route.path then return nil, nil, false end
    local sigs = GetPhysicalSignalsForPath(train.route.path)
    if not sigs then return nil, nil, false end

    local dir = train.dir
    local forwardBool = (dir == 1)
    local noseX = train.x + dir * 9.5 -- front bumper of lead car

    local bestDist = 320
    local bestName = nil
    local bestInvation = false
    local bestSig = nil

    for i = 1, #sigs do
        local sig = sigs[i]
        if not IsValid(sig) or sig.ARSOnly then continue end
        if sig.TrackDir ~= nil and sig.TrackDir ~= forwardBool then continue end
        local tp = sig.TrackPosition
        if not tp then continue end

        local d = (tp.x - noseX) * dir
        if d > 1.0 and d < bestDist then
            local isRed = (sig.Red == true)
                or (sig.Close == true)
                or (sig.Occupied == true)
                or (isstring(sig.Colors) and string.find(sig.Colors, "R", 1, true) ~= nil)
            if isRed then
                if sig.OccupiedBy and train.wagons and sig.OccupiedBy == train.wagons[1] then
                    continue
                end
                bestDist = d
                bestName = sig.Name or "светофор"
                bestInvation = (sig.InvationSignal == true)
                bestSig = sig
            end
        end
    end

    if bestName then
        return bestDist, bestName, bestInvation, bestSig
    end
    return nil, nil, false, nil
end

function MT.GetNextStation(train)
    local best, bestDist = nil, 99999
    local head = train.wagons and train.wagons[1]
    local noseOffset = train.noseOffsetMeters
    if not noseOffset and IsValid(head) then
        local maxs = head:OBBMaxs()
        noseOffset = (maxs and maxs.x and maxs.x > 100) and math.Clamp(maxs.x * 0.01905, 6.0, 10.5) or 8.8
        train.noseOffsetMeters = noseOffset
    end
    noseOffset = noseOffset or 8.8
    local noseX = train.x + train.dir * noseOffset

    for _, st in ipairs(train.route.stations) do
        local mX = st.markerX or (st.stopX + train.dir * 8.5)
        local d = (mX - noseX) * train.dir
        if d > -4.5 and d < bestDist then
            if not (train.lastStationIdx == st.stationIndex and d < 40) then
                best = st
                bestDist = d
            end
        end
    end
    return best, bestDist
end

--------------------------------------------------------------------------------
-- Random Incidents System
--------------------------------------------------------------------------------
function MT.TriggerIncident(train, forcedType)
    if not train or train.removed or train.incidentType ~= MT.INCIDENT_NONE then return false end
    local head = train.wagons[1]
    if not IsValid(head) then return false end

    local iType = forcedType
    if not iType then
        if train.state == "boarding" then
            iType = MT.INCIDENT_DOOR_JAM
        else
            local roll = math.random(1, 3)
            if roll == 1 then iType = MT.INCIDENT_BREAKDOWN
            elseif roll == 2 then iType = MT.INCIDENT_SMOKE
            else iType = MT.INCIDENT_STOP_CRANE end
        end
    end

    train.incidentType = iType
    local nearSt = MT.GetNextStation(train)
    local locText = nearSt and ("у ст. «" .. nearSt.name .. "»") or "на перегоне"
    local tName = string.format("Состав №%d (%s)", train.id, train.profile.Name)

    if iType == MT.INCIDENT_DOOR_JAM then
        train.incidentEnd = CurTime() + math.random(18, 28)
        train.doorJamAttempts = 0
        if IsAnyPlayerNear(head:GetPos(), 1600) then
            head:PlayTrainSound(train.profile.DoorAlarmSound, 72, 100, 0.75)
        end
        MT.BroadcastDispatcher(tName .. " — неисправность закрытия дверей " .. locText .. ". Задержка отправления ~25 сек.", true)
    elseif iType == MT.INCIDENT_BREAKDOWN then
        train.incidentEnd = CurTime() + math.random(35, 55)
        train.state = "incident"
        if IsAnyPlayerNear(head:GetPos(), 1600) then
            head:PlayTrainSound(train.profile.BrakeSound, 72, 95, 0.7)
        end
        MT.BroadcastDispatcher("Внимание! " .. tName .. " — техническая неисправность " .. locText .. ". Остановка на линии, соблюдайте интервал!", true)
    elseif iType == MT.INCIDENT_SMOKE then
        train.incidentEnd = CurTime() + math.random(40, 60)
        train.state = "incident"
        if IsAnyPlayerNear(head:GetPos(), 1600) then
            head:PlayTrainSound(train.profile.BrakeSound, 72, 90, 0.75)
        end
        MT.BroadcastDispatcher("ТРЕВОГА! " .. tName .. " — задымление под вагоном " .. locText .. "! Экстренная остановка, движение временно задержано.", true)
    elseif iType == MT.INCIDENT_STOP_CRANE then
        train.incidentEnd = CurTime() + math.random(22, 35)
        train.state = "incident"
        if IsAnyPlayerNear(head:GetPos(), 1600) then
            head:PlayTrainSound(train.profile.BrakeSound, 72, 105, 0.75)
        end
        MT.BroadcastDispatcher(tName .. " — срыв стоп-крана " .. locText .. ". Экстренное торможение, проверка состава.", true)
    end

    for i, w in ipairs(train.wagons) do
        if IsValid(w) then
            w:SetNW2Int("IncidentType", iType)
            if i == 1 or i == #train.wagons then
                w:SetNW2Int("HeadlightsMode", 3) -- blinking hazard
            end
        end
    end

    return true
end

function MT.ClearIncident(train)
    if not train or train.incidentType == MT.INCIDENT_NONE then return end
    local tName = string.format("Состав №%d", train.id)
    train.incidentType = MT.INCIDENT_NONE
    train.incidentEnd = 0
    if train.state == "incident" then
        train.state = "running"
    end
    for i, w in ipairs(train.wagons) do
        if IsValid(w) then
            w:SetNW2Int("IncidentType", MT.INCIDENT_NONE)
            if i == 1 then w:SetNW2Int("HeadlightsMode", 1)
            elseif i == #train.wagons then w:SetNW2Int("HeadlightsMode", 2) end
        end
    end
    MT.BroadcastDispatcher(tName .. " — неисправность устранена, возобновляет движение.", false)
end

--------------------------------------------------------------------------------
-- Station Announcer (Real Map ASNP Announcements from AI Wagons!)
--------------------------------------------------------------------------------
local function FindStationAnnounceFile(stationIndex, routeIndex, isDeparture)
    if not Metrostroi or not istable(Metrostroi.ASNPSetup) or not istable(Metrostroi.AnnouncementsASNP) then
        return nil
    end
    local soundsTbl = Metrostroi.AnnouncementsASNP[1]
    local lineTbl = Metrostroi.ASNPSetup[1] and Metrostroi.ASNPSetup[1][1]
    if not istable(soundsTbl) or not istable(lineTbl) then return nil end

    for _, st in ipairs(lineTbl) do
        if istable(st) and tonumber(st[1]) == tonumber(stationIndex) then
            local keyList = nil
            if isDeparture then
                keyList = st.dep and st.dep[routeIndex]
            else
                keyList = (st.arr and st.arr[routeIndex]) or (st.arrlast and st.arrlast[routeIndex])
            end
            local key = istable(keyList) and keyList[1] or keyList
            if isstring(key) and istable(soundsTbl[key]) and isstring(soundsTbl[key][1]) then
                return soundsTbl[key][1]
            end
        end
    end
    return nil
end

function MT.PlayStationAnnouncement(train, station, isDeparture)
    if not station or not train or not train.wagons then return end
    local head = train.wagons[1]
    if not IsValid(head) or not IsAnyPlayerNear(head:GetPos(), 2000) then return end

    -- Prefer Metrostroi's native ASNP:Play() so announcements work on EVERY map automatically!
    -- Note: in sys_81_71_asnp.lua, Play(true) = DEPARTURE ("Осторожно, двери закрываются!"), Play(false) = ARRIVAL!
    if head.ASNP and head.ASNP.State == 7 and head.ASNP.Play and head.Announcer then
        local arrived = isDeparture and true or false
        local ann = head:GetNW2Int("Announcer", 1)
        local ltbl = Metrostroi.ASNPSetup and Metrostroi.ASNPSetup[ann] and Metrostroi.ASNPSetup[ann][head.ASNP.Line or 1]
        if istable(ltbl) then
            for si, sEntry in ipairs(ltbl) do
                if istable(sEntry) and sEntry[1] == station.stationIndex then
                    head.ASNP.Station = si
                    break
                end
            end
        end
        head.ASNP.Arrived = arrived
        local ok = pcall(function()
            head.ASNP:Play(arrived)
        end)
        if ok and head.Announcer.Schedule and #head.Announcer.Schedule > 0 then
            return
        end
    end

    -- Fallback for trains without ASNP or lite mode
    local sndFile = FindStationAnnounceFile(station.stationIndex, train.routeIndex, isDeparture)
    if not sndFile then return end

    for i = 1, #train.wagons, 2 do
        local w = train.wagons[i]
        if IsValid(w) then
            if w.PlayTrainSound then
                w:PlayTrainSound(sndFile, 78, 100, 0.85)
            else
                w:EmitSound(sndFile, 78, 100, 0.85, CHAN_VOICE)
            end
        end
    end
end
local PlayStationAnnouncement = MT.PlayStationAnnouncement

--------------------------------------------------------------------------------
-- Main Simulation Tick
--------------------------------------------------------------------------------
local function SetAllDoors(train, leftOpen, rightOpen, playSound)
    local head = train.wagons[1]
    if playSound and IsValid(head) and IsAnyPlayerNear(head:GetPos(), 1600) then
        if leftOpen or rightOpen then
            head:PlayTrainSound(train.profile.DoorOpenSound, 70, 100, 0.7)
        else
            head:PlayTrainSound(train.profile.DoorAlarmSound, 70, 100, 0.7)
            timer.Simple(1.6, function()
                if IsValid(head) and IsAnyPlayerNear(head:GetPos(), 1600) then
                    head:PlayTrainSound(train.profile.DoorCloseSound, 70, 100, 0.7)
                end
            end)
        end
    end
    for _, w in ipairs(train.wagons) do
        if IsValid(w) then
            w:SetDoorState(leftOpen, rightOpen)
        end
    end
end

local function UpdateWagonTransforms(train)
    local speedKMH = train.speed * 3.6
    for i, w in ipairs(train.wagons) do
        if not IsValid(w) then continue end
        local wx = train.x - train.dir * (i - 1) * train.profile.WagonLengthMeters
        local pos, ang = GetTrackPose(train.route.path, wx, train.dir, train.profile.TrackZOffset)
        if pos and ang then
            if i == #train.wagons then
                ang:RotateAroundAxis(ang:Up(), 180)
            end
            w:SetPos(pos)
            w:SetAngles(ang)
            w.Speed = speedKMH
            w:SetNW2Float("SpeedKMH", speedKMH)
        end
    end
end

local function TrySwitchToReturnTrack(train)
    if #MT.Routes < 2 then
        -- Single track loop fallback: wrap back to start
        train.x = (train.dir == 1) and (train.route.minX + 60) or (train.route.maxX - 60)
        train.lastStationIdx = nil
        train.state = "running"
        return true
    end

    local nextRouteIdx = (train.routeIndex == 1) and 2 or 1
    local nextRoute = MT.Routes[nextRouteIdx]
    local startX = (nextRoute.dir == 1) and (nextRoute.minX + 75) or (nextRoute.maxX - 75)

    -- Make sure start of return track is clear
    local testPos = GetTrackPose(nextRoute.path, startX, nextRoute.dir, 106)
    if testPos then
        for tr in pairs(Metrostroi.SpawnedTrains or {}) do
            if IsValid(tr) and tr.AITrainRef ~= train and tr:GetPos():DistToSqr(testPos) < 1200 * 1200 then
                return false -- wait until clear
            end
        end
    end

    train.routeIndex = nextRouteIdx
    train.route = nextRoute
    train.dir = nextRoute.dir
    train.x = startX
    train.speed = 0
    train.lastStationIdx = nil
    train.state = "running"
    UpdateWagonTransforms(train)
    return true
end

function MT.Think()
    if not MT.ConVars.Enabled:GetBool() then
        if #MT.Trains > 0 or #(MT.RealTrains or {}) > 0 then MT.ClearAllTrains() end
        return
    end
    if MT.ThinkRealTrains then
        MT.ThinkRealTrains()
    end
    if #MT.Trains == 0 then return end

    local now = CurTime()
    local dt = math.Clamp(now - (MT.LastThink or now), 0.005, 0.1)
    MT.LastThink = now

    -- Random incident scheduler
    if MT.ConVars.Incidents:GetBool() and now >= MT.NextIncidentTime then
        local rate = math.max(60, MT.ConVars.IncidentRate:GetFloat())
        MT.NextIncidentTime = now + math.Rand(rate * 0.65, rate * 1.35)
        local candidates = {}
        for _, t in ipairs(MT.GetAllActiveTrains()) do
            if not t.removed and t.incidentType == MT.INCIDENT_NONE and (t.state == "running" or t.state == "boarding") then
                table.insert(candidates, t)
            end
        end
        if #candidates > 0 then
            MT.TriggerIncident(candidates[math.random(1, #candidates)])
        end
    end

    local desiredIntervalM = math.max(160, MT.ConVars.Interval:GetFloat() * 12.5)

    for idx = #MT.Trains, 1, -1 do
        local train = MT.Trains[idx]
        if train.removed or not IsValid(train.wagons[1]) then
            MT.RemoveTrain(train)
            table.remove(MT.Trains, idx)
            continue
        end

        UpdateVisualPassengers(train, dt)

        -- Check incident expiry
        if train.incidentType ~= MT.INCIDENT_NONE then
            if now >= train.incidentEnd then
                MT.ClearIncident(train)
            elseif train.incidentType == MT.INCIDENT_DOOR_JAM then
                -- Periodically re-beep and twitch doors while jammed
                if now >= (train.nextJamBeep or 0) then
                    train.nextJamBeep = now + 5.5
                    local head = train.wagons[1]
                    if IsValid(head) then
                        head:PlayTrainSound(train.profile.DoorAlarmSound, 86, 100, 0.85)
                    end
                    local st = train.currentStation
                    if st then
                        SetAllDoors(train, false, false, false)
                        timer.Simple(1.2, function()
                            if not train.removed and train.incidentType == MT.INCIDENT_DOOR_JAM then
                                SetAllDoors(train, st.side == "left", st.side == "right", false)
                            end
                        end)
                    end
                end
            end
        end

        -- State machine
        if train.state == "incident" then
            -- Emergency brake to stop
            train.speed = math.max(0, train.speed - 1.55 * dt)
            train.x = train.x + train.dir * train.speed * dt
            UpdateWagonTransforms(train)

        elseif train.state == "boarding" then
            train.speed = 0
            if train.incidentType == MT.INCIDENT_NONE and now >= train.stateTimer then
                -- Play departure announcement ("Осторожно, двери закрываются...") then close doors
                PlayStationAnnouncement(train, train.currentStation, true)
                SetAllDoors(train, false, false, true)
                CleanupTrainPassengers(train)
                local departedPos = train.wagons[1]:GetPos()
                MT.TriggerNearbyIntervalClocks(departedPos)
                train.state = "closing_doors"
                train.stateTimer = now + 2.8
            end

        elseif train.state == "closing_doors" then
            train.speed = 0
            if now >= train.stateTimer then
                train.state = "running"
            end

        elseif train.state == "turnback" then
            train.speed = 0
            if now >= train.stateTimer then
                if not TrySwitchToReturnTrack(train) then
                    train.stateTimer = now + 4
                end
            end

        else
            -- Running / Approaching station
            local distAhead = MT.GetDistanceToTrainAhead(train)
            local sigSpeedKMH = MT.GetSignalSpeedLimitKMH(train)
            local targetMS = sigSpeedKMH / 3.6

            -- Safe braking distance to train ahead (keep >= 55m gap)
            local safeGap = distAhead - 55
            if safeGap <= 0 then
                targetMS = 0
            elseif safeGap < 260 then
                targetMS = math.min(targetMS, math.sqrt(2 * 0.85 * safeGap))
            end

            -- Physical red light signal (semaphore) ahead
            local redDist, redName, redInvation = MT.GetNextRedSignal(train)
            train.waitingRedSignal = nil
            if redDist then
                if redInvation then
                    -- Permissive blinking white signal (ПС): pass at <= 20 km/h
                    targetMS = math.min(targetMS, 20 / 3.6)
                elseif redDist <= 10.0 then
                    targetMS = 0
                    train.waitingRedSignal = redName
                else
                    targetMS = math.min(targetMS, math.sqrt(2 * 0.60 * math.max(0, redDist - 8.5)))
                    if redDist < 22 then train.waitingRedSignal = redName end
                end
            end

            -- Interval spacing regulation (slightly throttle speed if catching up to train ahead)
            if distAhead < desiredIntervalM * 0.75 then
                targetMS = math.min(targetMS, (MT.ConVars.MaxSpeed:GetFloat() * 0.65) / 3.6)
            end

            -- Next station braking profile
            local nextSt, stDist = MT.GetNextStation(train)
            if nextSt then
                if stDist <= 2.2 then
                    -- Arrived at station!
                    train.x = nextSt.stopX
                    train.speed = 0
                    train.currentStation = nextSt
                    train.lastStationIdx = nextSt.stationIndex

                    -- Dwell time adjusted slightly for interval regulation
                    local baseDwell = math.Rand(15, 22)
                    if distAhead < desiredIntervalM * 0.7 then
                        baseDwell = baseDwell + 8
                    end

                    train.state = "boarding"
                    train.stateTimer = now + baseDwell
                    SetAllDoors(train, nextSt.side == "left", nextSt.side == "right", true)
                    PlayStationAnnouncement(train, nextSt, false)
                    SpawnBoardingPassengers(train, nextSt)
                    UpdateWagonTransforms(train)
                    continue
                elseif stDist < 220 then
                    local stTarget = math.sqrt(2 * 0.90 * math.max(0, stDist))
                    targetMS = math.min(targetMS, math.max(1.8, stTarget))
                end
            end

            -- End of track check -> turnback
            local endDist = (train.dir == 1) and (train.route.maxX - train.x) or (train.x - train.route.minX)
            if endDist <= 12 then
                train.speed = 0
                train.state = "turnback"
                train.stateTimer = now + 8
                UpdateWagonTransforms(train)
                continue
            elseif endDist < 120 then
                targetMS = math.min(targetMS, math.sqrt(2 * 0.9 * endDist))
            end

            -- Smooth acceleration / braking
            if train.speed < targetMS then
                train.speed = math.min(targetMS, train.speed + 1.05 * dt)
            elseif train.speed > targetMS then
                local brakeRate = (targetMS == 0 and safeGap < 25) and 1.45 or 1.05
                train.speed = math.max(targetMS, train.speed - brakeRate * dt)
            end

            train.x = train.x + train.dir * train.speed * dt
            UpdateWagonTransforms(train)
        end
    end
end

hook.Add("Think", "MetrostroiAITraffic_Think", function()
    if Turbostroi then
        if not MT.TurbostroiFpsSet and Turbostroi.SetSimulationFPS then
            Turbostroi.SetSimulationFPS(33)
            MT.TurbostroiFpsSet = true
        end
        if Turbostroi.SetTargetTime then
            Turbostroi.SetTargetTime(CurTime())
        end
    end
    MT.Think()
end)

--------------------------------------------------------------------------------
-- Auto-Start after Map & Metrostroi Paths Load
--------------------------------------------------------------------------------
hook.Add("InitPostEntity", "MetrostroiAITraffic_AutoStart", function()
    timer.Simple(6, function()
        if MT.ConVars.Enabled:GetBool() then
            if MT.DiscoverRoutes() then
                MT.RespawnTraffic()
            else
                -- Retry once more for slow-loading maps
                timer.Simple(6, function()
                    if MT.ConVars.Enabled:GetBool() and #MT.Trains == 0 and MT.DiscoverRoutes() then
                        MT.RespawnTraffic()
                    end
                end)
            end
        end
    end)
end)

--------------------------------------------------------------------------------
-- Voice/Radio Dispatcher (Signal Permission, Line Status, Natural Hex Phrases)
--------------------------------------------------------------------------------
local function GetPlayerTrainAndTrack(ply)
    if not IsValid(ply) then return nil, nil end
    local train = nil
    local veh = ply:GetVehicle()
    if IsValid(veh) then
        local par = veh:GetParent()
        if IsValid(par) and not par.IsAITraffic then
            train = par
        end
    end
    local refEnt = IsValid(train) and train or ply
    if Metrostroi and Metrostroi.GetPositionOnTrack then
        local res = Metrostroi.GetPositionOnTrack(refEnt:GetPos(), refEnt:GetAngles())
        if res and res[1] then
            return refEnt, res[1]
        end
    end
    return refEnt, nil
end

local function FindNearestSignalAhead(refEnt, trackPos)
    if not IsValid(refEnt) then return nil, 99999 end
    local bestSig, bestDist = nil, 550
    local myPos = refEnt:GetPos()
    local myFwd = refEnt:GetAngles():Forward()

    for _, sig in ipairs(ents.FindByClass("gmod_track_signal")) do
        if not IsValid(sig) or sig.ARSOnly then continue end
        local dWorld = myPos:Distance(sig:GetPos()) * 0.01905 -- inches -> meters
        if dWorld > 550 then continue end

        -- Must be roughly in front of the player/train
        local toSig = (sig:GetPos() - myPos):GetNormalized()
        if toSig:Dot(myFwd) < 0.25 then continue end

        -- If we have track position, prefer signals on the same path
        if trackPos and sig.TrackPosition and sig.TrackPosition.path == trackPos.path then
            local dx = math.abs((sig.TrackPosition.x or 0) - (trackPos.x or 0))
            if dx < bestDist then
                bestDist = dx
                bestSig = sig
            end
        elseif dWorld < bestDist then
            bestDist = dWorld
            bestSig = sig
        end
    end
    return bestSig, bestDist
end

local function FindAITrainAheadOfPlayer(trackPos)
    if not trackPos or not trackPos.path then return nil, 99999 end
    local bestTrain, bestDist = nil, 99999
    local dir = trackPos.forward and 1 or -1

    for _, t in ipairs(MT.GetAllActiveTrains()) do
        if not t.removed and t.route and t.route.path == trackPos.path then
            local tailX = t.x - t.dir * (#t.wagons * t.profile.WagonLengthMeters)
            local d = (tailX - trackPos.x) * dir
            if d > 5 and d < bestDist then
                bestDist = d
                bestTrain = t
            end
        end
    end
    return bestTrain, bestDist
end

function MT.HandleDispatcherRequest(ply, rawText)
    local lower = utf8.lower and utf8.lower(rawText or "") or string.lower(rawText or "")
    local refEnt, trackPos = GetPlayerTrainAndTrack(ply)

    local wantsSignal = lower:find("светофор") or lower:find("красн") or lower:find("разреш")
        or lower:find("проезд") or lower:find("приглас") or lower:find("маршрут")
        or lower:find("открой") or lower:find("прослед") or lower == "signal"

    local forceInvite = lower:find("приглас") or lower:find("экстрен") or lower:find("срочн")

    local wantsClear = lower:find("убер") or lower:find("почин") or lower:find("освобод") or lower:find("разблок")
    local wantsStatus = lower:find("обстанов") or lower:find("интервал") or lower:find("где") or lower:find("впереди") or lower:find("поезд") or lower == "status"

    if wantsClear then
        local cleared = 0
        for _, t in ipairs(MT.GetAllActiveTrains()) do
            if not t.removed and t.incidentType ~= MT.INCIDENT_NONE then
                MT.ClearIncident(t)
                cleared = cleared + 1
            end
        end
        if cleared > 0 then
            MT.BroadcastDispatcher("Принято, машинист. Неисправность на линии устранена, движение восстановлено.", false)
        else
            MT.BroadcastDispatcher("Машинист, аварийных составов на линии сейчас нет. Движение в штатном режиме.", false)
        end
        return
    end

    if wantsSignal then
        local sig, sigDist = FindNearestSignalAhead(refEnt, trackPos)
        local aheadTrain, aheadDist = FindAITrainAheadOfPlayer(trackPos)

        -- If signal is on a turnback/depot/switch track (not main path 1/2), check 3D proximity ONLY for trains
        -- actually approaching the switch (within 320m) or right on top of the merge (<140m) — NEVER parallel opposite-track trains!
        if IsValid(sig) then
            local sigPath = sig.TrackPosition and sig.TrackPosition.path
            local isMainTrack = false
            for _, r in ipairs(MT.Routes or {}) do
                if r.path == sigPath then isMainTrack = true break end
            end

            if not isMainTrack then
                local sigPos = sig:GetPos()
                for _, t in ipairs(MT.GetAllActiveTrains()) do
                    if not t.removed and IsValid(t.wagons[1]) then
                        local tHead = t.wagons[1]
                        local tPos = tHead:GetPos()
                        local toSig = sigPos - tPos
                        local distM = toSig:Length() * 0.01905
                        local movingTowardSig = (toSig:LengthSqr() > 1) and (toSig:GetNormalized():Dot(tHead:GetAngles():Forward()) > 0.35)
                        if (distM < 55 or (distM < 110 and movingTowardSig)) and distM < aheadDist then
                            aheadTrain = t
                            aheadDist = distM
                        end
                    end
                end
            end
        end

        if aheadTrain and aheadDist < 320 and not forceInvite then
            local sigName = (IsValid(sig) and sig.Name) and ("светофором " .. sig.Name) or "вами"
            MT.BroadcastDispatcher(string.format(
                "Отставить проезд, машинист! За %s движется состав номер %d на дистанции %d метров. Ожидайте освобождения маршрута.",
                sigName, aheadTrain.id, math.floor(aheadDist)
            ), true)
            return
        end

        if IsValid(sig) then
            local sName = sig.Name or "впереди"
            -- If signal is already open (green / ARS >= 40) and not red, tell the driver!
            local sigLim = sig.GetMaxARS and sig:GetMaxARS() or 0
            if not sig.Close and sigLim >= 40 and not forceInvite then
                MT.BroadcastDispatcher(string.format(
                    "Машинист, светофор %s уже открыт. Следуйте в штатном режиме по показаниям АРС.",
                    sName
                ), false)
                return
            end

            if forceInvite then
                -- Explicit permissive signal (пригласительный): blinking white + lower autostop arm for 35s
                sig.Close = false
                sig.InvationSignal = true
                sig.AutostopOverride = true
                timer.Simple(35, function()
                    if IsValid(sig) then
                        sig.InvationSignal = false
                        sig.AutostopOverride = nil
                    end
                end)
                MT.BroadcastDispatcher(string.format(
                    "Понял вас, машинист. Открываю пригласительный по светофору %s. Зажмите кнопку бдительности и следуйте со скоростью не более двадцати километров в час.",
                    sName
                ), false)
            else
                -- Normal route opening: pick the first real route (not "X" dead-end) and throw its switches via OpenRoute!
                sig.Close = false
                local bestRoute = nil
                if istable(sig.Routes) then
                    for k, r in ipairs(sig.Routes) do
                        if r.NextSignal and r.NextSignal ~= "" and r.NextSignal ~= "X" then
                            bestRoute = k
                            break
                        end
                    end
                end
                if bestRoute and sig.OpenRoute then
                    pcall(function() sig:OpenRoute(bestRoute) end)
                elseif sig.SayHook and sig.Name then
                    pcall(function() sig:SayHook(ply, "!sopen " .. sig.Name) end)
                end
                MT.BroadcastDispatcher(string.format(
                    "Понял вас, машинист. Маршрут свободен, перевожу стрелки и открываю светофор %s. Следуйте по показаниям АРС.",
                    sName
                ), false)
            end
        else
            MT.BroadcastDispatcher("Машинист, светофор перед вами не обнаружен. Подъедьте ближе к светофору и повторите запрос.", false)
        end
        return
    end

    if wantsStatus then
        local aheadTrain, aheadDist = FindAITrainAheadOfPlayer(trackPos)
        local incCount = 0
        for _, t in ipairs(MT.GetAllActiveTrains()) do
            if not t.removed and t.incidentType ~= MT.INCIDENT_NONE then incCount = incCount + 1 end
        end
        local aheadMsg = ""
        if aheadTrain and aheadDist < 4000 then
            aheadMsg = string.format(" Впереди на вашем пути состав номер %d на дистанции %d метров.", aheadTrain.id, math.floor(aheadDist))
        else
            aheadMsg = " Путь впереди свободен."
        end
        local incMsg = (incCount > 0) and " На линии зафиксирована задержка из-за неисправности." or " Происшествий нет."
        local allT = MT.GetAllActiveTrains()
        MT.BroadcastDispatcher(string.format(
            "Диспетчер на связи. На линии %d составов, целевой интервал %d секунд.%s%s",
            #allT, MT.ConVars.Interval:GetInt(), aheadMsg, incMsg
        ), false)
        return
    end

    -- Generic radio check
    MT.BroadcastDispatcher("Диспетчер на связи, слышу вас отлично. Для запроса светофора скажите: разрешите проезд светофора.", false)
end

--------------------------------------------------------------------------------
-- Commands (Chat, Console & Client UI Net Messages)
--------------------------------------------------------------------------------
local function HandleTrafficCommand(ply, cmd, arg)
    cmd = string.lower(cmd or "")

    -- Radio dispatcher requests are allowed for ALL drivers (no admin required)
    if cmd == "disp_signal" then
        MT.HandleDispatcherRequest(ply, "signal")
        return
    elseif cmd == "disp_status" then
        MT.HandleDispatcherRequest(ply, "status")
        return
    end

    if IsValid(ply) and not ply:IsAdmin() and not game.SinglePlayer() then
        MT.PrintToPlayer(ply, "Команда доступна только администратору.")
        return
    end

    if cmd == "on" or cmd == "start" then
        RunConsoleCommand("metrostroi_traffic_enabled", "1")
        timer.Simple(0.1, function() MT.RespawnTraffic() end)
        MT.PrintToPlayer(ply, "Трафик включён.")
    elseif cmd == "off" or cmd == "stop" then
        RunConsoleCommand("metrostroi_traffic_enabled", "0")
        MT.ClearAllTrains()
        MT.PrintToPlayer(ply, "Трафик выключен и убран с линии.")
    elseif cmd == "respawn" or cmd == "reset" then
        MT.RespawnTraffic()
    elseif cmd == "tp" or cmd == "goto" then
        if not IsValid(ply) then
            MT.PrintToPlayer(ply, "Команда работает только из игры.")
            return
        end
        local list = (MT.RealTrains and #MT.RealTrains > 0) and MT.RealTrains or MT.Trains or {}
        if #list == 0 then
            MT.PrintToPlayer(ply, "На линии нет активных составов.")
            return
        end
        local target = nil
        local num = tonumber(arg)
        if num then
            -- Match by route number (e.g. 10, 11) first, then by 1-based index (1, 2, 3...)
            for _, tr in ipairs(list) do
                if tonumber(tr.id) == num then target = tr; break end
            end
            if not target and list[num] then target = list[num] end
        else
            -- Cycle through trains on each `traffic tp`
            ply._mtTpIdx = ((ply._mtTpIdx or 0) % #list) + 1
            target = list[ply._mtTpIdx]
        end
        if not target or not target.wagons or not IsValid(target.wagons[1]) then
            MT.PrintToPlayer(ply, "Состав не найден (всего на линии: " .. #list .. ").")
            return
        end
        local head = target.wagons[1]
        local seat = nil
        for _, key in ipairs({"InstructorsSeat", "InstructorsSeat1", "InstructorsSeat2", "InstructorsSeat3"}) do
            local s = head[key]
            if IsValid(s) and not IsValid(s:GetDriver()) then
                seat = s
                break
            end
        end
        if IsValid(seat) then
            ply:ExitVehicle()
            ply:SetPos(seat:GetPos())
            ply:EnterVehicle(seat)
            MT.PrintToPlayer(ply, string.format("Посадка в кресло помощника состава №%s (%d км/ч).", tostring(target.id or "?"), math.floor((target.speed or 0) * 3.6)))
        else
            local tpPos = head:LocalToWorld(Vector(0, 0, 95))
            ply:SetPos(tpPos)
            ply:SetEyeAngles((head:GetPos() - tpPos):Angle())
            MT.PrintToPlayer(ply, string.format("Телепорт к составу №%s (%d км/ч) — свободное кресло не найдено.", tostring(target.id or "?"), math.floor((target.speed or 0) * 3.6)))
        end
    elseif cmd == "count" and tonumber(arg) then
        local n = math.Clamp(math.floor(tonumber(arg)), 1, 12)
        RunConsoleCommand("metrostroi_traffic_count", tostring(n))
        timer.Create("MetrostroiAITraffic_CountDebounce", 0.25, 1, function()
            if MT.ConVars.Enabled:GetBool() then MT.RespawnTraffic() end
        end)
        MT.PrintToPlayer(ply, "Установлено составов: " .. n)
    elseif cmd == "interval" and tonumber(arg) then
        local sec = math.Clamp(math.floor(tonumber(arg)), 30, 300)
        RunConsoleCommand("metrostroi_traffic_interval", tostring(sec))
        MT.PrintToPlayer(ply, "Целевой интервал: " .. sec .. " сек.")
    elseif cmd == "mode" and arg then
        local md = string.lower(arg)
        if md == "real" or md == "lite" then
            RunConsoleCommand("metrostroi_traffic_mode", md)
            timer.Simple(0.1, function() MT.RespawnTraffic() end)
            MT.PrintToPlayer(ply, "Режим трафика: " .. md)
        else
            MT.PrintToPlayer(ply, "Доступные режимы: real, lite")
        end
    elseif cmd == "model" and arg then
        local m = string.lower(string.Trim(arg))
        local allowedModels = {
            nomernoy = "nomernoy",
            ["81-717_mvm"] = "nomernoy",
            ["81-7401"] = "81-7401",
            ["81-740.1"] = "81-7401",
            ["81-7404"] = "81-7404",
            ["81-740.4"] = "81-7404",
        }
        local resolved = allowedModels[m]
        if resolved then
            RunConsoleCommand("metrostroi_traffic_model", resolved)
            timer.Simple(0.1, function() MT.RespawnTraffic() end)
            MT.PrintToPlayer(ply, "Модель трафика изменена на: " .. resolved)
        else
            MT.PrintToPlayer(ply, "Поддерживаются только: nomernoy, 81-7401, 81-7404")
        end
    elseif cmd == "models" then
        local installed = MT.GetInstalledTrains and MT.GetInstalledTrains() or {}
        local names = {}
        for _, info in ipairs(installed) do
            local shortName = string.gsub(info.class, "^gmod_subway_", "")
            table.insert(names, shortName)
        end
        MT.PrintToPlayer(ply, "Поддерживаемые составы (" .. #names .. "): " .. table.concat(names, ", "))
    elseif cmd == "skin" then
        local sk = string.Trim(arg or "")
        RunConsoleCommand("metrostroi_traffic_skin_train", sk)
        timer.Simple(0.1, function() MT.RespawnTraffic() end)
        MT.PrintToPlayer(ply, sk ~= "" and ("Окраска кузова: " .. sk) or "Окраска кузова сброшена на стандартную.")
    elseif cmd == "incident" or cmd == "чп" then
        -- Trigger incident on nearest active train to player (or random)
        local best, bestD = nil, 1e18
        for _, t in ipairs(MT.GetAllActiveTrains()) do
            if not t.removed and t.incidentType == MT.INCIDENT_NONE and IsValid(t.wagons[1]) then
                local d = IsValid(ply) and ply:GetPos():DistToSqr(t.wagons[1]:GetPos()) or math.random(1, 1000)
                if d < bestD then best = t; bestD = d end
            end
        end
        if best then
            MT.TriggerIncident(best)
        else
            MT.PrintToPlayer(ply, "Нет доступных составов для происшествия.")
        end
    else
        local allT = MT.GetAllActiveTrains()
        MT.PrintToPlayer(ply, string.format("Активных составов: %d | Режим: %s | Интервал: %d сек | Модель: %s",
            #allT, MT.ConVars.Mode:GetString(), MT.ConVars.Interval:GetInt(), MT.ConVars.Model:GetString()))
        for _, t in ipairs(allT) do
            local nextSt = MT.GetNextStation(t)
            local stName = nextSt and nextSt.name or "конечная"
            local flags = ""
            if t.incidentType ~= MT.INCIDENT_NONE then flags = flags .. " [ЧП!]" end
            if t.waitingRedSignal then flags = flags .. " [КРАСНЫЙ: " .. tostring(t.waitingRedSignal) .. "]" end
            MT.PrintToPlayer(ply, string.format("  №%d (%s) | Путь %d | %.0f км/ч | -> %s%s",
                t.id, t.profile.Name, t.routeIndex, t.speed * 3.6, stName, flags))
        end
    end
end

hook.Add("PlayerSay", "MetrostroiAITraffic_Chat", function(ply, text)
    local trimmed = string.Trim(text or "")
    local lower = utf8.lower and utf8.lower(trimmed) or string.lower(trimmed)

    if lower == "!traffic" or lower == "!трафик" then
        HandleTrafficCommand(ply, "status")
        return ""
    elseif string.StartWith(lower, "!traffic ") or string.StartWith(lower, "!трафик ") then
        local parts = string.Explode(" ", trimmed)
        HandleTrafficCommand(ply, parts[2], parts[3])
        return ""
    elseif lower == "!disp" or lower == "!диспетчер" then
        MT.HandleDispatcherRequest(ply, "signal")
        return ""
    elseif string.StartWith(lower, "!disp ") or string.StartWith(lower, "!диспетчер ")
        or string.StartWith(lower, "диспетчер") or string.StartWith(lower, "дисп,") or string.StartWith(lower, "дцх") then
        timer.Simple(0.35, function()
            if IsValid(ply) then
                MT.HandleDispatcherRequest(ply, trimmed)
            end
        end)
    end
end)

concommand.Add("traffic", function(ply, _, args)
    HandleTrafficCommand(ply, args[1] or "status", args[2])
end)
concommand.Add("metrostroi_traffic", function(ply, _, args)
    HandleTrafficCommand(ply, args[1] or "status", args[2])
end)
concommand.Add("metrostroi_traffic_respawn", function(ply) HandleTrafficCommand(ply, "respawn") end)
concommand.Add("metrostroi_traffic_incident", function(ply) HandleTrafficCommand(ply, "incident") end)
concommand.Add("metrostroi_traffic_status", function(ply) HandleTrafficCommand(ply, "status") end)

cvars.AddChangeCallback("metrostroi_traffic_count", function()
    timer.Create("MetrostroiAITraffic_CountDebounce", 0.6, 1, function()
        if MT.ConVars.Enabled:GetBool() and #MT.Routes > 0 then
            MT.RespawnTraffic()
        end
    end)
end, "MetrostroiAITraffic_CountCB")

cvars.AddChangeCallback("metrostroi_traffic_wagons", function()
    timer.Create("MetrostroiAITraffic_WagonsDebounce", 0.6, 1, function()
        if MT.ConVars.Enabled:GetBool() and #MT.Routes > 0 then
            MT.RespawnTraffic()
        end
    end)
end, "MetrostroiAITraffic_WagonsCB")

net.Receive("MetrostroiTraffic_Command", function(_, ply)
    local cmd = net.ReadString()
    local arg = net.ReadString()
    HandleTrafficCommand(ply, cmd, arg ~= "" and arg or nil)
end)
