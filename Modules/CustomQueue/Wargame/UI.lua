local addonName, ns = ...

local SPEC_FIRE, SPEC_MARKSMANSHIP, SPEC_BEAST_MASTERY = 63, 254, 253
local SPEC_BANNED = { [SPEC_FIRE] = true, [SPEC_MARKSMANSHIP] = true }
local SPEC_FORCED = { [SPEC_MARKSMANSHIP] = SPEC_BEAST_MASTERY }

local function SpecRoleOf(index)
    local id, _, _, _, role = C_SpecializationInfo.GetSpecializationInfo(index)
    return id, role
end

function ns.SpecPlan(role)
    local SI = C_SpecializationInfo
    if not role or not (SI and SI.GetSpecialization and SI.SetSpecialization and SI.GetNumSpecializationsForClassID) then return nil end
    local current = SI.GetSpecialization()
    if not current or current == 0 then return nil end
    local currentId, currentRole = SpecRoleOf(current)
    if currentRole == role and not SPEC_BANNED[currentId] then return nil end
    
    local forced = SPEC_FORCED[currentId]
    local options = {}
    for i = 1, SI.GetNumSpecializationsForClassID(select(3, UnitClass("player"))) or 0 do
        local id, specRole = SpecRoleOf(i)
        if i ~= current and specRole == role and not SPEC_BANNED[id] then
            if id == forced then return i end
            options[#options + 1] = i
        end
    end
    return options[1] and options[math.random(#options)] or nil
end

function ns.GetWargameSpecPlan(role) return ns.SpecPlan(role or ns.GetWargameAssignedRole()) end

function ns.CanSwapWargameSpec()
    local SI = C_SpecializationInfo
    local role = ns.GetWargameAssignedRole()
    if not role or not (SI and SI.GetSpecialization and SI.GetNumSpecializationsForClassID) then return false end
    local current = SI.GetSpecialization()
    if not current or current == 0 then return false end
    local _, currentRole = C_SpecializationInfo.GetSpecializationInfo(current)
    return currentRole ~= role
end

function ns.FinishWargameSpecSwap(success)
    local swap = ns.GetWargameSpecSwap()
    ns.SetWargameSpecSwap(nil)
    if not swap then return end
    swap.button:Enable()
    if success and swap.onDone then swap.onDone() end
end

function ns.ApplyWargameCombatLock(button)
    if not (button and button:IsShown()) or ns.GetWargameSpecSwap() or not InCombatLockdown() then return end
    if not ns.CanSwapWargameSpec() then return end
    button:Disable()
    ns.SetWargameSpecSwap({ button = button, onDone = function() end, waitCombat = true })
end

function ns.StartSpecSwap(button, onDone)
    if ns.GetWargameSpecSwap() then return end
    local plan = ns.SpecPlan(ns.GetWargameAssignedRole())
    if not plan then if onDone then onDone() end; return end
    button:Disable()
    if InCombatLockdown() then
        ns.SetWargameSpecSwap({ button = button, onDone = onDone, waitCombat = true })
        print("|cffff8000[PvP20R Queue]|r Специализация не подходит под роль, а в бою её не сменить. Кнопка включится после боя.")
        return
    end
    if not C_SpecializationInfo.SetSpecialization(plan) then
        button:Enable()
        print("|cffff0000[PvP20R Queue]|r Игра не дала сменить специализацию.")
        return
    end
    ns.SetWargameSpecSwap({ button = button, onDone = onDone })
    local _, name = C_SpecializationInfo.GetSpecializationInfo(plan)
    print("|cff00ff00[PvP20R Queue]|r Меняю специализацию на «" .. tostring(name) .. "» под вашу роль, после смены всё сработает само.")
end

function ns.RestoreEnterButton()
    local customBtn = ns.GetWargameCustomButton()
    if customBtn then customBtn:Hide() end
    local portBtn = ns.GetWargamePortButton()
    if portBtn then portBtn:Hide() end
    if PVPReadyDialog then
        if PVPReadyDialog.enterButton then PVPReadyDialog.enterButton:Show() end
        if PVPReadyDialog.EnterBattleButton then PVPReadyDialog.EnterBattleButton:Show() end
    end
end

function ns.ShowSpecPortButton()
    local real = PVPReadyDialog and (PVPReadyDialog.enterButton or PVPReadyDialog.EnterBattleButton)
    if not real then return end
    local portBtn = ns.GetWargamePortButton()
    if not portBtn then
        portBtn = CreateFrame("Button", nil, PVPReadyDialog, "UIPanelButtonTemplate")
        portBtn:SetAllPoints(real)
        portBtn:SetScript("OnClick", function(self) ns.StartSpecSwap(self, ns.RestoreEnterButton) end)
        ns.SetWargamePortButton(portBtn)
    end
    portBtn:SetText(real:GetText())
    local customBtn = ns.GetWargameCustomButton()
    if customBtn then customBtn:Hide() end
    if PVPReadyDialog.enterButton then PVPReadyDialog.enterButton:Hide() end
    if PVPReadyDialog.EnterBattleButton then PVPReadyDialog.EnterBattleButton:Hide() end
    portBtn:Show()
    ns.ApplyWargameCombatLock(portBtn)
end

function ns.HandleWargameAutoAccept()
    for i = 1, GetMaxBattlefieldID() do
        if GetBattlefieldStatus(i) == "confirm" then
            local expectedFrom, autoAcceptUntil = ns.GetWargameAutoAcceptData()
            if GetTime() <= autoAcceptUntil then
                ns.SetWargameOurPort(i)
                ns.SetWargameAutoAcceptData(nil, 0)
                ns.SetWargamePendingRequest(nil)
                ns.SetWargameOpponentReady(false)
                PlaySound(SOUNDKIT.READY_CHECK)
                print("|cff00ff00[PvP20R Queue]|r Арена готова — нажмите «Войти».")
            end
            if ns.GetWargameOurPort() == i and ns.SpecPlan(ns.GetWargameAssignedRole()) then 
                ns.ShowSpecPortButton() 
            else 
                ns.RestoreEnterButton() 
            end
            return
        end
    end
    ns.SetWargameOurPort(nil)
end

function ns.HandleWargamePartyInvite(inviterName, inviterRealm)
    local teamLeader, autoInviteUntil = ns.GetWargameInviteData()
    if not teamLeader or GetTime() > autoInviteUntil then
        ns.SetWargameInviteData(nil, 0)
        return false
    end
    if not inviterName or inviterName == "" then return false end
    local inviterNameRealm = ns.FormatNameRealm(inviterName, inviterRealm)
    if not inviterNameRealm or inviterNameRealm ~= teamLeader then return false end
    
    AcceptGroup()
    local dialog = StaticPopup_FindVisible and StaticPopup_FindVisible("PARTY_INVITE")
    if dialog then dialog.inviteAccepted = 1 end
    if StaticPopup_Hide then StaticPopup_Hide("PARTY_INVITE") end
    ns.SetWargameInviteData(nil, 0)
    return true
end

function ns.ShowWargameSetupPopup(queueKey)
    local resultTimer = ns.GetWargameTimers()
    if resultTimer then resultTimer:Cancel() end
    
    local customBtn = ns.GetWargameCustomButton()
    if customBtn then customBtn:Hide() end
    if not PVPReadyDialog then return end
    
    ns.SetWargamePaused(true)
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
    
    local roster = ns.GetWargameRoster()
    if not roster then
        roster = { teamA = {}, teamB = {}, set = {}, queueKey = queueKey }
        ns.SetWargameRoster(roster)
    end
    
    local earlyReady = ns.GetWargameEarlyReady()
    for name, at in pairs(earlyReady) do
        if GetTime() - at < 15 and roster.set[name] then
            local acc = ns.GetWargameAccepted()
            acc[name] = true
        end
    end
    ns.ClearWargameEarlyReady()
    
    local index = 1
    for i = 1, GetMaxBattlefieldID() do
        if GetBattlefieldStatus(i) == "none" then index = i; break end
    end

    local displayName, isRated, queueType, gameType, role
    if queueKey == "ARENA_5V5" then
        displayName, isRated, queueType, gameType, role = ARENA_BATTLES_5V5, true, "ARENA", "5v5", "DAMAGER"
    else
        displayName, isRated, queueType, gameType, role = PVP_RATED_SOLO_SHUFFLE, true, "RATEDSHUFFLE", "3v3", "DAMAGER"
    end

    role = ns.GetWargameAssignedRole() or role
    PVPReadyDialog_Display(PVPReadyDialog, index, displayName, isRated, queueType, gameType, role)
    if not PVPReadyDialog or not PVPReadyDialog:IsShown() then return end
    
    if PVPReadyDialog.enterButton then PVPReadyDialog.enterButton:Hide() end
    if PVPReadyDialog.EnterBattleButton then PVPReadyDialog.EnterBattleButton:Hide() end
    
    if not customBtn then
        customBtn = CreateFrame("Button", nil, PVPReadyDialog, "UIPanelButtonTemplate")
        local real = PVPReadyDialog.enterButton or PVPReadyDialog.EnterBattleButton
        customBtn:SetAllPoints(real)
        customBtn:SetText(real:GetText())
        
        local function AcceptReady(self)
            if not ns.IsWargamePaused() then return end
            local timer = ns.GetWargameTimers()
            if timer then timer:Cancel() end
            
            local acc = ns.GetWargameAccepted()
            acc[ns.FormatNameRealm(UnitName("player"))] = true
            
            if ns.SendWargameReady then ns.SendWargameReady() end
            
            if StaticPopupSpecial_Hide then StaticPopupSpecial_Hide(PVPReadyDialog) else PVPReadyDialog:Hide() end
            self:Hide()
            if PVPReadyPopup then
                PVPReadyPopup.startHide = false
                if ns.BuildWargameReadyInfo then PVPReadyPopup:Setup(ns.BuildWargameReadyInfo()) end
            end
            local qk = ns.GetWargameRoster() and ns.GetWargameRoster().queueKey
            if ns.GetWargameReadyCount() >= ns.GetQueueConstraints(qk).totalPlayers then 
                if ns.OnWargameAllReady then ns.OnWargameAllReady() end 
            end
        end
        customBtn:SetScript("OnClick", function(self)
            if not ns.IsWargamePaused() then return end
            ns.StartSpecSwap(self, function() AcceptReady(self) end)
        end)
        ns.SetWargameCustomButton(customBtn)
    end
    customBtn:Enable()
    customBtn:Show()
    ns.ApplyWargameCombatLock(customBtn)
    
    local readyTimeoutFn = function()
        ns.SetWargameResultTimer(nil)
        if not ns.IsWargamePaused() then return end
        local myName = ns.FormatNameRealm(UnitName("player"))
        local accepted = ns.GetWargameAccepted()
        if myName and accepted[myName] then
            local currentRoster = ns.GetWargameRoster()
            C_Timer.After(10, function()
                if not ns.IsWargamePaused() or ns.GetWargameRoster() ~= currentRoster or not currentRoster or not currentRoster.set then return end
                local missing = {}
                for name in pairs(currentRoster.set) do if not accepted[name] then missing[#missing + 1] = name end end
                print("|cffff0000[PvP20R Queue]|r Готовность не собралась, нет «Войти» от: " .. table.concat(missing, ", ") .. ". Хост пересоберёт матч через минуту.")
                ns.SetWargamePaused(false)
                if PVPReadyPopup and PVPReadyPopup:IsShown() then PVPReadyPopup:Hide() end
                ns.RestoreEnterButton()
                if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
            end)
            return
        end
        if ns.SendWargameReadyFail then ns.SendWargameReadyFail() end
        if PVPReadyDialog and PVPReadyDialog:IsShown() then
            if StaticPopupSpecial_Hide then StaticPopupSpecial_Hide(PVPReadyDialog) else PVPReadyDialog:Hide() end
        end
        if customBtn then customBtn:Hide() end
        PlaySound(SOUNDKIT.LFG_DENIED)
        ns.LeaveQueueByKey()
        ns.ResetWargameState()
    end
    
    ns.SetWargameResultTimer(C_Timer.NewTimer(10.0, readyTimeoutFn))
end