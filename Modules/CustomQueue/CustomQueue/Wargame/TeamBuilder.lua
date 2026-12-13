local addonName, ns = ...

local ROLE_CODE = { HEALER = "H", DAMAGER = "D", TANK = "T" }
local ROLE_BY_CODE = { H = "HEALER", D = "DAMAGER", T = "TANK" }

local function GetQueueBucket(queueKey)
    local bucket = queueKey and ns.GetQueueRoster()[queueKey]
    return type(bucket) == "table" and bucket or {}
end

local function CheckTeam(team, constraints, queueKey)
    return ns.AssignTeamRoles and ns.AssignTeamRoles(queueKey, team, constraints)
end

local function PreferredRoles(team, queueKey)
    local bucket, roles = GetQueueBucket(queueKey), {}
    for _, name in ipairs(team) do
        local r = bucket[name] and bucket[name].roles or ""
        roles[name] = r:find("D") and "DAMAGER" or r:find("H") and "HEALER" or r:find("T") and "TANK" or "DAMAGER"
    end
    return roles
end

local function GenerateCombinations(n, k)
    local result, combo = {}, {}
    local function rec(start, depth)
        if depth == k then
            local copy = {}
            for i = 1, k do copy[i] = combo[i] end
            result[#result + 1] = copy
            return
        end
        for i = start, n - (k - depth) + 1 do
            combo[depth + 1] = i
            rec(i + 1, depth + 1)
        end
    end
    rec(1, 0)
    return result
end

local function PickLeader(team, queueKey)
    local best, bestTime = nil, math.huge
    local roster = GetQueueBucket(queueKey)
    for _, name in ipairs(team) do
        local data = roster[name]
        if data and data.subscribed and not data.appearOffline then
            local t = data.time or math.huge
            if t < bestTime or (t == bestTime and (not best or name < best)) then
                bestTime, best = t, name
            end
        end
    end
    return best
end

local function PickFriendLeaders(queueKey, teamA, teamB)
    local bucket = GetQueueBucket(queueKey)
    local function canLead(name) return bucket[name] and bucket[name].subscribed end
    local bestSender, bestReceiver, bestTime
    local function consider(sender, receiver)
        if not canLead(sender) or not canLead(receiver) then return end
        local recv = bucket[receiver]
        if not recv or recv.appearOffline then return end
        local who = ns.QueueFriendSender and ns.QueueFriendSender(queueKey, sender, receiver)
        if who ~= sender then return end
        local t = bucket[sender].time or math.huge
        if not bestSender or t < bestTime or (t == bestTime and sender < bestSender) then
            bestSender, bestReceiver, bestTime = sender, receiver, t
        end
    end
    for _, a in ipairs(teamA) do
        for _, b in ipairs(teamB) do consider(a, b); consider(b, a) end
    end
    return bestSender, bestReceiver
end

local function AssignLeaders(queueKey, teamA, teamB)
    local sender, receiver = PickFriendLeaders(queueKey, teamA, teamB)
    if sender and receiver then return sender, receiver, true end
    sender = PickLeader(teamA, queueKey) or teamA[1]
    receiver = PickLeader(teamB, queueKey) or teamB[1]
    if not sender or not receiver or sender == receiver then return nil end
    return sender, receiver, false
end

local function FindSetup(players, constraints, queueKey)
    local n = #players
    if n ~= constraints.totalPlayers then return nil end
    local fallback
    for _, c in ipairs(GenerateCombinations(n, constraints.teamSize)) do
        local inA, teamA, teamB = {}, {}, {}
        for _, idx in ipairs(c) do inA[idx] = true; teamA[#teamA + 1] = players[idx] end
        for i = 1, n do if not inA[i] then teamB[#teamB + 1] = players[i] end end
        
        local rolesA = CheckTeam(teamA, constraints, queueKey)
        local rolesB = rolesA and CheckTeam(teamB, constraints, queueKey)
        if rolesA and rolesB then
            local sender, receiver, friends = AssignLeaders(queueKey, teamA, teamB)
            if sender and receiver then
                for name, role in pairs(rolesB) do rolesA[name] = role end
                local setup = { teamA, teamB, sender = sender, receiver = receiver, friends = friends, roles = rolesA }
                if friends then return setup end
                fallback = fallback or setup
            end
        end
    end
    if fallback then return fallback end
    
    local teamA, teamB = {}, {}
    for i, name in ipairs(players) do
        if i <= constraints.teamSize then teamA[#teamA + 1] = name else teamB[#teamB + 1] = name end
    end
    local sender, receiver, friends = AssignLeaders(queueKey, teamA, teamB)
    if not sender then sender, receiver = teamA[1], teamB[1] end
    local roles = PreferredRoles(teamA, queueKey)
    for name, role in pairs(PreferredRoles(teamB, queueKey)) do roles[name] = role end
    return { teamA, teamB, sender = sender, receiver = receiver, friends = friends, relaxed = true, roles = roles }
end

local function PlaceLeaderFirst(team, leader)
    for i, name in ipairs(team) do
        if name == leader then team[1], team[i] = team[i], team[1]; return end
    end
end

function ns.HostDistributeWargames(queueKey)
    if ns.GetWargameSentTime(queueKey) and GetTime() - ns.GetWargameSentTime(queueKey) < 60 then return end
    
    local bucket = GetQueueBucket(queueKey)
    local myName = ns.FormatNameRealm(UnitName("player"))
    local hostName, minTime = nil, math.huge
    
    for nameRealm, data in pairs(bucket) do
        local queuedAt = type(data) == "table" and data.time or nil
        if type(queuedAt) == "number" and (queuedAt < minTime or (queuedAt == minTime and (not hostName or nameRealm < hostName))) then
            minTime, hostName = queuedAt, nameRealm
        end
    end
    if hostName ~= myName then return end
    
    local constraints = ns.GetQueueConstraints(queueKey)
    if not constraints then return end
    
    local players = {}
    for name in pairs(bucket) do players[#players + 1] = name end
    if #players < constraints.totalPlayers then return end
    
    if #players > 12 then
        table.sort(players, function(a, b)
            local ta = bucket[a] and bucket[a].time or math.huge
            local tb = bucket[b] and bucket[b].time or math.huge
            if ta == tb then return a < b end
            return ta < tb
        end)
        local trimmed = {}
        for i = 1, 12 do trimmed[i] = players[i] end
        players = trimmed
    end
    
    local setup
    if #players == constraints.totalPlayers then
        setup = FindSetup(players, constraints, queueKey)
    else
        local noticeKey = queueKey .. ":size"
        local now = GetTime()
        if not ns.GetWargameNoticeTime(noticeKey) or now - ns.GetWargameNoticeTime(noticeKey) > 30 then
            ns.SetWargameNoticeTime(noticeKey, now)
            print("|cff00ff00[PvP20R Queue]|r В очереди " .. #players .. ", для матча нужно " .. constraints.totalPlayers .. ". Собираю группу из них.")
        end
        for _, combo in ipairs(GenerateCombinations(#players, constraints.totalPlayers)) do
            local subset = {}
            for _, idx in ipairs(combo) do subset[#subset + 1] = players[idx] end
            setup = FindSetup(subset, constraints, queueKey)
            if setup then break end
        end
    end
    
    if not setup or not setup.sender or not setup.receiver then
        print("|cff00ff00[PvP20R Queue]|r Матч не собрался: некого поставить лидерами. В очереди " .. #players .. ".")
        return
    end
    
    if setup.relaxed then
        print("|cff00ff00[PvP20R Queue]|r Хилов не хватило на две ровные команды. Матч всё равно собирается из " .. constraints.totalPlayers .. " человек.")
    elseif not setup.friends then
        print("|cff00ff00[PvP20R Queue]|r Лидеры не друзья в Battle.net (" .. setup.sender .. " и " .. setup.receiver .. "). Матч собирается, вызов может не уйти.")
    end
    
    local teamA, teamB = setup[1], setup[2]
    local sender, receiver = setup.sender, setup.receiver
    PlaceLeaderFirst(teamA, sender)
    PlaceLeaderFirst(teamB, receiver)
    if teamA[1] ~= sender then
        PlaceLeaderFirst(teamA, receiver)
        PlaceLeaderFirst(teamB, sender)
    end
    
    local roster = { teamA = teamA, teamB = teamB, set = {}, queueKey = queueKey, sender = sender, receiver = receiver, roles = setup.roles or {} }
    for _, name in ipairs(teamA) do roster.set[name] = true end
    for _, name in ipairs(teamB) do roster.set[name] = true end
    
    ns.SetWargameSentTime(queueKey, GetTime())
    ns.SetWargameRoster(roster)
    ns.SetWargameAssignedRole(roster.roles[myName])
    print("|cff00ff00[PvP20R Queue]|r Лидеры: " .. sender .. " вызывает " .. receiver)
    
    local roles = setup.roles or {}
    local function marked(team)
        local out = {}
        for i, name in ipairs(team) do
            local code = ROLE_CODE[roles[name]]
            out[i] = name .. (code and ("=" .. code) or "") .. (name == sender and "*" or name == receiver and "+" or "")
        end
        return table.concat(out, ";")
    end
    
    ns.SendQueueMessage("WS," .. queueKey .. "," .. marked(teamA) .. "," .. marked(teamB))
    
    if ns.ShowWargameSetupPopup then ns.ShowWargameSetupPopup(queueKey) end
end