--------------------------------------------------------------------------------
-- Lightweight AI Traffic Wagon Entity (Shared)
-- Compatible with Metrostroi signaling, interval clocks & platform passengers
--------------------------------------------------------------------------------
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Metrostroi AI Traffic Wagon"
ENT.Author = "Metrostroi AI Traffic"
ENT.Spawnable = false
ENT.AdminSpawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.IsAITraffic = true
ENT.DontAccelerateSimulation = true

-- Standard 4-door positions matching 81-760E / 81-717 geometry
local function GetDoorPosition(i, k)
    return Vector(381 - 36.0 + 1 * k - 0.85 * (k == 1 and 1 or 0) - 230 * i, -66 * (1 - 2 * k), -1)
end

ENT.LeftDoorPositions = {}
ENT.RightDoorPositions = {}
for i = 0, 3 do
    table.insert(ENT.LeftDoorPositions, GetDoorPosition(i, 1))
    table.insert(ENT.RightDoorPositions, GetDoorPosition(i, 0))
end

function ENT:PassengerCapacity()
    return 240
end

function ENT:GetDriver()
    return nil
end

function ENT:BoardPassengers(delta)
    if not SERVER then return end
    local cur = self:GetNW2Float("PassengerCount", 20)
    local nxt = math.Clamp(cur + (delta or 0), 0, self:PassengerCapacity())
    self:SetNW2Float("PassengerCount", nxt)
    self:SetNW2Int("PassengerCount", math.floor(nxt))
end
