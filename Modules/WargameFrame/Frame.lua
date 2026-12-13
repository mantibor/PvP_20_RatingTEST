local addonName, ns = ...

local L = ns.L

-- ============================================================================
-- WARGAME FRAME MIXIN
-- ============================================================================
WargameFrameMixin = WargameFrameMixin or {}
function WargameFrameMixin:IsFriendSelectionLocked()
    return ns.IsWargameFrameWargameMode() and ns.IsWargameFrameUseTarget()
end

function WargameFrameMixin:UpdateTargetCheckButtonState()
    local locked = self:IsFriendSelectionLocked()
    local alpha = locked and 0.8 or 1
    for _, widget in ipairs({ self.ScrollBox, self.ScrollBar, self.SearchBox }) do
        widget:EnableMouse(not locked)
        if widget.EnableMouseWheel then widget:EnableMouseWheel(not locked) end
        widget:SetAlpha(alpha)
    end
    if self.ScrollBox.DesaturateHierarchy then pcall(self.ScrollBox.DesaturateHierarchy, self.ScrollBox, locked and 1 or 0) end
    if self.ScrollBar.DesaturateHierarchy then pcall(self.ScrollBar.DesaturateHierarchy, self.ScrollBar, locked and 1 or 0) end
    self.ScrollBlocker:SetShown(locked)
    if locked then self.SearchBox:ClearFocus() end
    self.TargetCheckButton:SetShown(ns.IsWargameFrameTargetAllowed())
    local targetText = TARGET
    if locked and UnitExists("target") and UnitIsPlayer("target") then
        local _, targetClass = UnitClass("target")
        targetText = TARGET .. ": " .. ns.GetClassColorText(targetClass, UnitName("target"))
    end
    self.TargetCheckButton.Text:SetText(targetText)
    ns.RefreshWargameFriendList()
end

function WargameFrameMixin:RefreshMapList()
    local pvpType = ns.IsWargameFrameBattleground() and 3 or 4
    if not ns.GetWargameFrameCurrentMapIndex() then ns.SetWargameFrameCurrentMapIndex(ns.FindWargameFrameDefaultMapIndex(pvpType)) end
    self.MapDropdown:SetupMenu(function(dropdown, rootDescription)
        for i, map in ipairs(ns.MAPS) do
            if map.pvpType == pvpType then
                rootDescription:CreateRadio(map.name, function() return ns.GetWargameFrameCurrentMapIndex() == i end, function() ns.SetWargameFrameCurrentMapIndex(i); self:UpdateStartButtonState() end, i)
            end
        end
    end)
    if not ns.MAPS[ns.GetWargameFrameCurrentMapIndex()] or ns.MAPS[ns.GetWargameFrameCurrentMapIndex()].pvpType ~= pvpType then ns.SetWargameFrameCurrentMapIndex(ns.FindWargameFrameDefaultMapIndex(pvpType)) end
    self:UpdateStartButtonState()
end

function WargameFrameMixin:UpdateStartButtonState() WargameFrame_UpdateStartButton() end
function WargameFrameMixin:RegisterEvents()
    for _, event in ipairs(ns.GetWargameFrameUIEvents()) do self:RegisterEvent(event) end
    for _, event in ipairs(ns.GetWargameFrameFriendEvents()) do self:RegisterEvent(event) end
end
function WargameFrameMixin:UnregisterEvents()
    for _, event in ipairs(ns.GetWargameFrameUIEvents()) do self:UnregisterEvent(event) end
    for _, event in ipairs(ns.GetWargameFrameFriendEvents()) do self:UnregisterEvent(event) end
end
function WargameFrameMixin:OnEvent(event)
    if event == "PLAYER_TARGET_CHANGED" then self:UpdateTargetCheckButtonState()
    elseif event == "BN_FRIEND_INFO_CHANGED" or event == "BN_FRIEND_ACCOUNT_ONLINE" or event == "BN_FRIEND_ACCOUNT_OFFLINE" or event == "BN_FRIEND_LIST_SIZE_CHANGED" or event == "FRIENDLIST_UPDATE" then ns.RefreshWargameFriendList() end
    self:UpdateStartButtonState()
end

function WargameFrameMixin:OnLoad()
    self:SetScript("OnDragStart", self.StartMoving)
    self:SetScript("OnDragStop", self.StopMovingOrSizing)
    local mode = ns.GetWargameFrameMode()
    self:SetPortraitToAsset(mode.icon)
    self.TargetCheckButton:SetChecked(ns.IsWargameFrameUseTarget())
    self.ScrollBlocker = CreateFrame("Frame", nil, self)
    self.ScrollBlocker:SetPoint("TOPLEFT", self.SearchBox, "TOPLEFT", -4, 2)
    self.ScrollBlocker:SetPoint("BOTTOMRIGHT", self.ScrollBar, "BOTTOMRIGHT", 2, -2)
    self.ScrollBlocker:EnableMouse(true)
    self.ScrollBlocker:Hide()
    self.BracketDropdown:SetupMenu(function(dropdown, rootDescription)
        for i, bracket in ipairs(ns.BRACKETS) do
            rootDescription:CreateRadio(bracket.name, function() return ns.GetWargameFrameBracket() == i end, function()
                ns.SetWargameFrameBracket(i)
                self.BracketDropdown:SetText(bracket.name)
                self:RefreshMapList()
                self:UpdateStartButtonState()
                self:UpdateTargetCheckButtonState()
            end, i)
        end
    end)
    C_AddOns.LoadAddOn("Blizzard_FriendsFrame")
    if not _G.playerRealmID then _G.playerRealmID = GetRealmID() end
    if not _G.playerRealmName then _G.playerRealmName = GetRealmName() end
    if not _G.playerFactionGroup then _G.playerFactionGroup = UnitFactionGroup("player") end
    self:InitFriendScrollBox()
    self:RefreshMapList()
end

function WargameFrameMixin:OnShow() self:RegisterEvents(); ns.RefreshWargameFriendList(); self:UpdateStartButtonState() end
function WargameFrameMixin:OnHide() self:UnregisterEvents(); PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end

function WargameFrameMixin:OpenFor(customButtonKey)
    local modeMap = { SpectatorButton = ns.GetWargameFrameModes().SPECTATOR, WargamesButton = ns.GetWargameFrameModes().WARGAMES }
    local newMode = modeMap[customButtonKey] or ns.GetWargameFrameModes().WARGAMES
    if PVEFrame and self:GetParent() ~= PVEFrame then self:SetParent(PVEFrame) end
    if (customButtonKey == "WargamesButton") and ns.MainUI and ns.MainUI.SelectCustomButton then ns.MainUI.SelectCustomButton(customButtonKey) end
    local modeChanged = ns.GetWargameFrameMode() ~= newMode
    if modeChanged then ns.SetWargameFrameMode(newMode) end
    if modeChanged or not self:IsShown() then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
    self:SetTitle(ns.GetWargameFrameMode().title)
    self:SetPortraitToAsset(ns.GetWargameFrameMode().icon)
    self.BracketDropdown:SetShown(ns.GetWargameFrameMode().showBracket)
    self.TargetCheckButton:SetShown(ns.IsWargameFrameTargetAllowed())
    if ns.BRACKETS[ns.GetWargameFrameBracket()] then self.BracketDropdown:SetText(ns.BRACKETS[ns.GetWargameFrameBracket()].name) end
    self:RefreshMapList()
    self:UpdateTargetCheckButtonState()
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", PVEFrame, "TOPRIGHT", 10, 0)
    self:Show()
    self:UpdateStartButtonState()
end

function WargameFrameMixin:InitFriendScrollBox() ns.InitWargameFriendScrollBox() end

-- ============================================================================
-- START BUTTON LOGIC
-- ============================================================================
function WargameFrame_UpdateStartButton()
    local button = WargameFrame.StartButton
    button.tooltip = nil
    local checks = {
        function()
            if IsInGroup(1) and not UnitIsGroupLeader("player", 1) then return WARGAME_REQ_LEADER end
            if ns.IsWargameFrameSpectatorMode() then
                local leaders = {}
                for _, info in pairs(ns.GetWargameFrameSpectatorLeaders()) do leaders[#leaders + 1] = info end
                if #leaders < 2 then return L["Select two Battle.net friends to start a War Game."] end
                for _, leaderInfo in ipairs(leaders) do
                    if not leaderInfo or not leaderInfo.gameAccountInfo then return ERR_TRAVEL_PASS_NOT_WOW end
                    local gameInfo = leaderInfo.gameAccountInfo
                    if not gameInfo.isOnline or gameInfo.clientProgram ~= BNET_CLIENT_WOW then return ERR_TRAVEL_PASS_NOT_WOW end
                    if not gameInfo.isInCurrentRegion then return L["This friend is playing World of Warcraft in a different region."] end
                    if gameInfo.wowProjectID ~= WOW_PROJECT_ID then return ERR_TRAVEL_PASS_WRONG_PROJECT end
                    if IsInGroup(1) and gameInfo.characterName ~= "" then
                        local friendName = ns.FormatNameRealm(gameInfo.characterName, gameInfo.realmName)
                        if friendName then
                            friendName = friendName:lower()
                            local token, max = ns.GetWargameFrameGroupUnitToken()
                            for i = 1, max do
                                if ns.FormatNameRealm(UnitName(token .. i)):lower() == friendName then return L["You cannot challenge a friend who is in your group."] end
                            end
                        end
                    end
                end
            elseif ns.GetWargameFrameBnetLeader() and not ns.IsWargameFrameUseTarget() then
                local info = ns.FindBNetFriendByBattleTag(ns.GetWargameFrameBnetLeader())
                if not info or not info.gameAccountInfo then return ERR_TRAVEL_PASS_NOT_WOW end
                local gameInfo = info.gameAccountInfo
                if not gameInfo.isOnline or gameInfo.clientProgram ~= BNET_CLIENT_WOW then return ERR_TRAVEL_PASS_NOT_WOW end
                if not gameInfo.isInCurrentRegion then return L["This friend is playing World of Warcraft in a different region."] end
                if gameInfo.wowProjectID ~= WOW_PROJECT_ID then return ERR_TRAVEL_PASS_WRONG_PROJECT end
            end
        end,
        function()
            if C_LFGList then
                if select(2, C_LFGList.GetNumApplications()) > 0 then return CANNOT_DO_THIS_WITH_LFGLIST_APP end
                if C_LFGList.HasActiveEntryInfo() then return CANNOT_DO_THIS_WHILE_LFGLIST_LISTED end
            end
        end,
        function()
            if ns.IsWargameFrameSpectatorMode() then return end
            local groupSize = ns.GetWargameFrameGroupSize()
            local minSize, maxSize
            if ns.IsWargameFrameBattleground() then
                local map = ns.MAPS[ns.GetWargameFrameCurrentMapIndex()]
                if map then
                    if map.isRandom then
                        local pvpType = 3
                        local size = groupSize
                        local pool = ns.GetWargameRandomBGPools()[size <= 10 and 1 or (size <= 15 and 2 or 3)]
                        local minS, maxS = 999, 0
                        for _, m in ipairs(ns.MAPS) do
                            if not m.isRandom and m.pvpType == pvpType and (pvpType ~= 3 or (pool and pool.ids[m.id])) then
                                minS = math.min(minS, m.minPlayers or 1)
                                maxS = math.max(maxS, m.maxPlayers or groupSize)
                            end
                        end
                        minSize, maxSize = minS, maxS
                    else minSize, maxSize = map.minPlayers or 1, map.maxPlayers or groupSize end
                end
            else
                local bracket = ns.BRACKETS[ns.GetWargameFrameBracket()]
                if bracket then minSize, maxSize = bracket.size, bracket.size end
            end
            minSize, maxSize = minSize or 1, maxSize or groupSize
            if groupSize < minSize then return (ns.IsWargameFrameBattleground() and L["Your group needs %d more |4player:players; to join this battleground."] or PVP_ARENA_NEED_MORE):format(minSize - groupSize)
            elseif groupSize > maxSize then return (ns.IsWargameFrameBattleground() and L["Your group needs %d less |4player:players; to join this battleground."] or PVP_ARENA_NEED_LESS):format(groupSize - maxSize) end
        end,
        function()
            local token, max = ns.GetWargameFrameGroupUnitToken()
            for i = 1, max do
                local unit = token .. i
                if UnitIsDeadOrGhost(unit) then return L["You cannot start a War Game because one of your group members is dead."] end
                if not UnitIsConnected(unit) then return L["You cannot start a War Game because one of your group members is disconnected."] end
                if UnitInOtherParty and UnitInOtherParty(unit) then return L["You cannot start a War Game because one of your group members is in instance group."] end
            end
        end,
        ns.CheckWargameQueueState,
        function()
            if ns.IsWargameFrameSpectatorMode() then return end
            local playerMin = ns.GetWargameLevelBracket(UnitLevel("player"))
            if ns.IsWargameFrameWargameMode() and ns.IsWargameFrameUseTarget() then
                if not ns.IsWarGameTargetValid() then return WARGAME_REQ_TARGET end
                local targetLevel = UnitLevel("target")
                if targetLevel and playerMin ~= ns.GetWargameLevelBracket(targetLevel) then return L["You cannot start a War Game because both party leaders are not in the same level range."] end
            elseif ns.GetWargameFrameBnetLeader() then
                local info = ns.FindBNetFriendByBattleTag(ns.GetWargameFrameBnetLeader())
                if info and info.gameAccountInfo and info.gameAccountInfo.characterLevel and playerMin ~= ns.GetWargameLevelBracket(info.gameAccountInfo.characterLevel) then return L["You cannot start a War Game because both party leaders are not in the same level range."] end
            end
        end,
        function()
            if ns.IsWargameFrameSpectatorMode() then return end
            if ns.IsWargameFrameWargameMode() and ns.IsWargameFrameUseTarget() then
                if not ns.IsWarGameTargetValid() then return WARGAME_REQ_TARGET end
            elseif not ns.GetWargameFrameBnetLeader() then return L["Select a Battle.net friend to challenge, or check Target."] end
        end,
    }
    for _, check in ipairs(checks) do
        button.tooltip = check()
        if button.tooltip then button:Disable(); return end
    end
    button:Enable()
end

-- ============================================================================
-- SEND QUEUE FUNCTIONS
-- ============================================================================
function WargameFrameMixin:GetSelectedMap()
    local pvpType = ns.IsWargameFrameBattleground() and 3 or 4
    local map = ns.MAPS[ns.GetWargameFrameCurrentMapIndex()]
    if map and map.isRandom then
        local size = ns.GetWargameFrameGroupSize()
        local pool = (pvpType == 3) and ns.GetWargameRandomBGPools()[size <= 10 and 1 or (size <= 15 and 2 or 3)]
        local candidates = {}
        for _, m in ipairs(ns.MAPS) do
            if not m.isRandom and m.pvpType == pvpType and (pvpType ~= 3 or (pool and pool.ids[m.id])) then candidates[#candidates + 1] = m end
        end
        map = #candidates > 0 and candidates[math.random(#candidates)] or nil
    end
    if not map then return nil, nil end
    local mapDescription = map.name
    if not ns.IsWargameFrameBattleground() then
        local bracket = ns.GetWargameBrackets()[ns.GetWargameFrameBracket()]
        if bracket then mapDescription = mapDescription .. " (" .. bracket.name .. ")" end
    end
    return map, mapDescription
end

function WargameFrameMixin:SendSpectatorQueue(map, mapDescription)
    local leaders = {}
    for _, info in pairs(ns.GetWargameFrameSpectatorLeaders()) do leaders[#leaders + 1] = info end
    if #leaders < 2 then return end
    local data = { leaders = leaders, map = map, mapDescription = mapDescription, responses = {}, queriesSent = 0, queriesCompleted = 0 }
    local function getLeaderNames(leader)
        local charName = leader.gameAccountInfo and leader.gameAccountInfo.characterName
        local realm = leader.gameAccountInfo and leader.gameAccountInfo.realmName
        local nameRealm = ns.FormatNameRealm(charName, realm)
        return nameRealm, nameRealm or ns.GetWargameFrameLeaderDisplayText(leader)
    end
    local function tryFinish(d)
        if d.queriesCompleted < d.queriesSent then return end
        local leaderInfos, errors = {}, {}
        d.responsesByIndex = {}
        for i, leader in ipairs(d.leaders) do
            local nameRealm, displayName = getLeaderNames(leader)
            local response = d.responses[nameRealm]
            if response then
                local err, leaderInfo = ns.ValidateWargameTarget(response, displayName, true, nil)
                if err then errors[#errors + 1] = err else leaderInfos[#leaderInfos + 1] = leaderInfo end
                d.responsesByIndex[i] = response
            else leaderInfos[#leaderInfos + 1] = leader; d.responsesByIndex[i] = nil end
        end
        if d.responsesByIndex[1] and d.responsesByIndex[2] then
            local r1, r2 = d.responsesByIndex[1], d.responsesByIndex[2]
            local _, name1 = getLeaderNames(d.leaders[1])
            local _, name2 = getLeaderNames(d.leaders[2])
            if r1.leaderName == r2.leaderName then ns.WargameFrameErrorPrint(L["You cannot start a War Game because %s and %s are in the same group."]:format(name1, name2)); return end
            if r1.groupSize ~= r2.groupSize then ns.WargameFrameErrorPrint(L["You cannot start a War Game because %s and %s have different group sizes."]:format(name1, name2)); return end
            if ns.GetWargameLevelBracket(r1.leaderLevel) ~= ns.GetWargameLevelBracket(r2.leaderLevel) then ns.WargameFrameErrorPrint(L["You cannot start a War Game because %s and %s are not in the same level range."]:format(name1, name2)); return end
        end
        if #errors > 0 then for _, err in ipairs(errors) do ns.WargameFrameErrorPrint(err) end; return end
        if #leaderInfos == 2 then
            local a, b = leaderInfos[1], leaderInfos[2]
            local bracket = ns.GetWargameBrackets()[ns.GetWargameFrameBracket()]
            StartSpectatorWarGame(a.accountName, b.accountName, bracket and bracket.size or 0, d.map.name, false)
            ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetWargameFrameLeaderDisplayText(a) .. " vs " .. ns.GetWargameFrameLeaderDisplayText(b) .. " - " .. d.mapDescription .. ".")
        end
    end
    for _, leader in ipairs(leaders) do
        local nameRealm = getLeaderNames(leader)
        data.queriesSent = data.queriesSent + 1
        if nameRealm then
            self:QueryTargetLeader(nameRealm, function(d, sender)
                local pending = ns.GetWargameFramePendingQueries()[sender]
                d.responses[sender] = pending and pending.response
                d.queriesCompleted = d.queriesCompleted + 1
                tryFinish(d)
            end, data)
        else data.queriesCompleted = data.queriesCompleted + 1; tryFinish(data) end
    end
end

function WargameFrameMixin:SendTargetWarGame(map, mapDescription)
    if not ns.IsWarGameTargetValid() then return end
    local targetName = ns.FormatNameRealm(UnitName("target"))
    local _, targetClass = UnitClass("target")
    if not targetName then
        StartWarGame("target", map.name)
        ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetClassColorText(targetClass, targetName) .. " - " .. mapDescription .. ".")
        return
    end
    local targetData = { map = map, mapDescription = mapDescription, targetName = targetName, targetClass = targetClass, myData = { groupSize = IsInGroup() and ns.GetWargameFrameGroupSize() or 0, leaderLevel = UnitLevel("player") } }
    self:QueryTargetLeader(targetName, function(d, sender)
        local pending = ns.GetWargameFramePendingQueries()[sender]
        local err = ns.ValidateWargameTarget(pending and pending.response, d.targetName, false, d.myData)
        if err then ns.WargameFrameErrorPrint(err); return end
        StartWarGame("target", d.map.name)
        ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetClassColorText(d.targetClass, d.targetName) .. " - " .. d.mapDescription .. ".")
    end, targetData)
end

function WargameFrameMixin:SendBNetFriendWarGame(map, mapDescription, accountName, accountInfo, mode)
    mode = mode or ns.GetWargameFrameMode()
    if not accountName then
        accountInfo = ns.FindBNetFriendByBattleTag(ns.GetWargameFrameBnetLeader())
        if not accountInfo then return end
        local targetNameRealm = ns.FormatNameRealm(accountInfo.gameAccountInfo and accountInfo.gameAccountInfo.characterName, accountInfo.gameAccountInfo and accountInfo.gameAccountInfo.realmName)
        if not targetNameRealm then
            accountName = accountInfo.accountName or accountInfo.battleTag
            StartWarGameByName(accountName .. " " .. map.name)
            ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetWargameFrameLeaderDisplayText(accountInfo) .. " - " .. mapDescription .. ".")
            return
        end
        local friendData = { map = map, mapDescription = mapDescription, accountInfo = accountInfo, mode = mode, myData = { groupSize = IsInGroup() and ns.GetWargameFrameGroupSize() or 0, leaderLevel = UnitLevel("player") } }
        self:QueryTargetLeader(targetNameRealm, function(d, sender)
            local pending = ns.GetWargameFramePendingQueries()[sender]
            local err = ns.ValidateWargameTarget(pending and pending.response, targetNameRealm, false, d.myData)
            if err then ns.WargameFrameErrorPrint(err); return end
            local targetAccountName = pending and pending.response and pending.response.leaderName and ns.FindBNetFriendByNameRealm(pending.response.leaderName)
            local targetInfo = targetAccountName or d.accountInfo
            local finalAccountName = targetAccountName and (targetAccountName.accountName or targetAccountName.battleTag) or d.accountInfo.accountName or d.accountInfo.battleTag
            StartWarGameByName(finalAccountName .. " " .. d.map.name)
            ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetWargameFrameLeaderDisplayText(targetInfo) .. " - " .. d.mapDescription .. ".")
        end, friendData)
        return
    end
    StartWarGameByName(accountName .. " " .. map.name)
    ns.WargameFrameChatPrint(L["War Game request sent to "] .. ns.GetWargameFrameLeaderDisplayText(accountInfo) .. " - " .. mapDescription .. ".")
end

function WargameFrameMixin:SendQueue()
    local map, mapDescription = self:GetSelectedMap()
    if not map then return end
    if ns.IsWargameFrameSpectatorMode() then self:SendSpectatorQueue(map, mapDescription)
    elseif ns.IsWargameFrameUseTarget() and ns.IsWargameFrameTargetAllowed() then self:SendTargetWarGame(map, mapDescription)
    else self:SendBNetFriendWarGame(map, mapDescription) end
end

function WargameFrameMixin:QueryTargetLeader(targetNameRealm, callback, callbackArgs)
    ns.QueryWargameTargetLeader(targetNameRealm, callback, callbackArgs)
end

-- ============================================================================
-- GLOBAL UI HANDLERS (для XML)
-- ============================================================================
function WargameFrameTargetCheckButton_OnClick(self)
    PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    ns.SetWargameFrameUseTarget(self:GetChecked())
    WargameFrame:UpdateTargetCheckButtonState()
    WargameFrame:UpdateStartButtonState()
end

function WargameFrameStartButton_OnClick(self)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    WargameFrame:SendQueue()
end

-- ============================================================================
-- EVENT FRAME (без CHAT_MSG_ADDON — теперь в Dispatcher)
-- ============================================================================
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("UI_ERROR_MESSAGE")
frame:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" and arg1 == addonName then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, ns.PREFIX) end
    elseif event == "UI_ERROR_MESSAGE" and arg1 == 895 and type(arg2) == "string" then
        ns.WargameFrameChatPrint("|cffff0000" .. arg2 .. (arg2:sub(-1) == "." and " " or ". ") .. "|r")
    end
end)

-- ============================================================================
-- SLASH COMMANDS & EXPORTS
-- ============================================================================
local function OpenWargame(mode)
    if not PVEFrame then
        if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_PVPUI")
        elseif LoadAddOn then pcall(LoadAddOn, "Blizzard_PVPUI") end
    end
    if not PVEFrame then return end
    if not PVEFrame:IsShown() then ShowUIPanel(PVEFrame) end
    if PVEFrame_ShowFrame then PVEFrame_ShowFrame("PVPUIFrame") end
    if WargameFrame and WargameFrame.OpenFor then WargameFrame:OpenFor(mode) end
end

SLASH_WARGAME1, SLASH_WARGAME2 = "/wg", "/wargame"
SlashCmdList["WARGAME"] = function() OpenWargame("WargamesButton") end

SLASH_WARGAMESPEC1 = "/wgs"
SlashCmdList["WARGAMESPEC"] = function() OpenWargame("SpectatorButton") end

-- Плоский экспорт (вместо ns.WargameUI = { OpenFor = ... })
function ns.OpenWargameFrame(mode) OpenWargame(mode) end