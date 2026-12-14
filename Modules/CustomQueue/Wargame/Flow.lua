local addonName, ns = ...

-- ============================================================================
-- COMMUNICATION HELPERS
-- ============================================================================
local function WhisperRoster(payload, roster)
    roster = roster or ns.GetWargameRoster()
    if not roster or not roster.set then return end
    local myName = ns.FormatNameRealm(UnitName("player"))
    for name in pairs(roster.set) do
        if name ~= myName then ns.SendWhisper(payload, name, "ALERT") end
    end
end

function ns.SendWargameReady() WhisperRoster("WA,1") end
function ns.SendWargameReadyFail() WhisperRoster("WA,0") end

-- ============================================================================
-- READY CHECK LOGIC
-- ============================================================================
function ns.GetWargameReadyCount()
    local n = 0
    for _ in pairs(ns.GetWargameAccepted()) do n = n + 1 end
    return n
end

function ns.BuildWargameReadyInfo()
    local roster = ns.GetWargameRoster()
    local queueKey = roster and roster.queueKey
    local constraints = ns.GetQueueConstraints(queueKey)
    local roleCounts, roleAccepted, roleDeclined = { HEALER = 0, TANK = 0, DAMAGER = 0 }, { HEALER = 0, TANK = 0, DAMAGER = 0 }, { HEALER = 0, TANK = 0, DAMAGER = 0 }
    local qRoster = ns.GetQueueRoster()[queueKey] or {}
    
    if roster and roster.set then
        for nameRealm in pairs(roster.set) do
            local role = roster.roles and roster.roles[nameRealm]
            local data = qRoster[nameRealm]
            if not role then
                role = "DAMAGER"
                if data and data.roles then
                    if data.roles:find("H") then role = "HEALER"
                    elseif data.roles:find("T") then role = "TANK" end
                end
            end
            roleCounts[role] = roleCounts[role] + 1
            if ns.GetWargameAccepted()[nameRealm] then roleAccepted[role] = roleAccepted[role] + 1 end
            if ns.GetWargameDeclined()[nameRealm] then roleDeclined[role] = roleDeclined[role] + 1 end
        end
    end
    
    local rolesList = {}
    for _, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
        if roleCounts[r] > 0 then
            rolesList[#rolesList + 1] = { role = r, totalRole = roleCounts[r], totalAccepted = roleAccepted[r], totalDeclined = roleDeclined[r] }
        end
    end
    
    local declinedCount = 0
    for nameRealm in pairs(ns.GetWargameDeclined()) do
        if not roster or not roster.set or roster.set[nameRealm] then declinedCount = declinedCount + 1 end
    end
    
    return { roles = rolesList, totalNumPlayers = constraints.totalPlayers, numPlayersAccepted = ns.GetWargameReadyCount(), numPlayersDeclined = declinedCount }
end

function ns.OnWargameAllReady()
    local timer = ns.GetWargameTimers()
    if timer then timer:Cancel() end
    if PVPReadyDialog and PVPReadyDialog:IsShown() then
        if StaticPopupSpecial_Hide then StaticPopupSpecial_Hide(PVPReadyDialog) else PVPReadyDialog:Hide() end
    end
    ns.RestoreEnterButton()

    local myName = ns.FormatNameRealm(UnitName("player"))
    local roster = ns.GetWargameRoster()
    local isLeader = false
    local myTeam = nil
    if roster then
        for _, team in ipairs({ roster.teamA, roster.teamB }) do
            if team[1] == myName then isLeader = true; myTeam = team; break end
        end
    end

    if PVPReadyPopup then
        PVPReadyPopup.startHide = true
        PVPReadyPopup:Setup(ns.BuildWargameReadyInfo())
    end

    if IsInGroup() then
        if C_PartyInfo and C_PartyInfo.LeaveParty then C_PartyInfo.LeaveParty() elseif LeaveParty then LeaveParty() end
    end

    ns.LeaveQueuesForWargame()
    ns.LeaveQueueByKey(nil)

    if myTeam and myTeam[1] and myTeam[1] ~= myName then
        ns.SetWargameInviteData(myTeam[1], GetTime() + 30)
    else
        ns.SetWargameInviteData(nil, 0)
    end

    if isLeader and myTeam and roster then 
        ns.BeginTeamForm(myTeam, myName, roster)
    end

    ns.SetWargamePaused(false)
    ns.ClearWargameAccepted()
    ns.ClearWargameDeclined()
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
end

local function OnWargameReady(sender)
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm then return end
    if not ns.IsWargamePaused() then 
        local early = ns.GetWargameEarlyReady()
        early[senderNameRealm] = GetTime()
        return 
    end
    if not ns.IsInRoster(senderNameRealm) then return end
    
    local acc = ns.GetWargameAccepted()
    acc[senderNameRealm] = true
    if PVPReadyPopup and PVPReadyPopup:IsShown() then PVPReadyPopup:Setup(ns.BuildWargameReadyInfo()) end
    
    local roster = ns.GetWargameRoster()
    if roster and ns.GetWargameReadyCount() >= ns.GetQueueConstraints(roster.queueKey).totalPlayers then 
        ns.OnWargameAllReady() 
    end
end

local function OnWargameReadyFail(sender)
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm or not ns.IsWargamePaused() then return end
    if not ns.IsInRoster(senderNameRealm) then return end
    
    local dec = ns.GetWargameDeclined()
    dec[senderNameRealm] = true
    local timer = ns.GetWargameTimers()
    if timer then timer:Cancel() end
    ns.SetWargamePaused(false)
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
    PlaySound(SOUNDKIT.LFG_DENIED)
    if PVPReadyPopup then
        PVPReadyPopup.startHide = true
        PVPReadyPopup:Setup(ns.BuildWargameReadyInfo())
    end
    C_Timer.After(5.2, function() 
        ns.SetWargameRoster(nil)
        ns.ClearWargameAccepted()
        ns.ClearWargameDeclined()
    end)
end

-- ============================================================================
-- TEAM FORMATION & LEAVE
-- ============================================================================
function ns.LeaveQueuesForWargame()
    for i = 1, NUM_LE_LFG_CATEGORYS do if GetLFGMode(i) then LeaveLFG(i) end end
    if C_LFGList then
        if C_LFGList.HasActiveEntryInfo and C_LFGList.HasActiveEntryInfo() then C_LFGList.RemoveListing() end
        if C_LFGList.GetApplications and C_LFGList.GetApplicationInfo and C_LFGList.CancelApplication then
            for _, appID in ipairs(C_LFGList.GetApplications() or {}) do
                local _, status = C_LFGList.GetApplicationInfo(appID)
                if status == "applied" or status == "invited" then C_LFGList.CancelApplication(appID) end
            end
        end
    end
    for i = 1, GetMaxBattlefieldID() do if GetBattlefieldStatus(i) ~= "none" then BattlefieldMgrExitRequest(i) end end
    for i = 1, MAX_WORLD_PVP_QUEUES do
        local status, _, queueID = GetWorldPVPQueueStatus(i)
        if status and status ~= "none" and queueID then BattlefieldMgrExitRequest(queueID) end
    end
    if C_PetBattles and C_PetBattles.GetPVPMatchmakingInfo and C_PetBattles.StopPVPMatchmaking then
        local status = C_PetBattles.GetPVPMatchmakingInfo()
        if status and status ~= "" then C_PetBattles.StopPVPMatchmaking() end
    end
end

local function NameInMyGroup(nameRealm)
    if not nameRealm then return false end
    if ns.FormatNameRealm(UnitName("player")) == nameRealm then return true end
    if not IsInGroup() then return false end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) and ns.FormatNameRealm(UnitName(unit)) == nameRealm then return true end
    end
    return false
end

local function InviteMissing(team, myName)
    if not team or not C_PartyInfo or not C_PartyInfo.InviteUnit then return end
    for _, name in ipairs(team) do
        if name ~= myName and not NameInMyGroup(name) then C_PartyInfo.InviteUnit(name) end
    end
end

function ns.BeginTeamForm(team, myName, savedRoster)
    local constraints = ns.GetQueueConstraints(savedRoster.queueKey)
    local teamSize = (constraints and constraints.teamSize) or #team
    ns.SetWargamePendingRequest({ roster = savedRoster, teamSize = teamSize, deadline = GetTime() + 45 })
    
    local tries = 0
    local function tick()
        local req = ns.GetWargamePendingRequest()
        if not req or req.roster ~= savedRoster then return end
        if GetTime() > req.deadline then return end
        tries = tries + 1
        if IsInGroup() and tries <= 8 then C_Timer.After(0.5, tick); return end
        InviteMissing(team, myName)
        local n = GetNumGroupMembers(1) or 0
        if n < teamSize and tries < 16 then C_Timer.After(1.5, tick) end
    end
    C_Timer.After(0.5, tick)
    C_Timer.After(45, function()
        local req = ns.GetWargamePendingRequest()
        if not req or req.roster ~= savedRoster then return end
        local n = GetNumGroupMembers(1) or 0
        if n < req.teamSize then
            print("|cffff0000[PvP20R Queue]|r Варгейм не отправлен: наша группа не собралась (" .. n .. "/" .. req.teamSize .. ")")
        elseif savedRoster.sender == myName and not ns.IsWargameOpponentReady() then
            print("|cffff0000[PvP20R Queue]|r Варгейм не отправлен: вторая команда не сообщила, что собралась")
        end
        ns.TrySendWargame()
    end)
end

function ns.TrySendWargame()
    local request = ns.GetWargamePendingRequest()
    if not request then return end
    if GetTime() > request.deadline then return end
    if (GetNumGroupMembers(1) or 0) < request.teamSize then return end
    
    local roster = request.roster
    local myName = ns.FormatNameRealm(UnitName("player"))
    ns.SetWargameRoster(roster)
    
    if PVPReadyPopup and PVPReadyPopup:IsShown() and StaticPopupSpecial_Hide then
        StaticPopupSpecial_Hide(PVPReadyPopup)
    end
    
    if roster.receiver == myName then
        if not request.announced then
            request.announced = true
            if roster.sender then ns.SendWhisper("WG", roster.sender, "ALERT") end
            ns.SetWargameAutoAcceptData(roster.sender, GetTime() + 45)
            print("|cff00ff00[PvP20R Queue]|r Наша команда собрана. Ждём вызов от " .. tostring(roster.sender))
        end
        return
    end
    
    if roster.sender ~= myName then return end
    
    if not ns.IsWargameOpponentReady() then
        if not request.waitingPrinted then
            request.waitingPrinted = true
            print("|cff00ff00[PvP20R Queue]|r Наша команда собрана. Ждём, пока соберётся вторая.")
        end
        return
    end
    
    ns.SetWargamePendingRequest(nil)
    
    local friend = ns.FindBNetFriendByNameRealm(roster.receiver)
    if friend and (friend.accountName or friend.battleTag) then
        local isShuffle = roster.queueKey == "SOLO_SHUFFLE"
        local startFn = isShuffle and StartSoloShuffleWarGameByName or StartWarGameByName
        if startFn then
            pcall(startFn, (friend.accountName or friend.battleTag) .. " Arena")
        end
    end
end

function ns.HandleWargameReload()
    if not (ns.IsWargamePaused() or ns.GetWargamePendingRequest()) then return end
    local roster = ns.GetWargameRoster() or (ns.GetWargamePendingRequest() and ns.GetWargamePendingRequest().roster)
    if roster and roster.set then WhisperRoster("WA,0", roster) end
    
    ns.SetWargamePaused(false)
    ns.SetWargameRoster(nil)
    ns.ClearWargameAccepted()
    ns.ClearWargameDeclined()
    ns.SetWargamePendingRequest(nil)
    ns.SetWargameAutoAcceptData(nil, 0)
    local timer = ns.GetWargameTimers()
    if timer then timer:Cancel() end
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
end

function ns.HandleWargameGroupRosterUpdate()
    ns.TrySendWargame()
end

-- ============================================================================
-- MESSAGE HANDLERS & REGISTRATION
-- ============================================================================
local function OnWargameSetupMsg(sender, message, _, isSelf)
    if isSelf then return end
    local lastMsg, lastAt = ns.GetWargameSetupMeta()
    if message == lastMsg and GetTime() - lastAt < 30 then return end
    ns.SetWargameSetupMeta(message, GetTime())
    
    local parts = {}
    for part in message:gmatch("([^,]+)") do parts[#parts + 1] = part end
    
    if #parts >= 4 then
        local queueKey = parts[2]
        local teamA, teamB = {}, {}
        local senderName, receiverName = parts[5], parts[6]
        local roles = {}
        
        local function add(team, token)
            local name, mark = token:match("^(.-)([%*%+]?)$")
            local base, code = name:match("^(.-)=([THD])$")
            if base then name = base; roles[name] = ns.ROLE_BY_CODE[code] end
            team[#team + 1] = name
            if mark == "*" then senderName = name elseif mark == "+" then receiverName = name end
        end
        for token in parts[3]:gmatch("([^;]+)") do add(teamA, token) end
        for token in parts[4]:gmatch("([^;]+)") do add(teamB, token) end
        
        if #teamA > 0 and #teamB > 0 and (queueKey == "SOLO_SHUFFLE" or queueKey == "ARENA_5V5") then
            local set = {}
            for _, name in ipairs(teamA) do set[name] = true end
            for _, name in ipairs(teamB) do set[name] = true end
            
            if not set[ns.FormatNameRealm(UnitName("player"))] then return end
            
            ns.SetWargameRoster({ teamA = teamA, teamB = teamB, set = set, queueKey = queueKey, sender = senderName, receiver = receiverName, roles = roles })
            ns.SetWargameAssignedRole(roles[ns.FormatNameRealm(UnitName("player"))])
            if ns.ShowWargameSetupPopup then ns.ShowWargameSetupPopup(queueKey) end
        end
    end
end

local function OnGroupReadyMsg(sender, message, _, isSelf)
    if isSelf then return end
    ns.SetWargameOpponentReady(true)
    print("|cff00ff00[PvP20R Queue]|r Вторая команда собрана.")
    ns.TrySendWargame()
end

local function OnConsentMsg(sender, message, _, isSelf)
    if isSelf then return end
    if message:sub(1, 4) == "WA,0" then OnWargameReadyFail(sender)
    elseif message:sub(1, 4) == "WA,1" then OnWargameReady(sender) end
end

ns.RegisterMessageHandler("WS", OnWargameSetupMsg)
ns.RegisterMessageHandler("WG", OnGroupReadyMsg)
ns.RegisterMessageHandler("WA", OnConsentMsg)

-- ============================================================================
-- EVENT FRAME
-- ============================================================================
local f = CreateFrame("Frame")
f:RegisterEvent("PARTY_INVITE_REQUEST")
f:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
f:RegisterEvent("WARGAME_REQUESTED")
f:RegisterEvent("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
f:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
f:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_REGEN_DISABLED")

f:SetScript("OnEvent", function(self, event, ...)
    if event == "PARTY_INVITE_REQUEST" then
        local inviterName, _, _, _, _, inviterRealm = ...
        ns.HandleWargamePartyInvite(inviterName, inviterRealm)
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        ns.HandleWargameAutoAccept()
    elseif event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" then
        local swap = ns.GetWargameSpecSwap()
        if swap and not swap.waitCombat then 
            if ns.CanSwapWargameSpec() then 
                ns.FinishWargameSpecSwap(true)
            end
        end
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
        local swap = ns.GetWargameSpecSwap()
        if swap and not swap.waitCombat then 
            ns.FinishWargameSpecSwap(false)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        local swap = ns.GetWargameSpecSwap()
        if swap and swap.waitCombat then 
            ns.FinishWargameSpecSwap(false)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        C_Timer.After(0, function()
            ns.ApplyWargameCombatLock(ns.GetWargameCustomButton())
            ns.ApplyWargameCombatLock(ns.GetWargamePortButton())
        end)
    elseif event == "WARGAME_REQUESTED" then
        local expectedFrom, autoAcceptUntil = ns.GetWargameAutoAcceptData()
        if not (expectedFrom and GetTime() <= autoAcceptUntil and WarGameRespond) then return end
        local ok, err = pcall(WarGameRespond, true)
        if ok then
            print("|cff00ff00[PvP20R Queue]|r Вызов на варгейм принят.")
            if PVPFramePopup and StaticPopupSpecial_Hide then StaticPopupSpecial_Hide(PVPFramePopup) end
        else
            print("|cffff0000[PvP20R Queue]|r Игра не дала принять варгейм автоматически (" .. tostring(err) .. "). Нажмите Принять в окне вызова.")
        end
    end
end)
