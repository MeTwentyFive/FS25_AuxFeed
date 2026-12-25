-- Run from the repo root with luajit tests/daily_feeder.lua.
-- Simulated game callbacks exercise the production mod without a game installation.

local listener
local hits = {}
function Class(class, base)
    setmetatable(class, {__index = base})
    return {__index = class}
end
VehicleConfigurationItem = {
    new = function(_, customMt) return setmetatable({price = 0, isSelectable = true}, customMt) end,
    setIndex = function(self, index) self.index = index end,
    saveToXMLFile = function(self, xml, key) xml:setValue(key .. "#id", self.saveId) end
}
Logging = {info = function() end}
Vehicle = {xmlSchemaSavegame = {register = function() end}}
XMLValueType = {INT = 1, VECTOR_3 = 2}
local feederConfiguration
g_vehicleConfigurationManager = {
    getConfigurationDescByName = function() return feederConfiguration end,
    addConfigurationType = function(_, name, _, _, configuration)
        assert(name == "auxFeedDaily")
        feederConfiguration = configuration
    end,
}
g_i18n = {getText = function(_, key)
    local messages = {auxFeed_reminder = "count %d", auxFeed_lastReminder = "count %d final %d",
        auxFeed_confirmation = "%s %s"}
    return messages[key] or key
end, formatMoney = function(_, value) return "$" .. value end}
function addModEventListener(value) listener = value end
FSBaseMission = {INGAME_NOTIFICATION_CRITICAL = 2, INGAME_NOTIFICATION_INFO = 1}
FillType = {UNKNOWN = 0}
UnloadTrigger = {}
Trailer = {TIP_STATE_CLOSED = 0, TIPSTATE_CLOSED = 0, TIP_SIDE_NUM_BITS = 4}
Dischargeable = {DISCHARGE_STATE_OFF = 0, DISCHARGE_STATE_OBJECT = 1, DISCHARGE_STATE_GROUND = 2}
MathUtil = {vector3Length = function(x,y,z) return math.sqrt(x*x+y*y+z*z) end}
function getWorldTranslation(node) return node, 0, 0 end
function raycastAll(x, y, z, dx, dy, dz, maxDistance, callback, target, mask)
    if hits[x] ~= nil then target[callback](target, hits[x], x, y, z, 2, 0, 1, 0, 0, 42) end
end

local triggers = {}
local notices = {}
g_currentMission = {
    isRunning = true,
    getIsServer = function() return true end,
    getFarmId = function() return 1 end,
    environment = {currentMonotonicDay = 1, currentHour = 5},
    getNodeObject = function(_, actor) return triggers[actor] end,
    addIngameNotification = function(_, level, message)
        assert(level ~= nil)
        table.insert(notices, message)
    end
}

local function target(root, free)
    return {
        root = root,
        free = free,
        accepted = 7,
        isa = function(_, class) return class == UnloadTrigger end,
        getFillUnitIndexFromNode = function() return 1 end,
        getFillUnitSupportsToolType = function() return true end,
        getFillUnitSupportsFillType = function() return true end,
        getFillUnitAllowsFillType = function() return true end,
        getFillUnitExactFillRootNode = function(self) return self.root end,
        getFillUnitFreeCapacity = function(self) return self.free end
    }
end
Utils = {
    overwrittenFunction = function(base, replacement)
        return function(self, ...) return replacement(self, base, ...) end
    end,
    prependedFunction = function(base, prepend)
        return function(self, ...) prepend(self, ...); return base(self, ...) end
    end,
    appendedFunction = function(base, append)
        return function(self, ...) base(self, ...); return append(self, ...) end
    end
}
local function vehicle(node, data, config, sideCount, body, cargoDischarge)
    local v = {
        isServer = true,
        stock = 50,
        calls = 0,
        configurations = {auxFeedDaily = config or 2, trailer = body},
        sortedConfigurationNames = {"auxFeedDaily"},
        configFileName = "stock trailer",
        configurationData = {auxFeedDaily = {[config or 2] = data}},
        getIsInShowroom = function() return false end,
        postAttach = function() end,
        postDetach = function() end,
        delete = function() end,
        setPreferedTipSide = function(self, index)
            self.spec_trailer.preferedTipSideIndex = index
            self.dischargeNodeIndex = self.spec_trailer.tipSides[index].dischargeNodeIndex
        end,
        startTipping = function(self, index)
            self.tipped = index or self.spec_trailer.preferedTipSideIndex
            self.stockPreferredAtTip = self.spec_trailer.preferedTipSideIndex
        end,
        setDischargeState = function(self, state)
            self.dischargeState = state
            if state ~= 0 then self:startTipping() end
        end,
        setManualDischargeState = function(self, state) self:setDischargeState(state) end,
        setCurrentDischargeNodeIndex = function(self, index)
            assert(index ~= nil, "AutoDrive probed a nil discharge node")
            self.dischargeNodeIndex = index
        end,
        getCurrentDischargeNodeIndex = function(self) return self.dischargeNodeIndex end,
        getCurrentDischargeNode = function(self)
            return self:getDischargeNodeByIndex(self.dischargeNodeIndex)
        end,
        getDischargeTargetObject = function(self) return self.target, self.target and 1 end,
        getCanDischargeToObject = function(self, node) return node ~= nil and self.target ~= nil end,
        getCanDischargeToGround = function(self, node) return node ~= nil end,
        updateTrailerAutomaticRedischarge = function() end,
        showInfo = function() end,
        spec_trailer = {tipState = 0, tipSideCount = 1, preferedTipSideIndex = 1, tipSides = {
            {canTip = true, dischargeNodeIndex = 1}
        }},
        spec_dischargeable = {raycastCollisionMask = 1, isAsyncRaycastActive = false},
        getIsTipSideAvailable = function(self, index)
            return self.spec_trailer.tipSides[index] ~= nil
        end,
        getOwnerFarmId = function() return 1 end,
        getName = function() return "Trailer" end,
        getAttacherVehicle = function(self) return self.attached end,
        getDischargeNodeByIndex = function(self, index)
            if index == nil then return nil end
            return {
                raycast = {node = self.outlets and self.outlets[index] or node, yOffset = 1,
                    useWorldNegYDirection = true},
                fillUnitIndex = self.outlets and index or 1,
                toolType = 1,
                maxDistance = 5
            }
        end,
        getDischargeFillType = function() return 1, 1 end,
        getFillUnitFillLevel = function(self) return self.stock end,
        getDischargeState = function(self) return self.dischargeState or 0 end,
        getTipState = function() return 0 end,
        dischargeToObject = function(self, outlet, request, receiver)
            self.calls = self.calls + 1
            self.request = request
            self.usedFillUnit = outlet.fillUnitIndex
            self.stock = self.stock - math.min(request, receiver.accepted)
        end
    }
    for index = 2, (sideCount or 1) do
        v.spec_trailer.tipSides[index] = {canTip = true, dischargeNodeIndex = index, fillLevel = {}}
    end
    v.spec_trailer.tipSides[1].fillLevel = {}
    if cargoDischarge == false then
        for _, side in ipairs(v.spec_trailer.tipSides) do
            side.dischargeNodeIndex = nil
        end
    end
    v.spec_trailer.tipSideCount = sideCount or 1
    v.dischargeNodeIndex = 1
    local item = feederConfiguration.new("auxFeedDaily")
    item.saveId = config == 1 and "standard" or "installed"
    item:onPostLoad(v, config or 2)
    return v
end
local function advance(day, hour)
    g_currentMission.environment.currentMonotonicDay = day
    g_currentMission.environment.currentHour = hour
    listener:update()
end


local function cycleTipSide(trailer)
    local spec = trailer.spec_trailer
    local nextSide = spec.preferedTipSideIndex % spec.tipSideCount + 1
    trailer:setPreferedTipSide(nextSide)
end

dofile("scripts/DailyFeeder.lua")
DailyFeeder.initSpecialization()
local fixture = dofile("tests/trailers.lua")

local function test(name, run)
    listener:deleteMap()
    hits, triggers, notices = {}, {}, {}
    run()
    print("PASS: " .. name)
end

local function catalog(item, base, isMod)
    local xml = {
        getValue = function(_, key)
            if key == "vehicle#type" then return item.type end
            if key == "vehicle.storeData.price" then return base or item.price end
            local index = key:match("trailerConfiguration%((%d+)%)")
            if index ~= nil then return item.presets[tonumber(index)+1] or nil end
        end,
        hasProperty = function() return false end,
        iterator = function(_, key)
            local index = -1
            return function()
                index = index + 1
                if index < #item.presets then return index, string.format("%s(%d)", key, index) end
            end
        end
    }
    local store = {xmlFilename = item.filename}
    local options = {}
    feederConfiguration.postLoad(xml, nil, nil, nil, isMod, options, store)
    return options[1] and options or nil
end

test("Shop offers and prices for compatible stock trailers", function()
    local options = catalog(fixture.edk650)
    assert(options[1].isDefault and options[1].saveId == "standard")
    assert(options[2].saveId == "installed" and options[2].price == 750)
    assert(catalog(fixture.ddk2400)[2].price > 0)
    assert(catalog(fixture.agriliner)[2].price == 5250)
    assert(catalog(fixture.profi) == nil)
    assert(catalog(fixture.forage) == nil)
    assert(catalog(fixture.auger) == nil)
    assert(catalog(fixture.edk650, nil, true) == nil)
    local expectedPrices = {[5000] = 750, [10000] = 1000, [20000] = 1500, [50000] = 3000, [132000] = 7000}
    for base, price in pairs(expectedPrices) do
        assert(catalog(fixture.edk650, base)[2].price == price)
    end
end)

test("Bulk bodies can cycle to AUX Feed, bale bodies cannot", function()
    for _, model in ipairs({fixture.edk650, fixture.ddk2400, fixture.ans1900, fixture.tdk301ra}) do
        local bale = vehicle(5, nil, 2, 1, 1, false)
        assert(bale.auxFeed == nil and bale.spec_trailer.tipSideCount == 1)
        local bulk = vehicle(5, nil, 2, #model.sides, 2)
        for _ = 1, #model.sides do
            cycleTipSide(bulk)
        end
        assert(bulk.spec_trailer.preferedTipSideIndex == #model.sides + 1, model.filename)
        assert(bulk.auxFeed.selected, model.filename)
    end
    local standard = vehicle(1, nil, 1)
    assert(standard.auxFeed == nil and standard.spec_trailer.tipSideCount == 1)
end)

test("Hitched AUX exposes a stock tip side and parked AUX blocks ordinary tipping", function()
    local towingVehicle = {ad = {}}
    local transport = vehicle(8, nil, 2, 3)
    transport.attached = towingVehicle
    transport:postAttach()
    transport:setPreferedTipSide(transport.auxFeed.sideIndex)
    assert(transport:getCurrentDischargeNodeIndex() == 1)
    -- An automation mod can read tip-side entries and probe their discharge nodes.
    local side = transport.spec_trailer.tipSides[transport.auxFeed.sideIndex]
    assert(side.canTip and side.dischargeNodeIndex == transport.spec_trailer.tipSides[1].dischargeNodeIndex)
    transport:setCurrentDischargeNodeIndex(side.dischargeNodeIndex)
    transport.target = {}
    assert(transport:getCanDischargeToObject(transport:getCurrentDischargeNode()))
    transport:setDischargeState(Dischargeable.DISCHARGE_STATE_OBJECT)
    assert(transport.tipped == 1 and transport.stockPreferredAtTip == 1)
    assert(transport.spec_trailer.preferedTipSideIndex == 4)
    transport:setPreferedTipSide(1)
    assert(transport.spec_trailer.preferedTipSideIndex == 1)
    transport:setPreferedTipSide(4)
    transport:setDischargeState(Dischargeable.DISCHARGE_STATE_OBJECT)
    transport.attached = nil
    transport:postDetach()
    assert(transport:getDischargeState() == 0)
    assert(not transport:getCanDischargeToObject(transport:getCurrentDischargeNode()))
    assert(not transport:getCanDischargeToGround(transport:getCurrentDischargeNode()))
    transport:setDischargeState(Dischargeable.DISCHARGE_STATE_OBJECT)
    assert(transport:getDischargeState() == 0)
end)

test("The 10 L threshold and once-per-day scheduling", function()
    local feeder = vehicle(1)
    cycleTipSide(feeder)
    triggers[11] = target(10, 9.9)
    hits[1] = 11
    feeder:postDetach()
    assert(notices[#notices] == "Trailer auxFeed_armed")
    notices = {}
    advance(1, 5)
    advance(1, 6)
    assert(feeder.calls == 0 and #notices == 0)
    triggers[11].free = 10
    advance(2, 8)
    assert(feeder.calls == 1 and feeder.request == 10 and feeder.stock == 43)
    advance(2, 5)
    advance(2, 6)
    assert(feeder.calls == 1)
end)

test("An armed trailer keeps its receiver until hitched and parked again", function()
    local feeder = vehicle(1)
    cycleTipSide(feeder)
    triggers[11] = target(10, 50)
    triggers[12] = target(20, 50)
    hits[1] = 11
    feeder:postDetach()
    advance(1, 5)
    hits[1] = 12
    advance(1, 6)
    assert(feeder.calls == 0 and notices[#notices] == "count 1")
    feeder.attached = {}
    feeder:postAttach()
    advance(2, 6)
    assert(feeder.calls == 0)
    feeder.attached = nil
    feeder:postDetach()
    advance(3, 6)
    assert(feeder.calls == 1)
end)

test("Warnings group, stop after five, survive reload, and reset when a trigger is found", function()
    advance(2, 6)
    local offPoint = vehicle(2)
    local offPoint2 = vehicle(3)
    cycleTipSide(offPoint)
    cycleTipSide(offPoint2)
    for day = 3, 7 do
        notices = {}
        advance(day, 6)
        assert(#notices == 1)
        assert(notices[1] == (day == 7 and "count 2 final 2" or "count 2"))
    end
    notices = {}
    advance(8, 6)
    assert(#notices == 0)
    local stored = {}
    local xml = {
        setValue = function(_, key, ...) stored[key] = {...} end,
        getValue = function(_, key, default)
            if stored[key] ~= nil then return unpack(stored[key]) end
            return default
        end
    }
    local installed = catalog(fixture.tdk301ra)[2]
    installed:saveToXMLFile(xml, "config", true, offPoint.auxFeed)
    offPoint:delete()
    local loaded = {}
    installed:loadFromSavegameXMLFile(xml, "config", loaded)
    offPoint = vehicle(2, loaded)
    assert(offPoint.auxFeed.reminders == 5 and offPoint.spec_trailer.preferedTipSideIndex == 2)
    advance(9, 6)
    assert(#notices == 0)
    triggers[12] = target(20, 50)
    hits[2] = 12
    advance(10, 6)
    assert(offPoint.auxFeed.reminders == 0)
    hits[2] = nil
    advance(11, 6)
    assert(offPoint.auxFeed.reminders == 1)
end)

test("A parked multi-hopper trailer keeps the first valid outlet", function()
    local feeder = vehicle(1, nil, 2, 3)
    feeder.outlets = {1, 2, 3}
    feeder:setPreferedTipSide(feeder.auxFeed.sideIndex)
    triggers[12] = target(20, 50)
    hits[2], hits[3] = 12, 12
    feeder:postDetach()
    assert(feeder.auxFeed.binding.nodeIndex == 2)
    advance(1, 5)
    hits[1] = 12
    advance(1, 6)
    assert(feeder.calls == 1 and feeder.usedFillUnit == 2)
    hits[2] = nil
    advance(2, 6)
    assert(feeder.calls == 1)
end)
