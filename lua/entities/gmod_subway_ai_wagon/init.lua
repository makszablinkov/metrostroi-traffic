--------------------------------------------------------------------------------
-- Lightweight AI Traffic Wagon Entity (Server)
--------------------------------------------------------------------------------
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:Initialize()
    self:SetModel(self.DesiredModel or "models/metrostroi_train/81-717/81-717_mvm.mdl")
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_BBOX)
    self:SetCollisionBounds(Vector(-460, -56, -75), Vector(460, 56, 80))
    self:SetCollisionGroup(COLLISION_GROUP_NONE)
    self:DrawShadow(false)

    -- Expose compatibility fields for Metrostroi rail network & gmod_track_platform
    self.Base = "gmod_subway_base"
    self.IsAITraffic = true
    self.NoTrain = false
    self.Speed = 0
    self.LeftDoorsOpen = false
    self.RightDoorsOpen = false
    self.PassengersToLeave = 0
    self:SetNW2Float("PassengerCount", math.random(25, 95))

    -- Register into Metrostroi signaling/ARS/interval clock network
    if Metrostroi and Metrostroi.SpawnedTrains then
        Metrostroi.SpawnedTrains[self] = true
    end
end

function ENT:OnRemove()
    if Metrostroi and Metrostroi.SpawnedTrains then
        Metrostroi.SpawnedTrains[self] = nil
    end
end

function ENT:SetDoorState(leftOpen, rightOpen)
    self.LeftDoorsOpen = leftOpen and true or false
    self.RightDoorsOpen = rightOpen and true or false
    self:SetNW2Bool("DoorsLeft", self.LeftDoorsOpen)
    self:SetNW2Bool("DoorsRight", self.RightDoorsOpen)
end

function ENT:PlayTrainSound(sndPath, lvl, pitch, vol)
    if not sndPath or sndPath == "" then return end
    self:EmitSound(sndPath, lvl or 82, pitch or 100, vol or 0.75, CHAN_AUTO)
end
