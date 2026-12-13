local addonName, ns = ...

-- ============================================================================
-- INTERNAL STATE
-- ============================================================================
local heartbeatTimers = {}
local lastRosterEcho = {}

local OFFLINE_TTL = 300
local whisperOfflineUntil = {}
local whisperedAt = {}
local HEARD_TTL = 100
local lastHeard = {}

local communityScanScheduled = false
local communityMembers = nil

-- hostFindResults — общая со State.lua таблица (см. конец State.lua)
local hostFindResults = ns._queueHostFindResults
if not hostFindResults then
    hostFindResults = {}
    ns._queueHostFindResults = hostFindResults
end

-- ============================================================================
-- UTILITIES
-- ============================================================================
local function GetQueue(key)
    for _, q in ipairs({
        { key = "SOLO_SHUFFLE" }, { key = "ARENA_5V5" },
    }) do if q.key == key then return q end end
    return nil
end

local function BNetOnline(nameRealm)
    if not nameRealm then return false end
    local acc = ns.FindBNetFriendByNameRealm(nameRealm)
    return acc and acc.gameAccountInfo and acc.gameAccountInfo.isOnline and acc.gameAccountInfo.clientProgram == BNET_CLIENT_WOW
end

local function IsGuildMember(nameRealm)
    if not IsInGuild() or not nameRealm then return false end
    for i = 1, GetNumGuildMembers() do
        local name = GetGuildRosterInfo(i)
        if name and ns.FormatNameRealm(name) == nameRealm then return true end
    end
    return false
end

local function GuildNameSet()
    local set = {}
    if not IsInGuild() then return set end
    for i = 1, GetNumGuildMembers() do
        local name = GetGuildRosterInfo(i)
        if name then set[ns.FormatNameRealm(name)] = true end
    end
    return set
end

-- ============================================================================
-- COMMUNITY SCAN
-- ============================================================================
function ns.ScheduleCommunityScan()
    if communityScanScheduled then return end
    communityScanScheduled = true
    C_Timer.After(1.0, function()
        communityScanScheduled = false

        if not (C_Club and C_Club.GetSubscribedClubs and C_Club.GetClubMembers and C_Club.GetMemberInfo) then
            communityMembers = nil
            return
        end

        local result = {}
        local ONLINE = Enum and Enum.ClubMemberPresence and Enum.ClubMemberPresence.Online

        for _, club in ipairs(C_Club.GetSubscribedClubs() or {}) do
            local clubId = club.clubId
            if clubId then
                local list = {}
                for _, memberId in ipairs(C_Club.GetClubMembers(clubId) or {}) do
                    local info = C_Club.GetMemberInfo(clubId, memberId)
                    if info and info.presence == ONLINE then
                        local name, level = info.name, info.level
                        if name and not (issecretvalue and issecretvalue(name))
                        and level and not (issecretvalue and issecretvalue(level)) then
                            local nameRealm = ns.FormatNameRealm(name)
                            if nameRealm and ns.IsInWhitelist(nameRealm) and ns.IsLevel(level) then
                                list[#list + 1] = { name = nameRealm, level = level, memberId = memberId }
                            end
                        end
                    end
                end
                if #list > 0 then result[clubId] = list end
            end
        end

        communityMembers = next(result) and result or nil
    end)
end

-- ============================================================================
-- ONLINE TARGETS & MARK HEARD
-- ============================================================================
local function OnlineTargets(wl)
    local online, now = {}, GetTime()
    if communityMembers then
        for _, list in pairs(communityMembers) do
            for _, m in ipairs(list) do online[m.name] = true end
        end
    end
    for nameRealm, at in pairs(lastHeard) do
        if now - at < HEARD_TTL then online[nameRealm] = true else lastHeard[nameRealm] = nil end
    end
    if C_FriendList and C_FriendList.GetNumFriends then
        for i = 1, C_FriendList.GetNumFriends() do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info and info.connected and info.name then online[ns.FormatNameRealm(info.name)] = true end
        end
    end
    for nameRealm in pairs(wl) do
        if type(nameRealm) == "string" and not online[nameRealm] and BNetOnline(nameRealm) then
            online[nameRealm] = true
        end
    end
    return online
end

function ns.MarkHeard(sender)
    local nameRealm = ns.FormatNameRealm(sender)
    if nameRealm then
        whisperOfflineUntil[nameRealm] = nil
        lastHeard[nameRealm] = GetTime()
    end
end

-- ============================================================================
-- SEND QUEUE MESSAGE
-- ============================================================================
function ns.SendQueueMessage(payload)
    local inGuild = {}
    if IsInGuild() then
        ns.SendGuild(payload, "ALERT")
        inGuild = GuildNameSet()
    end
    local wl = ns.GetWhitelistDB()
    if type(wl) ~= "table" then return end
    local me = ns.FormatNameRealm(UnitName("player"))
    local now = GetTime()
    local online = OnlineTargets(wl)
    for nameRealm in pairs(wl) do
        if type(nameRealm) == "string" and online[nameRealm] and nameRealm ~= me
        and not ns.IsBlacklisted(nameRealm) and not inGuild[nameRealm]
        and (whisperOfflineUntil[nameRealm] or 0) < now then
            whisperedAt[nameRealm] = now
            ns.SendWhisper(payload, nameRealm, "ALERT")
        end
    end
end

-- Фильтр «Персонаж не найден»
do
    local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S
    local pattern = fmt and ("^" .. fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$")
    local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if pattern and addFilter then
        addFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
            if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return false end
            local name = msg:match(pattern)
            local nameRealm = name and ns.FormatNameRealm(name)
            local sentAt = nameRealm and whisperedAt[nameRealm]
            if sentAt and GetTime() - sentAt < 10 then
                whisperOfflineUntil[nameRealm] = GetTime() + OFFLINE_TTL
                return true
            end
            return false
        end)
    end
end

-- ============================================================================
-- HEARTBEAT
-- ============================================================================

function ns.SendQueueStat(queueKey)
    if ns.IsQueueSuspended() then return end
    if queueKey == "ARENA_5V5" and ns.HasQueueGroup() then
        if not UnitIsGroupLeader("player", 1) or IsInGroup(2) then return end
        for i = 1, GetNumGroupMembers(1) do
            local unit = "party" .. i
            if UnitExists(unit) and UnitInOtherParty(unit) then return end
        end
    end
    ns.RefreshQueueSelf(queueKey)
    local payload = ns.SerializeQueueInfo(ns.GetQueueMyInfo(queueKey))
    ns.SendQueueMessage(payload)
    local q = GetQueue(queueKey)
    if q and q.grouped then ns.SendGroup(payload, "ALERT") end
end

function ns.StartQueueHeartbeat(queueKey)
    if not queueKey or heartbeatTimers[queueKey] then return end
    heartbeatTimers[queueKey] = C_Timer.NewTicker(90, function()
        if not heartbeatTimers[queueKey] then return end
        local q = GetQueue(queueKey)
        if q and q.startTime then ns.SendQueueStat(queueKey)
        else heartbeatTimers[queueKey]:Cancel(); heartbeatTimers[queueKey] = nil end
    end)
end

function ns.StopQueueHeartbeat(queueKey)
    if not queueKey then
        for key, timer in pairs(heartbeatTimers) do timer:Cancel(); heartbeatTimers[key] = nil end
        return
    end
    if heartbeatTimers[queueKey] then heartbeatTimers[queueKey]:Cancel(); heartbeatTimers[queueKey] = nil end
end

function ns.SendQueueLeave(leavingKeys)
    if not leavingKeys or #leavingKeys == 0 then return end
    local parts = { "QL" }
    for _, key in ipairs(leavingKeys) do parts[#parts + 1] = key end
    local payload = table.concat(parts, ",")
    ns.SendQueueMessage(payload)
    if ns.HasQueueGroup() then ns.SendGroup(payload, "ALERT") end
end

-- ============================================================================
-- HOST ELECTION
-- ============================================================================
local function CleanStaleRoster()
    local now = GetTime()
    for queueKey, bucket in pairs(ns.GetQueueRoster()) do
        for nameRealm, data in pairs(bucket) do
            if data.recvTime and (now - data.recvTime) > 100 then
                bucket[nameRealm] = nil
                hostNotified[queueKey] = nil
            end
        end
    end
end

local function CanBeHost(nameRealm, data)
    return data and (not data.premade or data.premade == nameRealm)
end

local function SendHostList(queueKey, hostNameRealm)
    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket then return end
    local validNames = {}
    for nameRealm in pairs(bucket) do validNames[#validNames + 1] = nameRealm end
    if #validNames == 0 then return end
    local message = "HQ," .. queueKey .. "," .. table.concat(validNames, ";")
    for nameRealm in pairs(bucket) do
        if nameRealm ~= hostNameRealm then ns.SendWhisper(message, nameRealm, "ALERT") end
    end
end

local function CollectHostOwnFriends(queueKey, hostNameRealm)
    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket then return end
    local own = {}
    for nameRealm in pairs(bucket) do
        if nameRealm ~= hostNameRealm and ns.FindBNetFriendByNameRealm(nameRealm) then own[nameRealm] = true end
    end
    hostFindResults[queueKey] = hostFindResults[queueKey] or {}
    hostFindResults[queueKey][hostNameRealm] = { friends = own }
end

local function ElectHost(queueKey)
    CleanStaleRoster()
    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket then return end

    local count, hostName, minTime = 0, nil, math.huge
    for nameRealm, data in pairs(bucket) do
        count = count + 1
        if CanBeHost(nameRealm, data) then
            if data.time < minTime or (data.time == minTime and (not hostName or nameRealm < hostName)) then
                minTime, hostName = data.time, nameRealm
            end
        end
    end

    local constraints = ns.GetQueueConstraints(queueKey)
    if count >= constraints.totalPlayers and hostName then
        local myName = ns.FormatNameRealm(UnitName("player"))
        if hostName == myName then
            if not hostNotified[queueKey] then
                hostNotified[queueKey] = true
                print("|cff00ff00[PvP20R Queue]|r Вы выбраны Хостом группы! (" .. count .. " в очереди, нужно " .. constraints.totalPlayers .. ")")
                hostFindResults[queueKey] = {}
                CollectHostOwnFriends(queueKey, myName)
                SendHostList(queueKey, myName)
                C_Timer.After(8, function()
                    if hostNotified[queueKey] and ns.HostDistributeWargames then ns.HostDistributeWargames(queueKey) end
                end)
            elseif ns.HostDistributeWargames then
                ns.HostDistributeWargames(queueKey)
            end
        end
    else
        hostNotified[queueKey] = nil
    end
end

-- ============================================================================
-- MESSAGE HANDLERS
-- ============================================================================
local function OnQueueStatus(sender, rawMessage, _, isSelf)
    if isSelf then return end
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm then return end
    if not ns.IsInWhitelist(senderNameRealm) and not IsGuildMember(senderNameRealm) then return end

    local parts = {}
    for part in rawMessage:gmatch("([^,]+)") do parts[#parts + 1] = part end
    if #parts < 3 then return end

    local queueKey = parts[2]
    local qTime = tonumber(parts[3])
    if not qTime or not GetQueue(queueKey) then return end

    local roles, subscribed, appearOffline, echo, build, members
    for i = 4, #parts do
        local part = parts[i]
        local tag, val = part:match("^(%a):(.*)$")
        if tag == "R" then roles = val
        elseif tag == "S" then subscribed = (val == "1")
        elseif tag == "A" then appearOffline = (val == "1")
        elseif tag == "E" then echo = (val == "1")
        elseif tag == "V" then build = val
        elseif tag == "M" then
            members = {}
            for token in val:gmatch("[^~]+") do
                local member = ns.DecodeQueueMember(token)
                if member then members[#members + 1] = member end
            end
        end
    end

    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket then
        ns.GetQueueRoster()[queueKey] = {}
        bucket = ns.GetQueueRoster()[queueKey]
    end

    if members and #members > 0 then
        for name, data in pairs(bucket) do
            if data.premade == senderNameRealm then bucket[name] = nil end
        end
        for _, member in ipairs(members) do
            bucket[member.name] = {
                time = qTime, queue = queueKey, recvTime = GetTime(),
                roles = member.roles, subscribed = member.subscribed,
                appearOffline = member.appearOffline, premade = senderNameRealm,
            }
        end
    else
        bucket[senderNameRealm] = {
            time = qTime, queue = queueKey, recvTime = GetTime(),
            roles = roles, subscribed = subscribed,
            appearOffline = appearOffline, build = build,
        }
    end

    ElectHost(queueKey)
    ns.RefreshQueueFrames()

    local myName = ns.FormatNameRealm(UnitName("player"))
    local q = GetQueue(queueKey)
    if not echo and q and q.startTime and myName ~= senderNameRealm then
        local stampKey = queueKey .. ":" .. senderNameRealm
        local now = GetTime()
        if not lastRosterEcho[stampKey] or now - lastRosterEcho[stampKey] > 20 then
            lastRosterEcho[stampKey] = now
            ns.SendWhisper(ns.SerializeQueueInfo(ns.GetQueueMyInfo(queueKey), true), senderNameRealm, "ALERT")
        end
    end

    if myName ~= senderNameRealm and members then
        for _, member in ipairs(members) do
            if member.name == myName then
                ns.ActivateLocalQueue(queueKey, qTime, true)
                break
            end
        end
    end
end

local function OnQueueLeave(sender, rawMessage)
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm then return end

    local parts = {}
    for part in rawMessage:gmatch("([^,]+)") do parts[#parts + 1] = part end
    if #parts < 2 then return end

    local myName = ns.FormatNameRealm(UnitName("player"))
    for i = 2, #parts do
        local queueKey = parts[i]
        local bucket = ns.GetQueueRoster()[queueKey]
        local entry = bucket and bucket[senderNameRealm]
        if entry then
            if entry.premade and entry.premade == senderNameRealm then
                for name, data in pairs(bucket) do if data.premade == senderNameRealm then bucket[name] = nil end end
            else
                bucket[senderNameRealm] = nil
            end
            hostNotified[queueKey] = nil
            local q = GetQueue(queueKey)
            if q and q.grouped and senderNameRealm ~= myName and not UnitIsGroupLeader("player", 1) then
                -- DropLocalQueue — локальная функция State.lua, вызываем через LeaveQueueByKey
                ns.LeaveQueueByKey(queueKey)
            else
                ElectHost(queueKey)
            end
            ns.RefreshQueueFrames()
        end
    end
end

local function OnHostList(sender, rawMessage, _, isSelf)
    if isSelf then return end
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm then return end
    local queueKey, nameList = rawMessage:match("^HQ,([^,]+),(.+)$")
    if not queueKey then return end
    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket or not bucket[senderNameRealm] then return end

    local found = {}
    local myName = ns.FormatNameRealm(UnitName("player"))
    for nameRealm in nameList:gmatch("([^;]+)") do
        if nameRealm ~= "" and nameRealm ~= myName and ns.FindBNetFriendByNameRealm(nameRealm) then
            found[#found + 1] = nameRealm
        end
    end
    ns.SendWhisper(string.format("HR,%s,%s,%d,%s", queueKey, myName, #found, table.concat(found, ";")), senderNameRealm, "ALERT")
end

local function AnalyzeConnections(queueKey)
    for player, data in pairs(hostFindResults[queueKey] or {}) do
        local names = {}
        for name in pairs(data.friends) do names[#names + 1] = name end
        if #names > 0 then
            print(("|cff00ff00%s|r дружит с: %s"):format(player, table.concat(names, ", ")))
        else
            print(("|cffff0000%s|r не имеет BNet-друзей среди участников"):format(player))
        end
    end
end

local function OnFindOk(sender, rawMessage, _, isSelf)
    if isSelf then return end
    if not ns.FormatNameRealm(sender) then return end

    local parts = {}
    for part in rawMessage:gmatch("([^,]+)") do parts[#parts + 1] = part end
    if #parts < 4 then return end

    local queueKey, reporter = parts[2], parts[3]
    local bucket = ns.GetQueueRoster()[queueKey]
    if not bucket then return end

    local found = {}
    if parts[5] then for name in parts[5]:gmatch("([^;]+)") do found[name] = true end end

    hostFindResults[queueKey] = hostFindResults[queueKey] or {}
    hostFindResults[queueKey][reporter] = { friends = found, totalFound = tonumber(parts[4]) or 0 }

    local expected, received = 0, 0
    for nameRealm in pairs(bucket) do
        expected = expected + 1
        if hostFindResults[queueKey][nameRealm] then received = received + 1 end
    end

    if received >= expected and expected > 0 then
        local myName = ns.FormatNameRealm(UnitName("player"))
        local hostName, minTime = nil, math.huge
        for nameRealm, data in pairs(bucket) do
            if CanBeHost(nameRealm, data) and (data.time < minTime or (data.time == minTime and (not hostName or nameRealm < hostName))) then
                minTime, hostName = data.time, nameRealm
            end
        end
        if hostName == myName then
            AnalyzeConnections(queueKey)
            if ns.HostDistributeWargames then ns.HostDistributeWargames(queueKey) end
        end
    end
end

local function OnGroupNotice(sender, rawMessage)
    if not ns.FormatNameRealm(sender) then return end
    local kind, queueKey = rawMessage:match("^GN,([^,]+),([^,]+)$")
    if kind ~= "LEAVE" or queueKey ~= "ARENA_5V5" then return end

    PlaySound(SOUNDKIT.LFG_DENIED)
    DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(ERR_LFG_LEFT_QUEUE))
    UIErrorsFrame:AddMessage(ERR_LFG_LEFT_QUEUE, YELLOW_FONT_COLOR:GetRGB())

    if not ns.IsAnyQueueActive() and QueueStatusButton and QueueStatusButton.Eye then
        QueueStatusButton.Eye:SetStaticMode(true)
        QueueStatusButton.Eye:StopAnimating()
        if QueueStatusButton.Eye.SetSearchingAnimation then QueueStatusButton.Eye:SetSearchingAnimation(false) end
    end
    ns.RefreshQueueFrames()
end

local function OnGroupAnnounce(sender, rawMessage)
    if not ns.FormatNameRealm(sender) then return end
    local sub = rawMessage:match("^GA,([^,]+)")
    if sub == "RC" then
        local qKey = rawMessage:match("^GA,RC,([^,]+)")
        local q = GetQueue(qKey)
        if q and ns.HandleQueueRoleCheckInit then ns.HandleQueueRoleCheckInit(sender, q.title) end
    elseif sub == "RC_RESP" then
        if ns.HandleQueueRoleResponse then ns.HandleQueueRoleResponse(sender, rawMessage) end
    elseif sub == "NOTE" then
        print("|cff00ff00[PvP20R Queue]|r " .. rawMessage:sub(9))
    end
end

-- ============================================================================
-- REGISTRATION
-- ============================================================================
ns.RegisterMessageHandler("QS", OnQueueStatus)
ns.RegisterMessageHandler("QL", OnQueueLeave)
ns.RegisterMessageHandler("HQ", OnHostList)
ns.RegisterMessageHandler("HR", OnFindOk)
ns.RegisterMessageHandler("GN", OnGroupNotice)
ns.RegisterMessageHandler("GA", OnGroupAnnounce)