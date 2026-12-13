local addonName, ns = ...

-- ============================================================================
-- UI HOOKS STATE
-- ============================================================================
local queueUpdateHooked = false
local queueMenuHooked = false
local eyeFlickerFixed = false

local customQueues = {
    { key = "SOLO_SHUFFLE", title = PVP_RATED_SOLO_SHUFFLE, maxPlayers = 6,  orderIndex = 999  },
    { key = "ARENA_5V5",    title = ARENA_BATTLES_5V5,      maxPlayers = 10, orderIndex = 1000 },
}

-- ============================================================================
-- MENU HOOK
-- ============================================================================
local function SetupMenuHook()
    if not Menu or not Menu.ModifyMenu then return false end
    if queueMenuHooked then return true end
    queueMenuHooked = true

    Menu.ModifyMenu("MENU_QUEUE_STATUS_FRAME", function(owner, rootDescription)
        if owner ~= QueueStatusButton then return end
        if ns.GetQueueState() == 0 or not ns.IsAnyQueueActive() then return end

        for _, q in ipairs(customQueues) do
            if q.startTime then
                local name = q.title
                if ns.GetQueueState() == 2 then name = "|cff19ff19" .. name .. "|r" end
                rootDescription:CreateTitle(name)
                local btn = rootDescription:CreateButton(LEAVE_QUEUE, function()
                    ns.LeaveQueueByKey(q.key)
                    if ns.ResetWargameState then ns.ResetWargameState() end
                end)
                if ns.HasQueueGroup() and not UnitIsGroupLeader("player", 1) and q.key == "ARENA_5V5" then
                    btn:SetEnabled(false)
                end
            end
        end
    end)
    return true
end

-- ============================================================================
-- QUEUE STATUS FRAME HOOK
-- ============================================================================
local function QueueStatusHook()
    if QueueStatusFrame and QueueStatusFrame.Update and not queueUpdateHooked then
        queueUpdateHooked = true

        hooksecurefunc(QueueStatusFrame, "Update", function(self)
            if ns.GetQueueState() == 0 or not ns.IsAnyQueueActive() then return end
            if not QueueStatusButton:IsShown() then QueueStatusButton:Show() end

            for _, q in ipairs(customQueues) do
                if q.startTime then
                    local entry = self:GetEntry(q.orderIndex)

                    -- IsQueueSuspended — локальная функция Network.lua. Экспортируем через ns:
                    local suspended = ns.IsQueueSuspended and ns.IsQueueSuspended()

                    if suspended then
                        QueueStatusEntry_SetMinimalDisplay(entry, q.title, QUEUED_STATUS_SUSPENDED)
                    else
                        local realCount = 0
                        local bucket = ns.GetQueueRoster()[q.key]
                        if bucket then
                            for _ in pairs(bucket) do realCount = realCount + 1 end
                        end
                        if realCount == 0 then realCount = 1 end
                        if realCount > q.maxPlayers then realCount = q.maxPlayers - 1 end

                        local subTitle = ns.GetQueueState() == 1
                            and (BATTLEFIELD_QUEUE_STATUS .. ": %d/%d"):format(realCount, q.maxPlayers)

                        if QueueStatusEntry_SetFullDisplay then
                            QueueStatusEntry_SetFullDisplay(
                                entry, q.title, q.startTime,
                                nil, nil, nil, nil, nil, nil, nil, nil, nil, nil,
                                subTitle, nil, nil
                            )
                        else
                            if entry.Title then entry.Title:SetText(q.title) end
                            if entry.Status then entry.Status:Hide() end
                            if entry.SubTitle and subTitle then
                                entry.SubTitle:SetText(subTitle)
                                entry.SubTitle:Show()
                            end
                        end

                        local ti, sub, tq = entry.Title, entry.SubTitle, entry.TimeInQueue
                        local height = 14 + ((ti and ti:GetHeight()) or 0)
                        if sub and sub:IsShown() then
                            sub:ClearAllPoints()
                            sub:SetPoint("TOPLEFT", entry, "TOPLEFT", 10, -(height + 5))
                            height = height + (sub:GetHeight() or 0)
                        end
                        if tq and tq:IsShown() then
                            tq:ClearAllPoints()
                            tq:SetPoint("TOPLEFT", entry, "TOPLEFT", 10, -(height + 5))
                            height = height + (tq:GetHeight() or 0)
                        end
                        entry:SetHeight(height + 14)
                    end
                    entry:Show()
                end
            end

            if QueueStatusFrame_SortAndAnchorEntries then
                for entry in self.statusEntriesPool:EnumerateActive() do
                    if entry.EntrySeparator then entry.EntrySeparator:Show() end
                end
                QueueStatusFrame_SortAndAnchorEntries(self)
            end

            local totalHeight = 4
            for entry in self.statusEntriesPool:EnumerateActive() do
                totalHeight = totalHeight + entry:GetHeight()
            end
            self:SetHeight(totalHeight)

            local suspended = ns.IsQueueSuspended and ns.IsQueueSuspended()
            if not suspended and QueueStatusButton.Eye then QueueStatusButton.Eye:SetStaticMode(false) end
        end)
    end

    if not eyeFlickerFixed then
        eyeFlickerFixed = true
        local origStartInitial = QueueStatusButton.Eye.StartInitialAnimation
        QueueStatusButton.Eye.StartInitialAnimation = function(self)
            if ns.IsAnyQueueActive() then self:StartSearchingAnimation()
            else origStartInitial(self) end
        end
        QueueStatusButton:HookScript("OnHide", function(self)
            if ns.IsAnyQueueActive() then
                self:Show()
                self.Eye:SetStaticMode(false)
            end
        end)
    end

    SetupMenuHook()
end

-- ============================================================================
-- EVENT FRAME
-- ============================================================================
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("CLUB_ADDED")
f:RegisterEvent("CLUB_REMOVED")
f:RegisterEvent("CLUB_MEMBER_ADDED")
f:RegisterEvent("CLUB_MEMBER_REMOVED")
f:RegisterEvent("CLUB_MEMBER_UPDATED")
f:RegisterEvent("CLUB_MEMBER_PRESENCE_UPDATED")

f:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            QueueStatusHook()
            SetupMenuHook()
            ns.RestoreQueueState()
        end
    elseif event == "PLAYER_LOGIN" then
        ns.ScheduleCommunityScan()
    elseif event == "PLAYER_ENTERING_WORLD" then
        local init, reload = ...
        if init and not reload then
            ns.ClearQueueState()
        elseif reload then
            if ns.HandleWargameReload then ns.HandleWargameReload() end
        end
    elseif event == "PLAYER_LOGOUT" then
        ns.SaveQueueState()
        ns.StopQueueHeartbeat()
    elseif event == "GROUP_ROSTER_UPDATE" then
        ns.HandleQueueGroupRosterUpdate()
        if ns.HandleWargameGroupRosterUpdate then ns.HandleWargameGroupRosterUpdate() end
    elseif event == "CLUB_ADDED" or event == "CLUB_REMOVED"
        or event == "CLUB_MEMBER_ADDED" or event == "CLUB_MEMBER_REMOVED"
        or event == "CLUB_MEMBER_UPDATED" or event == "CLUB_MEMBER_PRESENCE_UPDATED" then
        ns.ScheduleCommunityScan()
    end
end)

-- ============================================================================
-- EXPORT IsQueueSuspended (используется UI хуком)
-- ============================================================================
-- Перенесено из Network.lua, т.к. UI.lua нуждается в нём.
-- В Network.lua эту функцию нужно удалить, чтобы не было дублирования.
function ns.IsQueueSuspended()
    local inQueue, paused = false, true
    for i = 1, NUM_LE_LFG_CATEGORYS do
        local mode, submode = GetLFGMode(i)
        if mode and submode ~= "noteleport" then
            inQueue = true
            if mode == "queued" or mode == "abandonedInDungeon" or mode == "rolecheck" or mode == "proposal" then paused = false end
        end
    end
    if C_LFGList and C_LFGList.HasActiveEntryInfo and C_LFGList.HasActiveEntryInfo() then inQueue, paused = true, false end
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
    return inQueue and paused
end