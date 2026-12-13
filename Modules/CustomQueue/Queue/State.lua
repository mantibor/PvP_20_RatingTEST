local addonName, ns = ...

-- ============================================================================
-- CONSTANTS & INTERNAL STATE
-- ============================================================================
local QueueState = { IDLE = 0, QUEUED = 1, MATCHED = 2 }

local customQueues = {
    { key = "SOLO_SHUFFLE", title = PVP_RATED_SOLO_SHUFFLE, maxPlayers = 6,  orderIndex = 999  },
    { key = "ARENA_5V5",    title = ARENA_BATTLES_5V5,      maxPlayers = 10, orderIndex = 1000 },
}

local currentState = QueueState.IDLE
local myQueueStartTime = 0
local myQueueServerTime = 0

local QueueRoster = {}
local hostNotified = {}

-- ============================================================================
-- CORE UTILITIES
-- ============================================================================
local function GetQueue(key)
    for _, q in ipairs(customQueues) do if q.key == key then return q end end
    return nil
end

local function GetActiveQueue()
    for _, q in ipairs(customQueues) do if q.startTime then return q end end
    return nil
end

function ns.HasQueueGroup()
    return IsInGroup(1) and (GetNumGroupMembers(1) or 0) > 1
end

function ns.IsAnyQueueActive()
    for _, q in ipairs(customQueues) do if q.startTime then return true end end
    return false
end

function ns.GetQueueState() return currentState end
function ns.GetQueueRoster() return QueueRoster end

function ns.GetQueueConstraints(queueKey)
    if not queueKey then
        local q = GetActiveQueue()
        queueKey = q and q.key
    end
    if queueKey == "ARENA_5V5" then
        return { teamSize = 5, totalPlayers = 10, healersPerTeam = 2, minSubscribersPerTeam = 1 }
    end
    return { teamSize = 3, totalPlayers = 6, healersPerTeam = 1, minSubscribersPerTeam = 1 }
end

function ns.RefreshQueueFrames()
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
end

-- ============================================================================
-- ROSTER MANAGEMENT
-- ============================================================================
local function RosterBucket(queueKey)
    if not queueKey then return nil end
    QueueRoster[queueKey] = QueueRoster[queueKey] or {}
    return QueueRoster[queueKey]
end

local function EncodeMember(member)
    local flags = ""
    if member.subscribed then flags = flags .. "S" end
    if member.appearOffline then flags = flags .. "A" end
    return (member.name or "") .. "|" .. (member.roles or "") .. "|" .. flags
end

function ns.DecodeQueueMember(token)
    local name, roles, flags = token:match("^([^|]+)|([^|]*)|([^|]*)$")
    if not name then return nil end
    return {
        name = name,
        roles = roles ~= "" and roles or nil,
        subscribed = flags:find("S", 1, true) ~= nil or nil,
        appearOffline = flags:find("A", 1, true) ~= nil or nil,
    }
end

function ns.GetQueueMyInfo(queueKey)
    local q = GetQueue(queueKey)
    local info = { queue = queueKey, time = (q and q.serverTime) or myQueueServerTime }
    local roles = {}
    local tank, healer, dps = GetPVPRoles()
    if tank then roles[#roles + 1] = "T" end
    if healer then roles[#roles + 1] = "H" end
    if dps then roles[#roles + 1] = "D" end
    if #roles > 0 then info.roles = table.concat(roles, ";") end
    -- GameLimitedMode_IsActive() == true у аккаунта без подписки
    if not GameLimitedMode_IsActive() then info.subscribed = true end
    local _, _, _, _, _, _, _, isAppearOffline = BNGetInfo()
    if isAppearOffline then info.appearOffline = true end
    return info
end

function ns.SerializeQueueInfo(info, echo)
    local parts = { "QS", info.queue, tostring(info.time) }
    if info.roles then parts[#parts + 1] = "R:" .. info.roles end
    if info.subscribed then parts[#parts + 1] = "S:1" end
    if info.appearOffline then parts[#parts + 1] = "A:1" end
    if echo then parts[#parts + 1] = "E:1" end
    parts[#parts + 1] = "V:" .. ns.QUEUE_BUILD
    local q = GetQueue(info.queue)
    if q and q.members and #q.members > 1 then
        local encoded = {}
        for _, member in ipairs(q.members) do encoded[#encoded + 1] = EncodeMember(member) end
        parts[#parts + 1] = "M:" .. table.concat(encoded, "~")
    end
    return table.concat(parts, ",")
end

function ns.RefreshQueueSelf(queueKey)
    local myName = ns.FormatNameRealm(UnitName("player"))
    local bucket = QueueRoster[queueKey]
    if not bucket then return end
    local entry = bucket[myName]
    if not entry then return end
    local now = GetTime()
    if entry.premade and entry.premade == myName then
        for _, data in pairs(bucket) do if data.premade == myName then data.recvTime = now end end
    else
        entry.recvTime = now
    end
end

local function RegisterSelf(queueKey, serverTime)
    local myName = ns.FormatNameRealm(UnitName("player"))
    local info = ns.GetQueueMyInfo(queueKey)
    local q = GetQueue(queueKey)
    local premade = (q and q.members and #q.members > 1) and myName or nil
    local bucket = RosterBucket(queueKey)
    bucket[myName] = {
        time = serverTime, queue = queueKey, recvTime = GetTime(),
        roles = info.roles, subscribed = info.subscribed,
        appearOffline = info.appearOffline, premade = premade,
    }
end

local function RegisterPremade(queueKey, serverTime, members, leaderName)
    local bucket = RosterBucket(queueKey)
    if not bucket or not members then return end
    for _, member in ipairs(members) do
        bucket[member.name] = {
            time = serverTime, queue = queueKey, recvTime = GetTime(),
            roles = member.roles, subscribed = member.subscribed,
            appearOffline = member.appearOffline, premade = leaderName,
        }
    end
end

local function UnregisterSelf(queueKey)
    local myName = ns.FormatNameRealm(UnitName("player"))
    local bucket = QueueRoster[queueKey]
    if not bucket then return end
    local entry = bucket[myName]
    if entry and entry.premade and entry.premade == myName then
        for name, data in pairs(bucket) do if data.premade == myName then bucket[name] = nil end end
    else
        bucket[myName] = nil
    end
end

function ns.ActivateLocalQueue(queueKey, serverTime, grouped)
    local q = GetQueue(queueKey)
    if not q or not serverTime or q.startTime then return end
    q.serverTime = serverTime
    q.grouped = grouped and true or nil
    q.startTime = GetTime() - math.max(0, GetServerTime() - serverTime)
    myQueueStartTime = q.startTime
    myQueueServerTime = serverTime
    currentState = QueueState.QUEUED
    PlaySound(SOUNDKIT.PVP_ENTER_QUEUE)
    ns.RefreshQueueFrames()
    ns.SaveQueueState()
end

local function DropLocalQueue(queueKey)
    local q = GetQueue(queueKey)
    if q then q.startTime, q.serverTime, q.found, q.grouped, q.members = nil, nil, nil, nil, nil end
    QueueRoster[queueKey] = nil
    hostNotified[queueKey] = nil
    ns.StopQueueHeartbeat(queueKey)
    if not ns.IsAnyQueueActive() then
        currentState = QueueState.IDLE
        myQueueStartTime, myQueueServerTime = 0, 0
    end
    ns.RefreshQueueFrames()
    ns.SaveQueueState()
end

-- ============================================================================
-- QUEUE JOIN / LEAVE
-- ============================================================================
function ns.JoinQueueByKey(key, skipRoleCheck)
    local q = GetQueue(key)
    if not q then return false end

    local hasTank, hasHealer, hasDps = GetPVPRoles()
    if not (hasTank or hasHealer or hasDps) then
        UIErrorsFrame:AddMessage(ERR_LFG_NO_ROLES_SELECTED, RED_FONT_COLOR:GetRGB())
        return false
    end
    if key == "ARENA_5V5" and ns.HasQueueGroup() and not UnitIsGroupLeader("player", 1) then return false end
    if q.startTime then
        UIErrorsFrame:AddMessage(ERR_BATTLEGROUND_DUPE_QUEUE, RED_FONT_COLOR:GetRGB())
        return false
    end
    if key == "ARENA_5V5" and ns.HasQueueGroup() then
        for i = 1, GetNumGroupMembers(1) - 1 do
            local unit = "party" .. i
            if UnitExists(unit) and UnitIsPlayer(unit) and not UnitIsUnit(unit, "player") and not UnitIsConnected(unit) then
                local shortName = UnitName(unit)
                local name, realm = shortName:match("^(.+)%-(.+)$")
                if name then
                    local myRealm = GetNormalizedRealmName()
                    if myRealm and realm == myRealm then shortName = name end
                end
                UIErrorsFrame:AddMessage(ERR_BATTLEGROUND_JOIN_TIMED_OUT:format(shortName), RED_FONT_COLOR:GetRGB())
                return false
            end
        end
    end

    local groupedJoin = key == "ARENA_5V5" and ns.HasQueueGroup() and UnitIsGroupLeader("player", 1)
    if groupedJoin and not skipRoleCheck then
        ns.StartQueueRoleCheck(key)
        return true
    end

    local serverTime = GetServerTime()
    q.found = math.random(1, math.max(q.maxPlayers - 1, 1))
    q.serverTime, q.startTime, q.grouped = serverTime, GetTime(), groupedJoin and true or nil
    myQueueStartTime, myQueueServerTime = q.startTime, serverTime
    currentState = QueueState.QUEUED

    if groupedJoin then
        q.members = ns.CollectGroupMembersForQueue(key)
        RegisterPremade(key, serverTime, q.members, ns.FormatNameRealm(UnitName("player")))
    else
        q.members = nil
        RegisterSelf(key, serverTime)
    end

    PlaySound(SOUNDKIT.PVP_ENTER_QUEUE)
    local joinMsg = (key == "ARENA_5V5" and ns.HasQueueGroup()) and ERR_GROUP_JOIN_BATTLEGROUND_S or ERR_SOLO_JOIN_BATTLEGROUND_S
    UIErrorsFrame:AddMessage(joinMsg:format(q.title), YELLOW_FONT_COLOR:GetRGB())
    DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(joinMsg:format(q.title)))

    ns.SendQueueStat(key)
    ns.StartQueueHeartbeat(key)
    ns.RefreshQueueFrames()
    ns.SaveQueueState()
    return true
end

function ns.LeaveQueueByKey(key)
    if ns.HasQueueGroup() and not UnitIsGroupLeader("player", 1) and key == "ARENA_5V5" then return false end
    local wasActive = ns.IsAnyQueueActive()

    local leaving = {}
    if key then
        local q = GetQueue(key)
        if q and q.startTime then leaving[#leaving + 1] = q.key end
    else
        for _, q in ipairs(customQueues) do if q.startTime then leaving[#leaving + 1] = q.key end end
    end
    if #leaving > 0 then ns.SendQueueLeave(leaving) end

    if key == "ARENA_5V5" and ns.HasQueueGroup() then ns.SendGroup("GN,LEAVE," .. key, "ALERT") end

    if key then
        local q = GetQueue(key)
        if q then q.startTime, q.serverTime, q.found, q.grouped, q.members = nil, nil, nil, nil, nil end
    else
        for _, q in ipairs(customQueues) do q.startTime, q.serverTime, q.found, q.grouped, q.members = nil, nil, nil, nil, nil end
    end

    if not ns.IsAnyQueueActive() then
        currentState = QueueState.IDLE
        myQueueStartTime, myQueueServerTime = 0, 0
        ns.StopQueueHeartbeat()
        wipe(QueueRoster)
        wipe(hostNotified)
        ns.SaveQueueState()
    elseif key then
        UnregisterSelf(key)
        ns.StopQueueHeartbeat(key)
        hostNotified[key] = nil
    end

    if wasActive then
        PlaySound(SOUNDKIT.LFG_DENIED)
        UIErrorsFrame:AddMessage(ERR_LFG_LEFT_QUEUE, YELLOW_FONT_COLOR:GetRGB())
        DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(ERR_LFG_LEFT_QUEUE))
        ns.RefreshQueueFrames()
    end
    return true
end

function ns.JoinSoloShuffle() return ns.JoinQueueByKey("SOLO_SHUFFLE") end
function ns.JoinArena5v5() return ns.JoinQueueByKey("ARENA_5V5") end

-- ============================================================================
-- GROUP ROSTER UPDATE
-- ============================================================================
local function LeaveGrouped()
    if not ns.HasQueueGroup() then return end
    if ns.IsWargamePaused and ns.IsWargamePaused() then return end

    local q = GetQueue("ARENA_5V5")
    if q and q.grouped then return end

    if ns.CancelQueueRoleCheck then ns.CancelQueueRoleCheck() end

    local arena = GetQueue("ARENA_5V5")
    if arena and arena.startTime then
        ns.LeaveQueueByKey("ARENA_5V5")
        if ns.ResetWargameState then ns.ResetWargameState() end
    end
end

function ns.HandleQueueGroupRosterUpdate()
    LeaveGrouped()
end

-- ============================================================================
-- SAVE / RESTORE / CLEAR
-- ============================================================================
function ns.SaveQueueState()
    if not PvP_20_RatingDB then return end
    PvP_20_RatingDB.QueueState = PvP_20_RatingDB.QueueState or {}
    local saved = PvP_20_RatingDB.QueueState
    saved.myQueueStartTime, saved.myQueueServerTime, saved.currentState = myQueueStartTime, myQueueServerTime, currentState
    saved.queues = {}
    for _, q in ipairs(customQueues) do
        if q.startTime then
            saved.queues[q.key] = { startTime = q.startTime, serverTime = q.serverTime, found = q.found, grouped = q.grouped, members = q.members }
        end
    end
    local myName = ns.FormatNameRealm(UnitName("player"))
    saved.roster = {}
    for queueKey, bucket in pairs(QueueRoster) do
        local copy = {}
        for nameRealm, data in pairs(bucket) do
            if nameRealm ~= myName or data.premade then
                copy[nameRealm] = { time = data.time, roles = data.roles, subscribed = data.subscribed, appearOffline = data.appearOffline, premade = data.premade }
            end
        end
        if next(copy) then saved.roster[queueKey] = copy end
    end
end

function ns.RestoreQueueState()
    if not PvP_20_RatingDB or not PvP_20_RatingDB.QueueState then return end
    local saved = PvP_20_RatingDB.QueueState
    myQueueStartTime = saved.myQueueStartTime or 0
    myQueueServerTime = saved.myQueueServerTime or 0
    currentState = saved.currentState or QueueState.IDLE

    if saved.queues then
        for _, q in ipairs(customQueues) do
            local s = saved.queues[q.key]
            if s then
                q.found, q.grouped, q.members, q.serverTime = s.found, s.grouped, s.members, s.serverTime
                q.startTime = s.serverTime and (GetTime() - math.max(0, GetServerTime() - s.serverTime)) or GetTime()
            end
        end
    end

    if saved.roster then
        for key, data in pairs(saved.roster) do
            if data.time and data.queue then
                local bucket = RosterBucket(data.queue)
                bucket[key] = { time = data.time, queue = data.queue, recvTime = GetTime(), roles = data.roles, subscribed = data.subscribed, appearOffline = data.appearOffline, premade = data.premade }
            else
                for nameRealm, entry in pairs(data) do
                    if type(entry) == "table" and entry.time then
                        local bucket = RosterBucket(key)
                        bucket[nameRealm] = { time = entry.time, queue = key, recvTime = GetTime(), roles = entry.roles, subscribed = entry.subscribed, appearOffline = entry.appearOffline, premade = entry.premade }
                    end
                end
            end
        end
    end

    if ns.IsAnyQueueActive() then
        for _, q in ipairs(customQueues) do
            if q.startTime then
                local iAmGroupedMember = q.grouped and ns.HasQueueGroup() and not UnitIsGroupLeader("player", 1)
                if not iAmGroupedMember then
                    if q.members and #q.members > 1 then
                        RegisterPremade(q.key, q.serverTime, q.members, ns.FormatNameRealm(UnitName("player")))
                    else
                        RegisterSelf(q.key, q.serverTime)
                    end
                    ns.SendQueueStat(q.key)
                    ns.StartQueueHeartbeat(q.key)
                end
            end
        end
        ns.RefreshQueueFrames()
    end
end

function ns.ClearQueueState()
    if PvP_20_RatingDB then PvP_20_RatingDB.QueueState = nil end
    for _, q in ipairs(customQueues) do q.startTime, q.serverTime, q.found, q.grouped, q.members = nil, nil, nil, nil, nil end
    myQueueStartTime, myQueueServerTime = 0, 0
    currentState = QueueState.IDLE
    wipe(QueueRoster)
    ns.StopQueueHeartbeat()
end

-- ============================================================================
-- EXPORTS
-- ============================================================================
function ns.SetQueueMatched()
    if not ns.IsAnyQueueActive() then return end
    currentState = QueueState.MATCHED
    for _, q in ipairs(customQueues) do if q.startTime then q.found = q.maxPlayers end end
    ns.RefreshQueueFrames()
end

function ns.UpdateQueueFound(key, found)
    local q = GetQueue(key)
    if q and q.startTime then
        q.found = math.min(found, q.maxPlayers)
        ns.RefreshQueueFrames()
    end
end

function ns.QueueFriendSender(queueKey, a, b)
    local known = hostFindResults and hostFindResults[queueKey]
    if not known or not a or not b then return nil end
    local ra, rb = known[a], known[b]
    if ra and ra.friends and ra.friends[b] then return a end
    if rb and rb.friends and rb.friends[a] then return b end
    return nil
end

-- hostFindResults заполняется в Network.lua; ссылка на ту же таблицу
hostFindResults = ns._queueHostFindResults or {}
ns._queueHostFindResults = hostFindResults