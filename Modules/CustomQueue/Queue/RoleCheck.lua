local addonName, ns = ...

-- ============================================================================
-- INTERNAL STATE
-- ============================================================================
local roleCheckActive = false
local roleCheckTimer = nil
local roleCheckResults = {}
local roleCheckExpectedPlayers = {}

local customRoleCheckAcceptButton = nil
local customRoleCheckDeclineButton = nil
local roleCheckOnHideHooked = false

-- ============================================================================
-- UTILITIES
-- ============================================================================
local function GetQueue(key)
    for _, q in ipairs({
        { key = "SOLO_SHUFFLE", title = PVP_RATED_SOLO_SHUFFLE },
        { key = "ARENA_5V5",    title = ARENA_BATTLES_5V5 },
    }) do if q.key == key then return q end end
    return nil
end

-- ============================================================================
-- ROLE CHECK FLOW
-- ============================================================================
local function FinishRoleCheck(success, missingPlayers)
    roleCheckActive = false
    if roleCheckTimer then roleCheckTimer:Cancel(); roleCheckTimer = nil end
    if success then
        ns.JoinQueueByKey("ARENA_5V5", true)
    else
        PlaySound(SOUNDKIT.LFG_DENIED)
        if missingPlayers then
            for _, playerName in ipairs(missingPlayers) do
                local shortName = playerName
                local name, realm = playerName:match("^(.+)%-(.+)$")
                if name then
                    local myRealm = GetNormalizedRealmName()
                    if myRealm and realm == myRealm then shortName = name end
                end
                DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(
                    ERR_LFG_PLAYER_DECLINED_ROLE_CHECK:format(shortName)))
            end
        end
    end
end

local function ShowRoleCheckPopup(queueName)
    PVPRoleCheckPopup_Display(PVPRoleCheckPopup, queueName)

    if not roleCheckOnHideHooked then
        roleCheckOnHideHooked = true
        PVPRoleCheckPopup:HookScript("OnHide", function()
            if customRoleCheckAcceptButton then customRoleCheckAcceptButton:Hide() end
            if customRoleCheckDeclineButton then customRoleCheckDeclineButton:Hide() end
            if PVPRoleCheckPopupAcceptButton then PVPRoleCheckPopupAcceptButton:Show() end
            if PVPRoleCheckPopupDeclineButton then PVPRoleCheckPopupDeclineButton:Show() end
        end)
    end

    PVPRoleCheckPopupAcceptButton:Hide()
    PVPRoleCheckPopupDeclineButton:Hide()

    if not customRoleCheckAcceptButton then
        customRoleCheckAcceptButton = CreateFrame("Button", nil, PVPRoleCheckPopup, "UIPanelButtonTemplate")
        local real = PVPRoleCheckPopupAcceptButton
        customRoleCheckAcceptButton:SetAllPoints(real)
        customRoleCheckAcceptButton:SetText(real:GetText())

        customRoleCheckAcceptButton:SetScript("OnClick", function()
            local roles = {}
            if PVPRoleCheckPopupRoleButtonTank.checkButton:GetChecked() then roles[#roles+1] = "T" end
            if PVPRoleCheckPopupRoleButtonHealer.checkButton:GetChecked() then roles[#roles+1] = "H" end
            if PVPRoleCheckPopupRoleButtonDPS.checkButton:GetChecked() then roles[#roles+1] = "D" end

            local joined = table.concat(roles)
            SetPVPRoles(joined:find("T") ~= nil, joined:find("H") ~= nil, joined:find("D") ~= nil)

            -- Подписка: у аккаунта без неё GameLimitedMode_IsActive() == true
            local isSubscribed = not GameLimitedMode_IsActive()
            local _, _, _, _, _, _, _, isAppearOffline = BNGetInfo()

            local response
            if #roles == 0 then
                response = "GA,RC_RESP,NO_ROLES"
            else
                local flags = {}
                if isAppearOffline then flags[#flags + 1] = "OFFLINE" end
                if not isSubscribed then flags[#flags + 1] = "NOSUB" end
                flags[#flags + 1] = "R:" .. joined
                response = "GA,RC_RESP,OK," .. table.concat(flags, ",")
            end

            ns.SendGroup(response, "ALERT")
            PVPRoleCheckPopup:Hide()
        end)
    end

    if not customRoleCheckDeclineButton then
        customRoleCheckDeclineButton = CreateFrame("Button", nil, PVPRoleCheckPopup, "UIPanelButtonTemplate")
        local real = PVPRoleCheckPopupDeclineButton
        customRoleCheckDeclineButton:SetAllPoints(real)
        customRoleCheckDeclineButton:SetText(real:GetText())
        customRoleCheckDeclineButton:SetScript("OnClick", function()
            ns.SendGroup("GA,RC_RESP,NO_ROLES", "ALERT")
            PVPRoleCheckPopup:Hide()
        end)
    end

    customRoleCheckAcceptButton:Show()
    customRoleCheckDeclineButton:Show()
end

function ns.StartQueueRoleCheck(queueKey)
    if roleCheckActive then return end
    local q = GetQueue(queueKey)
    if not q then return end
    ns.SendGroup("GA,RC," .. q.key, "ALERT")
end

function ns.CancelQueueRoleCheck()
    if not roleCheckActive then return end
    if roleCheckTimer then roleCheckTimer:Cancel(); roleCheckTimer = nil end
    roleCheckActive = false
    roleCheckResults = {}
    roleCheckExpectedPlayers = {}
end

function ns.CollectGroupMembersForQueue(queueKey)
    local myName = ns.FormatNameRealm(UnitName("player"))
    local info = ns.GetQueueMyInfo(queueKey)
    local list = {{
        name = myName, roles = info.roles,
        subscribed = info.subscribed, appearOffline = info.appearOffline,
    }}
    for name, result in pairs(roleCheckResults) do
        if name ~= myName and result.status == "OK" then
            list[#list + 1] = {
                name = name, roles = result.roles,
                subscribed = not result.nosub,
                appearOffline = result.offline and true or nil,
            }
        end
    end
    return list
end

function ns.HandleQueueRoleCheckInit(sender, queueTitle)
    if not ns.FormatNameRealm(sender) or not queueTitle or queueTitle == "" then return end
    if not ns.HasQueueGroup() then return end

    PlaySound(SOUNDKIT.READY_CHECK)
    DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(ERR_LFG_ROLE_CHECK_INITIATED))
    UIErrorsFrame:AddMessage(ERR_LFG_ROLE_CHECK_INITIATED, YELLOW_FONT_COLOR:GetRGB())

    roleCheckResults = {}
    roleCheckActive = true
    roleCheckExpectedPlayers = {}

    local myName = ns.FormatNameRealm(UnitName("player"))
    local numMembers = GetNumGroupMembers(1) or 0
    for i = 1, numMembers - 1 do
        local unit = "party" .. i
        if UnitExists(unit) and UnitIsPlayer(unit) then
            local nameRealm = ns.FormatNameRealm(UnitName(unit))
            if nameRealm and nameRealm ~= myName then roleCheckExpectedPlayers[nameRealm] = true end
        end
    end

    if UnitIsGroupLeader("player", 1) then
        local tank, healer, dps = GetPVPRoles()
        local roles = {}
        if tank then roles[#roles + 1] = "T" end
        if healer then roles[#roles + 1] = "H" end
        if dps then roles[#roles + 1] = "D" end
        if #roles > 0 then
            local rolesStr = table.concat(roles, ";")
            ns.SendGroup("GA,RC_RESP,OK,R:" .. rolesStr, "ALERT")
            roleCheckResults[myName] = { status = "OK", offline = false, nosub = false, roles = rolesStr }
        end
    else
        if PVPRoleCheckPopup and PVPRoleCheckPopup:IsShown() then return end
        ShowRoleCheckPopup(queueTitle)
    end

    if roleCheckTimer then roleCheckTimer:Cancel() end
    roleCheckTimer = C_Timer.NewTimer(10, function()
        if not roleCheckActive then return end
        local missing = {}
        for nameRealm in pairs(roleCheckExpectedPlayers) do
            local r = roleCheckResults[nameRealm]
            if not r or r.status == "NO_ROLES" then missing[#missing + 1] = nameRealm end
        end
        FinishRoleCheck(#missing == 0, missing)
    end)
end

function ns.HandleQueueRoleResponse(sender, rawMessage)
    local senderNameRealm = ns.FormatNameRealm(sender)
    if not senderNameRealm then return end

    local parts = {}
    for part in rawMessage:gmatch("([^,]+)") do parts[#parts + 1] = part end
    if #parts < 3 then return end

    local status = parts[3]
    local flags, rolesStr = {}, nil
    for i = 4, #parts do
        if parts[i]:sub(1, 2) == "R:" then rolesStr = parts[i]:sub(3)
        else flags[parts[i]] = true end
    end

    if status == "OK" and rolesStr then
        local icons = {}
        for role in rolesStr:gmatch("([^;]+)") do
            if role == "T" then icons[#icons + 1] = INLINE_TANK_ICON .. " " .. TANK
            elseif role == "H" then icons[#icons + 1] = INLINE_HEALER_ICON .. " " .. HEALER
            elseif role == "D" then icons[#icons + 1] = INLINE_DAMAGER_ICON .. " " .. DAMAGE end
        end
        local shortName = senderNameRealm
        local name, realm = senderNameRealm:match("^(.+)%-(.+)$")
        if name then
            local myRealm = GetNormalizedRealmName()
            if myRealm and realm == myRealm then shortName = name end
        end
        DEFAULT_CHAT_FRAME:AddMessage(YELLOW_FONT_COLOR:WrapTextInColorCode(
            LFG_ROLE_CHECK_ROLE_CHOSEN:format(shortName, table.concat(icons, ", "))))
    end

    roleCheckResults[senderNameRealm] = { status = status, offline = flags["OFFLINE"] or false, nosub = flags["NOSUB"] or false, roles = rolesStr }

    local numMembers = GetNumGroupMembers(1) or 0
    if numMembers <= 1 then FinishRoleCheck(true); return end

    local myName = ns.FormatNameRealm(UnitName("player"))
    local allReady = true
    for i = 1, numMembers - 1 do
        local unit = "party" .. i
        if UnitExists(unit) and UnitIsPlayer(unit) then
            local nameRealm = ns.FormatNameRealm(UnitName(unit))
            if nameRealm and nameRealm ~= myName then
                local r = roleCheckResults[nameRealm]
                if not r or r.status == "NO_ROLES" then allReady = false end
            end
        end
    end
    if allReady then FinishRoleCheck(true) end
end