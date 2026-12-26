-- NOsi functions are Osi function workarounds via ScriptExtender
NOsi = {}
NOsi.__index = NOsi


------------------------------------------------------------------------
-- Teleport
------------------------------------------------------------------------


---@param character string -- uuid of an entity
---@param character2 string -- uuid of an entity to "teleport to"
function NOsi.TeleportTo(character, character2)

        -- print("Calling NOsi.TeleportTo")

    if Ext.IsServer() then
        Debug.Print("NOsi.TeleportTo is not available on the Server")
        return
    else
        local entity = Ext.Entity.Get(character)
        local entity2 = Ext.Entity.Get(character2)
        if not entity then
                Debug.Print("Character " .. character .. " is not an entity")
                return
        elseif not entity2 then
                Debug.Print("Character " .. character2 .. " is not an entity")
                return
        else
                -- print("Transforming")
                local targetposition = entity2.Transform.Transform.Translate
                entity.Transform.Transform.Translate = targetposition
                entity.Visual.Visual:SetWorldTranslate(targetposition)
                Camera:SnapCameraTo(entity)
        end
    end 
end

---@param character string -- uuid of an entity
---@param position table   -- table of {x,y,z}
---@param snapCamera boolean|nil -- pass false to move without yanking the camera
function NOsi.TeleportToPosition(character, position, snapCamera)

        -- print("teleporting ", character ," to position ")
        -- _D(position)

    if Ext.IsServer() then
        Debug.Print("NOsi.TeleportToPosition is not available on the Server")
        return
    else
        local entity = Ext.Entity.Get(character)
        if not entity then
                Debug.Print("Character" .. character .. " is not an entity")
                return
        else
                if entity.Transform and entity.Transform.Transform then
                    entity.Transform.Transform.Translate = position
                end
                if entity.Visual and entity.Visual.Visual then
                    entity.Visual.Visual:SetWorldTranslate(position)
                    if snapCamera ~= false then
                        Camera:SnapCameraTo(entity)
                    end
                end
        end
    end 
end


------------------------------------------------------------------------
-- Rotate
------------------------------------------------------------------------

-- use a helper object and Osi to make an entity rotate
---@param uuid string
---@return helper uuid - Helper object that the entity can later look towards with Osi.SteerTo
function Entity:SaveEntityRotation(uuid)
    local entityPosition = {}
    entityPosition.x,entityPosition.y,entityPosition.z = Osi.GetPosition(uuid)
    local entityRotation = {}
    entityRotation.x,entityRotation.y,entityRotation.z = Osi.GetRotation(uuid)
    local entityDegree = Math.DegreeToRadian(entityRotation.y)
    local distanceAwayFromEntity = 1 -- Can be changed
    local x = entityPosition.x + (distanceAwayFromEntity * math.cos(entityDegree))
    local y = entityPosition.y + (distanceAwayFromEntity * math.sin(entityDegree))
    local z = entityPosition.z

    -- Creates and returns the helper object spawned at a distance based on entity rotation to store it to later steer towards
    local helper = Osi.CreateAt("06f96d65-0ee5-4ed5-a30a-92a3bfe3f708", x, y, z, 0, 0, "")
    return helper
end

-- Finds the angle degree of an entity based on position difference to a target
---@param entity string - The entities uuid
---@param target string - The targets uuid
function Entity:FindAngleToTarget(entity, target)
        local entityPos = {}
        local targetPos = {}
        entityPos.y, entityPos.x,entityPos.z = Osi.GetPosition(entity)
        targetPos.y, targetPos.x,targetPos.z = Osi.GetPosition(target)
        local dif = {
                y = entityPos.y - targetPos.y,
                x = entityPos.x - targetPos.x,
                z = entityPos.z - targetPos.z,  
        }
        local degree = math.atan(dif.y, dif.x)
        return degree
end

---@param character string -- uuid of an entity
---@param position number   -- number (radian)
function NOsi.SetRotate(character, position)
    if Ext.IsServer() then
        Debug.Print("NOsi.RotateToPosition is not available on the Server")
        return
    else
        local entity = Ext.Entity.Get(character)
        if not entity then
                Debug.Print("Character" .. character .. " is not an entity")
                return
        elseif entity.Steering then
                entity.Steering.TargetRotation = position
        elseif entity.Visual and entity.Visual.Visual and type(position) == "number" then
                -- Props have no steering. Match the yaw on the visual directly.
                local half = position * 0.5
                pcall(function()
                        entity.Visual.Visual:SetWorldRotate({0, math.sin(half), 0, math.cos(half)})
                end)
        end
    end 
end

-- Don't touch, this works
function NOsi.RotateByDegree(character, degree)
        if degree and type(degree) == "string" then
                degree = tonumber(degree)
        elseif degree and type(degree) == "number" then
                -- Do nothing           
        elseif not degree or (type(degree) ~= "string" and type(degree) ~= "number") then
                        Debug.Print("Not a valid number")
                return 
        end

        if Ext.IsServer() then
                Debug.Print("NOsi.RotateToPosition is not available on the Server")
                return
        elseif Ext.IsClient() then
                local entity = Ext.Entity.Get(character)
                if not entity then
                        Debug.Print("Character" .. character .. " is not an entity")
                        return
                else
                        local currentRotation = entity.Steering.TargetRotation
                        local radian = Math.DegreeToRadian(degree)
                        local newRotation = currentRotation + radian
                        entity.Steering.TargetRotation = newRotation
                end
        end
end             

function NOsi.RotateToPosition(character, position)

        if Ext.IsServer() then
                Debug.Print("NOsi.RotateToPosition is not available on the Server")
                return
        elseif Ext.IsClient() then
                local entity = Ext.Entity.Get(character)
                if not entity then
                        Debug.Print("Character" .. character .. " is not an entity")
                        return
                elseif not position then
                        Debug.Print("Not a valid position to rotate towards")
                        return
                else
                        local entityPos = entity.Transform.Transform.Translate
                        local targetPos = position
                        local dif = {
                                y = entityPos[1] - targetPos[1],
                                x = entityPos[2] - targetPos[2],
                                z = entityPos[3] - targetPos[3],  
                        }
                        local angle = Ext.Math.Atan2(dif.y, dif.x)
                        local degree = math.deg(angle)

                        local currentRotation = entity.Steering.TargetRotation
                        local newRotation = currentRotation + degree
                        local newRotRadian = Math.DegreeToRadian(newRotation)
                        entity.Steering.TargetRotation = newRotRadian
                end
        end 
end

function NOsi.RotateTo(character, character2)
        if Ext.IsServer() then
                Debug.Print("NOsi.RotateToPosition is not available on the Server")
                return
        elseif Ext.IsClient() then

                local entity = Ext.Entity.Get(character)
                local entity2 = Ext.Entity.Get(character2)
                if not entity then
                        Debug.Print("Character" .. character .. " is not an entity")
                        return
                elseif not entity2 then
                        Debug.Print("Character" .. character2 .. " is not an entity")
                        return
                else
                        local entityPos = entity.Transform.Transform.Translate
                        local targetPos = entity2.Transform.Transform.Translate
                        local currentRotation = entity.Transform.Transform.RotationQuat
                        local dif = {
                                y = entityPos[1] - targetPos[1],
                                x = entityPos[2] - targetPos[2],
                                z = entityPos[3] - targetPos[3],  
                        }
                        local degree = math.atan(dif.y, dif.x)
                        --local newRotation = {currentRotation[1], degree, currentRotation[3], currentRotation[4]}
                        --entity.Transform.Transform.RotationQuat = newRotation
                        --entity.Visual.Visual:SetWorldRotate(newRotation)

                        local function checkIfVisualExists(entity)
                                if entity.Visual then
                                        if entity.Visual.Visual then
                                                return true
                                        else
                                                return false
                                        end
                                else
                                        return false
                                end
                        end
                        local function recurseCheckVisualAndRotate(entity)
                                Ext.Timer.WaitFor(50, function()
                                        if checkIfVisualExists then
                                                entity.Visual.Visual:SetWorldRotate(entity2.Transform.Transform.RotationQuat)
                                                return true
                                        end
                                        return recurseCheckVisualAndRotate(entity)
                                end)
                        end

                        if entity.Steering then
                                entity.Steering.TargetRotation = degree

                        else
                                recurseCheckVisualAndRotate(entity) -- Recursive check until visual exists so we can rotate
                        end
                end
        end
end

function NOsi.CopyRotation(character, character2)
        if Ext.IsServer() then
                Debug.Print("NOsi.RotateToPosition is not available on the Server")
                return
        elseif Ext.IsClient() then
                local entity = Ext.Entity.Get(character)
                local entity2 = Ext.Entity.Get(character2)
                if not entity then
                        Debug.Print("Character" .. character .. " is not an entity")
                        return
                elseif not entity2 then
                        Debug.Print("Character" .. character2 .. " is not an entity")
                        return
                else
                        local entitySteeringRotation = entity.Steering.TargetRotation
                        local entity2SteeringRotation = entity2.Steering.TargetRotation
                        entity.Steering.TargetRotation = entity2SteeringRotation
                end
        end
end

-- use a helper object and Osi to make an entity rotate
---@param entity uuid
---@param helper uuid - helper object 
function Entity:RotateEntity(uuid, helper)
    Osi.SteerTo(uuid, helper, 1)
end


Lunisole = {}

function Lunisole.Rotate(character, location)
    local char = Ext.Entity.Get(character)
    local charTransform = char.Transform.Transform
    local charx = charTransform.Translate[1]
    local chary = charTransform.Translate[3]
    local vecx = charx - location[1]
    local vecy = chary - location[3]
    local RadToLookAt = Ext.Math.Atan2(vecx,vecy)
    if char.Steering then
        char.Steering.TargetRotation = RadToLookAt
    elseif char.Visual then
        local yaw = RadToLookAt

        -- Convert yaw (radians) to quaternion (Y axis only)
        local half = yaw * 0.5
        local qx = 0
        local qy = math.sin(half)
        local qz = 0
        local qw = math.cos(half)

        char.Visual.Visual:SetWorldRotate({qx, qy, qz, qw})
    else
        Debug.Print("Can't rotate Entity " .. char.Uuid.EntityUuid)
    end
end



if Ext.IsClient() then
        Event.RequestTeleport:SetHandler(function (payload)

                local character = payload.character
                local targetPosition = payload.target

                -- print("received teleport request for ", character, " to ", targetPosition)

                if type(targetPosition) == "table" then
                        -- targetPosition is coordinates
                        NOsi.TeleportToPosition(character, targetPosition)
                else
                        -- targetposition is another character
                        NOsi.TeleportTo(character, targetPosition)
                end
        end)


        Event.RequestRotation:SetHandler(function (payload)

                -- print("received rotation request")
                -- _D(payload)

                local character = payload.character
                local radRotationOrEntity = payload.target

                if type(radRotationOrEntity) == "number" then -- 81
                        -- targetPosition is coordinates
                        NOsi.SetRotate(character, radRotationOrEntity)
                elseif type(radRotationOrEntity) == "table" then -- x,y,z

                        --NOsi.RotateToPosition(character, targetRotation)
                        Lunisole.Rotate(character, radRotationOrEntity)
                else
                        -- targetposition is another character
                        NOsi.RotateTo(character, radRotationOrEntity)
                end
        end)

        -- Scene start stacks every body on one point and one facing. The first
        -- write is easy to lose: a motionless character ignores the rotation
        -- until steering wakes, and a late transform update pulls them apart
        -- again. Keep measuring and only snap again when they are actually off.
        local activeAlign = {}
        -- Loose on purpose. A failed snap leaves the bodies where they were standing,
        -- or turned toward each other. A pose that already lined up only drifts a little,
        -- and correcting that would pull a good scene apart.
        local ALIGN_POS_EPS = 0.20
        local ALIGN_YAW_EPS = 0.26
        local ALIGN_MAX_ATTEMPTS = 4

        local function alignList(list)
                local out = {}
                if type(list) ~= "table" then
                        return out
                end
                if list[1] ~= nil then
                        for _, uuid in ipairs(list) do
                                out[#out + 1] = uuid
                        end
                else
                        for _, uuid in pairs(list) do
                                if type(uuid) == "string" then
                                        out[#out + 1] = uuid
                                end
                        end
                end
                return out
        end

        local function alignCoords(value)
                if type(value) ~= "table" then
                        return nil
                end
                local x = value[1] or value.x
                local y = value[2] or value.y
                local z = value[3] or value.z
                if x == nil or y == nil or z == nil then
                        return nil
                end
                return x, y, z
        end

        local function alignYawDelta(a, b)
                local d = (a - b) % (math.pi * 2)
                if d > math.pi then
                        d = d - (math.pi * 2)
                end
                return math.abs(d)
        end

        local function bodyIsAligned(uuid, position, yaw)
                local entity = Ext.Entity.Get(uuid)
                if not entity or not entity.Transform or not entity.Transform.Transform then
                        return false
                end
                local x, y, z = alignCoords(entity.Transform.Transform.Translate)
                if x == nil then
                        return false
                end
                local dx = x - position[1]
                local dy = y - position[2]
                local dz = z - position[3]
                if (dx * dx + dy * dy + dz * dz) > (ALIGN_POS_EPS * ALIGN_POS_EPS) then
                        return false
                end
                if entity.Steering and entity.Steering.TargetRotation ~= nil then
                        if alignYawDelta(entity.Steering.TargetRotation, yaw) > ALIGN_YAW_EPS then
                                return false
                        end
                end
                return true
        end

        local function bodiesAreAligned(characters, position, yaw)
                for _, uuid in ipairs(characters) do
                        if not bodyIsAligned(uuid, position, yaw) then
                                return false
                        end
                end
                return true
        end

        local function placeBody(uuid, position, yaw)
                pcall(NOsi.TeleportToPosition, uuid, position, false)
                pcall(NOsi.SetRotate, uuid, yaw)
        end

        -- A tiny move is enough for a frozen character to accept the next rotation.
        local function wakeBody(uuid)
                local entity = Ext.Entity.Get(uuid)
                if not entity or not entity.Transform or not entity.Transform.Transform then
                        return
                end
                local x, y, z = alignCoords(entity.Transform.Transform.Translate)
                if x == nil then
                        return
                end
                pcall(NOsi.TeleportToPosition, uuid, {x + 0.1, y, z}, false)
        end

        Event.AlignScene:SetHandler(function(payload)
                if type(payload) ~= "table" or not payload.sceneId then
                        return
                end
                if payload.cancel then
                        activeAlign[payload.sceneId] = nil
                        return
                end

                local position = {alignCoords(payload.position)}
                if position[1] == nil then
                        return
                end
                local yaw = payload.yaw or 0
                local token = payload.token or payload.sceneId
                local characters = alignList(payload.characters)
                local props = alignList(payload.props)
                if #characters == 0 then
                        return
                end

                activeAlign[payload.sceneId] = token

                local function stillActive()
                        return activeAlign[payload.sceneId] == token
                end

                local function placeAll()
                        for _, uuid in ipairs(characters) do
                                placeBody(uuid, position, yaw)
                        end
                        for _, uuid in ipairs(props) do
                                placeBody(uuid, position, yaw)
                        end
                end

                local function check(n, confirmed)
                        if not stillActive() then
                                return
                        end
                        Ext.Timer.WaitFor(confirmed and 250 or 120, function()
                                if not stillActive() then
                                        return
                                end
                                if bodiesAreAligned(characters, position, yaw) then
                                        if confirmed then
                                                activeAlign[payload.sceneId] = nil
                                                return
                                        end
                                        -- Lined up once. Look again so a late position update
                                        -- cannot leave them apart after we already stopped.
                                        check(n, true)
                                        return
                                end
                                if n >= ALIGN_MAX_ATTEMPTS then
                                        activeAlign[payload.sceneId] = nil
                                        return
                                end
                                Debug.Print("Scene bodies were not lined up; correcting alignment (" .. tostring(n) .. "/" .. tostring(ALIGN_MAX_ATTEMPTS) .. ").")
                                for _, uuid in ipairs(characters) do
                                        if not bodyIsAligned(uuid, position, yaw) then
                                                wakeBody(uuid)
                                        end
                                end
                                Ext.Timer.WaitFor(80, function()
                                        if not stillActive() then
                                                return
                                        end
                                        placeAll()
                                        check(n + 1, false)
                                end)
                        end)
                end

                for _, uuid in ipairs(characters) do
                        wakeBody(uuid)
                end
                Ext.Timer.WaitFor(80, function()
                        if not stillActive() then
                                return
                        end
                        placeAll()
                        check(1, false)
                end)
        end)
end

