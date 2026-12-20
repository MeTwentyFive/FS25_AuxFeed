DailyFeeder = {}
local configurationName = "auxFeedDaily"
local i18n = g_i18n
local vehicles = {}
local minimumSpace = 10
local morningHour = 6
local reminderLimit = 5

local function selected(vehicle)
    return vehicle.auxFeed ~= nil
        and vehicle.spec_trailer.preferedTipSideIndex == vehicle.auxFeed.sideIndex
end

local function parkedFeeder(vehicle)
    return selected(vehicle) and vehicle:getAttacherVehicle() == nil
end

local function notify(text, warning)
    local level = warning and FSBaseMission.INGAME_NOTIFICATION_CRITICAL
        or FSBaseMission.INGAME_NOTIFICATION_INFO
    g_currentMission:addIngameNotification(level, text)
end

-- Restrict automatic transfer to stationary unload triggers. In particular,
-- neither vehicles nor the ground can become a receiver.
local function scanHit(scan, actor, _, _, _, distance, _, _, _, _, shape)
    if actor == 0 or distance >= scan.distance then
        return false
    end
    local trigger = g_currentMission:getNodeObject(actor)
    if trigger == nil or trigger.isa == nil or not trigger:isa(UnloadTrigger) then
        return false
    end
    local fillUnitIndex = trigger:getFillUnitIndexFromNode(shape)
    if fillUnitIndex == nil or not trigger:getFillUnitSupportsToolType(fillUnitIndex, scan.node.toolType)
        or (trigger.getIsFillAllowedFromFarm ~= nil and not trigger:getIsFillAllowedFromFarm(scan.farm)) then
        return false
    end
    if scan.fillType ~= FillType.UNKNOWN and
        (not trigger:getFillUnitSupportsFillType(fillUnitIndex, scan.fillType)
        or not trigger:getFillUnitAllowsFillType(fillUnitIndex, scan.fillType)) then
        return false
    end
    local root = trigger:getFillUnitExactFillRootNode(fillUnitIndex)
    if root == nil or root == 0 then
        return false
    end
    scan.target = trigger
    scan.fillUnitIndex = fillUnitIndex
    scan.distance = distance
    scan.x, scan.y, scan.z = getWorldTranslation(root)
    return false
end

local function scanNode(vehicle, nodeIndex)
    local node = vehicle:getDischargeNodeByIndex(nodeIndex)
    local ray = node and node.raycast
    if ray == nil or ray.node == nil or ray.node == 0 then
        return nil
    end
    local x, y, z = getWorldTranslation(ray.node)
    local dx, dy, dz = 0, -1, 0
    if not ray.useWorldNegYDirection then
        dx, dy, dz = localDirectionToWorld(ray.node, 0, -1, 0)
    end
    local scan = {
        callback = scanHit,
        node = node,
        farm = vehicle:getOwnerFarmId(),
        fillType = vehicle:getDischargeFillType(node),
        distance = math.huge
    }
    raycastAll(x, y + ray.yOffset, z, dx, dy, dz, node.maxDistance,
        "callback", scan, vehicle.spec_dischargeable.raycastCollisionMask)
    return scan.target ~= nil and scan or nil
end

local function resolveTarget(vehicle)
    local state = vehicle.auxFeed
    local binding = state.binding
    if binding ~= nil then
        local hit = scanNode(vehicle, binding.nodeIndex)
        if hit == nil or (vehicle.auxFeedTarget ~= nil and vehicle.auxFeedTarget ~= hit.target)
            or MathUtil.vector3Length(hit.x - binding.x, hit.y - binding.y, hit.z - binding.z) > 0.10 then
            return nil
        end
        vehicle.auxFeedTarget = hit.target
        return hit
    end

    -- Try the trailer's own discharge points in normal tip-side order.
    for index = 1, state.sideIndex - 1 do
        local side = vehicle.spec_trailer.tipSides[index]
        if side.canTip and side.dischargeNodeIndex ~= nil and vehicle:getIsTipSideAvailable(index) then
            local hit = scanNode(vehicle, side.dischargeNodeIndex)
            if hit ~= nil then
                state.binding = {
                    nodeIndex = side.dischargeNodeIndex,
                    x = hit.x, y = hit.y, z = hit.z
                }
                vehicle.auxFeedTarget = hit.target
                return hit
            end
        end
    end
    return nil
end

local function refreshParking(vehicle)
    local state = vehicle.auxFeed
    local hit = resolveTarget(vehicle)
    if hit == nil then
        state.status = "auxFeed_invalid"
        return nil
    end
    state.reminders = 0
    local available = vehicle:getFillUnitFillLevel(hit.node.fillUnitIndex)
    state.status = available > 0 and "auxFeed_armed" or "auxFeed_empty"
    return hit, available
end

local function runFeeder(vehicle, day)
    local state = vehicle.auxFeed
    if not selected(vehicle) or vehicle:getAttacherVehicle() ~= nil or state.lastDay == day
        or vehicle:getTipState() ~= Trailer.TIPSTATE_CLOSED
        or vehicle:getDischargeState() ~= Dischargeable.DISCHARGE_STATE_OFF then
        return false
    end
    state.lastDay = day
    local hit, available = refreshParking(vehicle)
    if hit == nil then
        if state.reminders >= reminderLimit then
            return false
        end
        state.reminders = state.reminders + 1
        return true, state.reminders == reminderLimit
    end

    local fillType, factor = vehicle:getDischargeFillType(hit.node)
    if available <= 0 or factor == nil or factor <= 0 then
        return false
    end
    local free = hit.target:getFillUnitFreeCapacity(hit.fillUnitIndex, fillType, hit.farm)
    if free >= minimumSpace then
        -- The stock object-discharge method uses the receiver's accepted amount
        -- to deduct the matching amount from the source fill unit.
        vehicle:dischargeToObject(hit.node, math.min(available, free / factor), hit.target, hit.fillUnitIndex)
        hit.node.currentDischargeObject = nil
        if vehicle:getFillUnitFillLevel(hit.node.fillUnitIndex) <= 0 then
            state.status = "auxFeed_empty"
        end
    end
    return false
end

local function runMorning(mission, day)
    local warnings = {}
    for vehicle in pairs(vehicles) do
        local warn, final = runFeeder(vehicle, day)
        if warn then
            local farm = vehicle:getOwnerFarmId()
            local count = warnings[farm] or {total = 0, final = 0}
            count.total = count.total + 1
            count.final = count.final + (final and 1 or 0)
            warnings[farm] = count
        end
    end

    local count = warnings[mission:getFarmId()]
    if count ~= nil then
        if count.final > 0 then
            notify(string.format(i18n:getText("auxFeed_lastReminder"), count.total, count.final), true)
        else
            notify(string.format(i18n:getText("auxFeed_reminder"), count.total), true)
        end
    end
end

local listener = {}
function listener:update()
    local mission = g_currentMission
    if mission == nil or not mission.isRunning or not mission:getIsServer() then
        return
    end
    local environment = mission.environment
    if environment == nil or environment.currentMonotonicDay == nil or environment.currentHour == nil then
        return
    end
    local day = environment.currentMonotonicDay
    local hour = environment.currentHour
    local crossedMorning = self.day ~= nil and hour >= morningHour
        and (day > self.day or (day == self.day and self.hour < morningHour))
    self.day, self.hour = day, hour
    -- A sleep or time jump may cross 06:00 without simulating that exact hour.
    if crossedMorning then
        runMorning(mission, day)
    end
end

function listener:deleteMap()
    self.day, self.hour = nil, nil
    vehicles = {}
end

addModEventListener(listener)

function DailyFeeder.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Trailer, specializations)
        and SpecializationUtil.hasSpecialization(Attachable, specializations)
        and SpecializationUtil.hasSpecialization(Dischargeable, specializations)
        and SpecializationUtil.hasSpecialization(FillUnit, specializations)
end

local FeederConfiguration = {}
local feederConfigurationMt = Class(FeederConfiguration, VehicleConfigurationItem)

function FeederConfiguration.new(name)
    return VehicleConfigurationItem.new(name, feederConfigurationMt)
end

-- Use the game's native configuration loader for both buying and customizing.
-- Store items can be parsed before all vehicle types have been finalized.
function FeederConfiguration.postLoad(xml, _, _, _, isMod, items, storeItem)
    if isMod or storeItem == nil or storeItem.xmlFilename == nil then
        return
    end
    local filename = storeItem.xmlFilename:gsub("\\", "/"):lower()
    if not (filename:match("^%$?data/vehicles/") or filename:find("/data/vehicles/", 1, true)) then
        return
    end
    local typeName = xml:getValue("vehicle#type")
    local isAgriLiner = typeName == "trailerLiftableAxle"
        and filename:match("/krone/agriliner520/agriliner520%.xml$") ~= nil
    if typeName ~= "trailer" and not isAgriLiner then
        return
    end
    local hasBulkBody = false
    for _, preset in xml:iterator("vehicle.trailer.trailerConfigurations.trailerConfiguration") do
        if xml:getValue(preset .. ".trailer.tipSide(0)#dischargeNodeIndex") ~= nil then
            hasBulkBody = true
            break
        end
    end
    if not hasBulkBody then
        return
    end

    local basePrice = xml:getValue("vehicle.storeData.price", 0)
    local price = 250 * math.floor((500 + 0.05 * basePrice) / 250 + 0.5)
    local standard = FeederConfiguration.new(configurationName)
    standard:setIndex(1)
    standard.saveId = "standard"
    standard.name = i18n:getText("auxFeed_standard")
    standard.isDefault = true

    local installed = FeederConfiguration.new(configurationName)
    installed:setIndex(2)
    installed.saveId = "installed"
    installed.name = i18n:getText("auxFeed_installed")
    installed.price = price
    installed.desc = i18n:getText("auxFeed_bulkBody")

    items[1], items[2] = standard, installed
    if filename:match("/edk650/edk650%.xml$") then
        Logging.info("AUX Feed: Farmtech EDK 650 shop upgrade registered (%d)", price)
    end
end

function DailyFeeder.initSpecialization()
    if g_vehicleConfigurationManager:getConfigurationDescByName(configurationName) == nil then
        g_vehicleConfigurationManager:addConfigurationType(
            configurationName, i18n:getText("auxFeed_config"), nil, FeederConfiguration)
    end
end

function FeederConfiguration.registerSavegameXMLPaths(schema, key)
    VehicleConfigurationItem.registerSavegameXMLPaths(schema, key)
    schema:register(XMLValueType.BOOL, key .. "#auxFeedSelected", "AUX Feed tip side selected")
    schema:register(XMLValueType.INT, key .. "#auxFeedLastDay", "AUX Feed day last attempted")
    schema:register(XMLValueType.INT, key .. "#auxFeedReminders", "AUX Feed reminders shown")
    schema:register(XMLValueType.INT, key .. "#auxFeedNode", "AUX Feed discharge node index")
    schema:register(XMLValueType.VECTOR_3, key .. "#auxFeedTarget", "AUX Feed root position")
end

function FeederConfiguration:loadFromSavegameXMLFile(xml, key, data)
    if self.saveId ~= "installed" then
        return
    end
    data.selected = xml:getValue(key .. "#auxFeedSelected", false)
    data.lastDay = xml:getValue(key .. "#auxFeedLastDay")
    data.reminders = xml:getValue(key .. "#auxFeedReminders", 0)
    local nodeIndex = xml:getValue(key .. "#auxFeedNode")
    local x, y, z = xml:getValue(key .. "#auxFeedTarget")
    if nodeIndex ~= nil and x ~= nil and y ~= nil and z ~= nil then
        data.binding = {nodeIndex = nodeIndex, x = x, y = y, z = z}
    end
end

function FeederConfiguration:saveToXMLFile(xml, key, isActive, data)
    VehicleConfigurationItem.saveToXMLFile(self, xml, key, isActive, data)
    if self.saveId ~= "installed" or data == nil then
        return
    end
    xml:setValue(key .. "#auxFeedSelected", isActive and data.selected == true)
    xml:setValue(key .. "#auxFeedReminders", data.reminders or 0)
    if data.lastDay ~= nil then
        xml:setValue(key .. "#auxFeedLastDay", data.lastDay)
    end
    local binding = data.binding
    if binding ~= nil then
        xml:setValue(key .. "#auxFeedNode", binding.nodeIndex)
        xml:setValue(key .. "#auxFeedTarget", binding.x, binding.y, binding.z)
    end
end

-- Workshop purchases and load-from-save both use the active configuration's
-- onPostLoad callback, after the stock trailer has finished setting up its sides.
function FeederConfiguration:onPostLoad(vehicle, configId)
    if self.saveId ~= "installed" or vehicle.auxFeed ~= nil or vehicle:getIsInShowroom() then
        return
    end
    local trailer = vehicle.spec_trailer
    if trailer == nil or trailer.tipSideCount == 0 then
        return
    end
    -- Inspect the body the game actually built. Store XML positions do not
    -- necessarily match the configuration selected by a shop preset.
    local rearTipSideIndex
    local rearTipSideName = g_i18n:getText("info_tipSideBack")
    for index, side in ipairs(trailer.tipSides) do
        if side.canTip and side.dischargeNodeIndex ~= nil then
            local node = vehicle:getDischargeNodeByIndex(side.dischargeNodeIndex)
            if node ~= nil and node.raycast ~= nil and node.raycast.node ~= nil and node.raycast.node ~= 0 then
                rearTipSideIndex = rearTipSideIndex or index
                if side.name == rearTipSideName then
                    rearTipSideIndex = index
                    break
                end
            end
        end
    end
    if rearTipSideIndex == nil then
        return
    end
    local sideIndex = trailer.tipSideCount + 1
    if sideIndex >= 2 ^ Trailer.TIP_SIDE_NUM_BITS then
        return
    end

    local allData = vehicle.configurationData
    allData[configurationName] = allData[configurationName] or {}
    local configData = allData[configurationName]
    configData[configId] = configData[configId] or {}
    local state = configData[configId]
    state.sideIndex = sideIndex
    state.rearTipSideIndex = rearTipSideIndex
    state.reminders = state.reminders or 0
    vehicle.auxFeed = state

    -- AutoDrive probes these entries directly. Give it the actual rear node;
    -- stock tipping still runs against the original side and its animations.
    local rearSide = trailer.tipSides[rearTipSideIndex]
    trailer.tipSides[sideIndex] = {
        index = sideIndex,
        name = i18n:getText("auxFeed_mode"),
        canTip = rearSide.canTip,
        canTipIfEmpty = rearSide.canTipIfEmpty,
        dischargeNodeIndex = rearSide.dischargeNodeIndex,
        fillLevel = {},
        animation = {},
        animationNodes = {},
        doorAnimation = {},
        objectChanges = {}
    }
    trailer.tipSideCount = sideIndex

    for _, name in ipairs({"setPreferedTipSide", "startTipping", "setDischargeState",
        "getCanDischargeToObject", "getCanDischargeToGround",
        "updateTrailerAutomaticRedischarge", "showInfo"}) do
        vehicle[name] = Utils.overwrittenFunction(vehicle[name], DailyFeeder[name])
    end
    vehicle.postAttach = Utils.appendedFunction(vehicle.postAttach, DailyFeeder.onPostAttach)
    vehicle.postDetach = Utils.appendedFunction(vehicle.postDetach, DailyFeeder.onPostDetach)
    vehicle.delete = Utils.prependedFunction(vehicle.delete, function(trailerToDelete)
        vehicles[trailerToDelete] = nil
    end)
    if vehicle.isServer then
        vehicles[vehicle] = true
    end
    if state.selected then
        vehicle:setPreferedTipSide(sideIndex, true)
    end
    Logging.info("AUX Feed: daily tip side installed on %s", vehicle:getName())
end

function DailyFeeder:onPostAttach()
    if self.auxFeed ~= nil then
        self.auxFeed.binding = nil
        self.auxFeedTarget = nil
        self.auxFeed.status = "auxFeed_attached"
    end
end

function DailyFeeder:onPostDetach()
    if self.isServer and selected(self) then
        self:setManualDischargeState(Dischargeable.DISCHARGE_STATE_OFF)
        self.auxFeed.binding = nil
        self.auxFeedTarget = nil
        refreshParking(self)
        local status = self.auxFeed.status
        if self:getOwnerFarmId() == g_currentMission:getFarmId() then
            notify(string.format(i18n:getText("auxFeed_confirmation"), self:getName(),
                i18n:getText(status)), status == "auxFeed_invalid")
        end
    end
end

function DailyFeeder:setPreferedTipSide(superFunc, index, ...)
    local state = self.auxFeed
    local trailer = self.spec_trailer
    local wasSelected = selected(self)
    local selectFeeder = index == state.sideIndex
    if selectFeeder and not wasSelected then
        self:setManualDischargeState(Dischargeable.DISCHARGE_STATE_OFF)
    end
    if wasSelected then
        trailer.preferedTipSideIndex = state.rearTipSideIndex
    end
    local result = superFunc(self, selectFeeder and state.rearTipSideIndex or index, ...)
    if selectFeeder then
        trailer.preferedTipSideIndex = state.sideIndex
    end
    state.selected = selectFeeder
    return result
end

function DailyFeeder:startTipping(superFunc, index, ...)
    if parkedFeeder(self) then
        return
    end
    if not selected(self) then
        return superFunc(self, index, ...)
    end
    local trailer = self.spec_trailer
    local state = self.auxFeed
    local tipSide = index
    if tipSide == nil or tipSide == state.sideIndex then
        tipSide = state.rearTipSideIndex
    end
    trailer.preferedTipSideIndex = tipSide
    local result = superFunc(self, tipSide, ...)
    trailer.preferedTipSideIndex = state.sideIndex
    return result
end

function DailyFeeder:setDischargeState(superFunc, state, ...)
    if not parkedFeeder(self) or state == Dischargeable.DISCHARGE_STATE_OFF then
        return superFunc(self, state, ...)
    end
end

function DailyFeeder:getCanDischargeToObject(superFunc, ...)
    return not parkedFeeder(self) and superFunc(self, ...)
end

function DailyFeeder:getCanDischargeToGround(superFunc, ...)
    return not parkedFeeder(self) and superFunc(self, ...)
end

function DailyFeeder:updateTrailerAutomaticRedischarge(superFunc, ...)
    if not parkedFeeder(self) then
        return superFunc(self, ...)
    end
end

function DailyFeeder:showInfo(superFunc, box, ...)
    superFunc(self, box, ...)
    if selected(self) then
        local state = self.auxFeed
        local status = state.status
        if self:getAttacherVehicle() ~= nil then
            status = "auxFeed_attached"
        elseif status == nil then
            refreshParking(self)
            status = state.status
        end
        box:addLine(i18n:getText("auxFeed_status"), i18n:getText(status), status == "auxFeed_invalid")
    end
end
