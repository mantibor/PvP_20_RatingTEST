local addonName, ns = ...

local L = ns.L
local QUERY_TIMEOUT = 0.3

-- ============================================================================
-- QUEUE STATE CHECK
-- ============================================================================
function ns.CheckWargameQueueState()
    local inQueue, paused = false, true
    for i = 1, NUM_LE_LFG_CATEGORYS do
        local mode, submode = GetLFGMode(i)
        if mode and submode ~= "noteleport" then
            inQueue = true
            if mode == "queued" or mode == "abandonedInDungeon" or mode == "rolecheck" or mode == "proposal" then
                paused = false
            end
        end
    end
    if C_LFGList and select(2, C_LFGList.GetNumApplications()) > 0 then
        inQueue = true
        for _, app in ipairs(C_LFGList.GetApplications()) do
            if select(2, C_LFGList.GetApplicationInfo(app)) == "applied" then paused = false; break end
        end
    end
    for i = 1, GetMaxBattlefieldID() do
        local status, _, _, _, suspend = GetBattlefieldStatus(i)
        if status and status ~= "none" then
            inQueue = true
            if status == "queued" and not suspend then paused = false end
        end
    end
    for i = 1, MAX_WORLD_PVP_QUEUES do
        local status = GetWorldPVPQueueStatus(i)
        if status and status ~= "none" then
            inQueue = true
            if status == "queued" then paused = false end
        end
    end
    if C_PetBattles and C_PetBattles.GetPVPMatchmakingInfo() == "queued" then inQueue, paused = true, false end
    local inProgress, _, _, _, _, isBG = GetLFGRoleUpdate()
    if inProgress and isBG then inQueue, paused = true, false end
    local rcInProgress, rcIsBG = GetLFGReadyCheckUpdate()
    if rcInProgress and rcIsBG then inQueue, paused = true, false end
    if CanHearthAndResurrectFromArea() then inQueue, paused = true, false end
    return (inQueue and paused) and L["You cannot start a War Game while in a suspended queue state."] or nil
end

-- ============================================================================
-- RESPONSE VALIDATION
-- ============================================================================
function ns.ValidateWargameTarget(response, targetName, isSpectator, myData)
    if not response then return nil, nil end
    if not isSpectator and myData and response.groupSize ~= myData.groupSize then
        return L["You cannot start a War Game because %s's group size does not match yours."]:format(targetName)
    end
    if response.suspendedQueue then
        return L["You cannot start a War Game because %s's group is in a suspended queue state."]:format(targetName)
    end
    if response.inLFGList then
        return L["You cannot start a War Game because %s's group has an active LFG listing."]:format(targetName)
    end
    if response.hasOffline then
        return L["You cannot start a War Game because one of %s's group members is disconnected."]:format(targetName)
    end
    if response.hasOtherParty then
        return L["You cannot start a War Game because one of %s's group members is in instance group."]:format(targetName)
    end
    if response.hasDead then
        return L["You cannot start a War Game because one of %s's group members is dead."]:format(targetName)
    end
    local leaderInfo = ns.FindBNetFriendByNameRealm(response.leaderName)
    if not leaderInfo then
        return L["You cannot start a War Game because %s's leader is not in your friend list (%s)."]:format(targetName, response.leaderName)
    end
    if not isSpectator and myData and ns.GetWargameLevelBracket(myData.leaderLevel) ~= ns.GetWargameLevelBracket(response.leaderLevel) then
        return L["You cannot start a War Game because you and the group leader of %s are in different level ranges."]:format(targetName)
    end
    return nil, leaderInfo
end

-- ============================================================================
-- QUERY TARGET LEADER
-- ============================================================================
function ns.QueryWargameTargetLeader(targetNameRealm, callback, callbackArgs)
    local pending = ns.GetWargameFramePendingQueries()
    local prev = pending[targetNameRealm]
    if prev and prev.timer then prev.timer:Cancel() end

    local queryData = { callback = callback, callbackArgs = callbackArgs }
    ns.SetWargameFramePendingQuery(targetNameRealm, queryData)
    ns.SendWhisper("VQ", targetNameRealm, "ALERT")

    queryData.timer = C_Timer.NewTimer(QUERY_TIMEOUT, function()
        local p = ns.GetWargameFramePendingQueries()[targetNameRealm]
        if p then
            ns.ClearWargameFramePendingQuery(targetNameRealm)
            if p.callback then p.callback(p.callbackArgs, targetNameRealm) end
        end
    end)
end

-- ============================================================================
-- MESSAGE HANDLERS (VQ / VR)
-- ============================================================================
local function OnValidationQuery(sender, payload, distribution, isSelf)
    local suspended = ns.CheckWargameQueueState() ~= nil
    local inLFGList = C_LFGList and (select(2, C_LFGList.GetNumApplications()) > 0 or C_LFGList.HasActiveEntryInfo())
    local dead, offline, otherParty = false, false, false
    local token, max = ns.GetWargameFrameGroupUnitToken()
    for i = 1, max do
        local unit = token .. i
        if UnitIsDeadOrGhost(unit) then dead = true
        elseif not UnitIsConnected(unit) then offline = true
        elseif UnitInOtherParty(unit) then otherParty = true end
    end
    local leaderUnit = "player"
    local prefix, maxG = IsInRaid(1) and "raid" or "party", IsInRaid(1) and math.min(GetNumGroupMembers(1) or 0, 40) or 4
    for i = 1, maxG do
        if UnitIsGroupLeader(prefix .. i) then leaderUnit = prefix .. i; break end
    end
    local validationStr = string.format("%s,%s,%s,%s,%s,%d,%s,%d",
        tostring(suspended), tostring(inLFGList), tostring(dead), tostring(offline),
        tostring(otherParty), ns.GetWargameFrameGroupSize(),
        ns.FormatNameRealm(UnitName(leaderUnit)), UnitLevel(leaderUnit) or 0)
    ns.SendWhisper("VR," .. validationStr, sender, "ALERT")
end

local function OnValidationResponse(sender, payload, distribution, isSelf)
    local pending = ns.GetWargameFramePendingQueries()[sender]
    if not pending then return end
    if pending.timer then pending.timer:Cancel() end

    -- payload: "VR,<suspended>,<inLFGList>,<dead>,<offline>,<otherParty>,<groupSize>,<leaderName>,<leaderLevel>"
    local data = {}
    for val in payload:gmatch("([^,]+)") do data[#data + 1] = val end
    -- data[1] == "VR", data[2..9] — значения

    if #data >= 9 then
        pending.response = {
            suspendedQueue = data[2] == "true",
            inLFGList = data[3] == "true",
            hasDead = data[4] == "true",
            hasOffline = data[5] == "true",
            hasOtherParty = data[6] == "true",
            groupSize = tonumber(data[7]) or 0,
            leaderName = data[8],
            leaderLevel = tonumber(data[9]) or 0,
            sender = sender,
        }
    end
    if pending.callback then pending.callback(pending.callbackArgs, sender) end
end

ns.RegisterMessageHandler("VQ", OnValidationQuery)
ns.RegisterMessageHandler("VR", OnValidationResponse)