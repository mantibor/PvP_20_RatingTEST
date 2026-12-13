local addonName, ns = ...

local AceComm = LibStub and LibStub("AceComm-3.0", true)
local Comm = {}
if AceComm then AceComm:Embed(Comm) end

-- ============================================================================
-- 1. SYSTEM MESSAGE SUPPRESSION
-- ============================================================================
local suppressFilterActive = false
local lastSendTime = 0
local suppressWatcher = nil
local SUPPRESS_IDLE = 1

local function SystemMsgFilter(_, _, msg)
    return type(msg) == "string" and not (issecretvalue and issecretvalue(msg))
end

local function SetSystemMessagesSuppressed(on)
    if not ChatFrame_AddMessageEventFilter then return end
    if on and not suppressFilterActive then
        ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", SystemMsgFilter)
        suppressFilterActive = true
    elseif not on and suppressFilterActive then
        ChatFrame_RemoveMessageEventFilter("CHAT_MSG_SYSTEM", SystemMsgFilter)
        suppressFilterActive = false
    end
end

local function SuppressWatcherTick()
    if not suppressFilterActive or (GetTime() - lastSendTime) >= SUPPRESS_IDLE then
        SetSystemMessagesSuppressed(false)
        if suppressWatcher then suppressWatcher:Cancel(); suppressWatcher = nil end
    end
end

local function OnOurMessageSent()
    lastSendTime = GetTime()
    SetSystemMessagesSuppressed(true)
    if not suppressWatcher then suppressWatcher = C_Timer.NewTicker(0.25, SuppressWatcherTick) end
end

if C_ChatInfo and C_ChatInfo.SendAddonMessage then
    hooksecurefunc(C_ChatInfo, "SendAddonMessage", function(prefix)
        if prefix == ns.PREFIX then OnOurMessageSent() end
    end)
end

-- ============================================================================
-- 2. UTILITIES & VALIDATION
-- ============================================================================
local function IsPlayerValid(nameRealm)
    if not nameRealm then return false end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") and ns.FormatNameRealm(UnitName(unit)):lower() == nameRealm:lower() then
            return UnitIsConnected(unit) and not UnitInOtherParty(unit)
        end
    end
    for i = 1, 40 do
        local unit = "raid" .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") and ns.FormatNameRealm(UnitName(unit)):lower() == nameRealm:lower() then
            return UnitIsConnected(unit) and not UnitInOtherParty(unit)
        end
    end
    return true
end

function ns.CanSendAddonMessage()
    if not ns.IsLevel(UnitLevel("player")) then return false end
    local _, instanceType = GetInstanceInfo()
    if (instanceType == "arena" or instanceType == "pvp") and C_PvP.IsMatchActive() and not C_PvP.IsMatchComplete() then
        return false
    end
    return true
end

function ns.IsQueuePayload(text)
    if type(text) ~= "string" or #text < 2 then return false end
    local k = text:sub(1, 2)
    return k == "QS" or k == "QL" or k == "HQ" or k == "HR" or k == "WS" or
           k == "WA" or k == "WG" or k == "GN" or k == "GA" or k == "VQ" or k == "VR"
end

-- ============================================================================
-- 3. PAYLOAD PACKING / UNPACKING
-- ============================================================================
local KEY_PACK = { SOLO_SHUFFLE = "SS", ARENA_5V5 = "5V5" }
local KEY_UNPACK = { SS = "SOLO_SHUFFLE", ["5V5"] = "ARENA_5V5" }

local function MapFields(text, map)
    return (text:gsub("[^,]+", map))
end

local function ShiftStatTime(text, sign)
    local head, t, tail = text:match("^(QS,[^,]*,)(%-?%d+)(.*)$")
    if not head then return text end
    return head .. string.format("%d", tonumber(t) + sign * ns.SeasonBase()) .. tail
end

function ns.PackQueueKeys(text)
    if not ns.IsQueuePayload(text) then return text end
    text = ShiftStatTime(MapFields(text, KEY_PACK), -1)
    local packed = ns.PackNamesInText(text)
    local bin = ns.PackNameMessage(text)
    if bin and #bin < #packed and ns.UnpackNameMessage(bin) == text then return bin end
    return packed
end

function ns.UnpackQueueKeys(text)
    if not ns.IsQueuePayload(text) then return text end
    local k = text:sub(1, 2)
    if k == "HQ" or k == "HR" or k == "WS" then
        local unpacked = ns.UnpackNameMessage(text)
        if unpacked then text = unpacked end
    end
    return ShiftStatTime(ns.UnpackNamesInText(MapFields(text, KEY_UNPACK)), 1)
end

-- ============================================================================
-- 4. SEND FUNCTIONS (транспорт)
-- ============================================================================
function ns.SendAddonMessage(channel, target, payload, prio)
    if not payload or not AceComm or not ns.CanSendAddonMessage() then return false end
    payload = ns.PackQueueKeys(payload)
    Comm:SendCommMessage(ns.PREFIX, payload, channel, target, prio or "BULK")
    return true
end

function ns.SendWhisper(payload, target, prio)
    if not payload or not target or ns.IsBlacklisted(target) then return false end
    return ns.SendAddonMessage("WHISPER", target, payload, prio)
end

function ns.SendGroup(payload, prio)
    if IsInGroup(1) and (GetNumGroupMembers(1) or 0) > 1 then
        return ns.SendAddonMessage("PARTY", nil, payload, prio)
    end
end

function ns.SendGuild(payload, prio)
    if IsInGuild() and payload then return ns.SendAddonMessage("GUILD", nil, payload, prio) end
    return false
end

function ns.SendInstance(payload, prio)
    if (GetNumGroupMembers() or 0) <= 1 then return false end
    if IsInGroup(2) and (GetNumGroupMembers(2) or 0) > 1 then
        return ns.SendAddonMessage("INSTANCE_CHAT", nil, payload, prio)
    elseif IsInGroup(1) and (GetNumGroupMembers(1) or 0) > 1 then
        local channel = (IsInRaid(1) and not GameLimitedMode_IsActive()) and "RAID" or "PARTY"
        return ns.SendAddonMessage(channel, nil, payload, prio)
    end
    return false
end

-- ============================================================================
-- 5. INCOMING (приём → передача в Dispatcher)
-- ============================================================================
local function OnCommReceived(prefix, payload, sender, distribution)
    if prefix ~= ns.PREFIX or ns.IsBlacklisted(sender) or not payload or #payload < 2 then return end

    local myName = ns.FormatNameRealm(UnitName("player"))
    local normalizedSender = ns.FormatNameRealm(sender)
    if normalizedSender and normalizedSender ~= myName then ns.AddPlayer(normalizedSender) end

    ns.DispatchMessage(sender, payload, distribution)
end

-- ============================================================================
-- 6. NETWORK EVENTS & MATCH SYNC
-- ============================================================================
local syncedInCurrentGroup = false

local function HandleRosterUpdate()
    if IsInGroup(LE_PARTY_CATEGORY_HOME) then
        if not syncedInCurrentGroup then
            syncedInCurrentGroup = true
            local req = "CQ" .. ns.EncodeForSend({ v = VERSION, req = true })
            if req then ns.SendInstance(req) end
            ns.BroadcastHandshake()
        end
    else
        syncedInCurrentGroup = false
    end
end

local function HandleMatchComplete()
    local enemyNames = {}
    local myGuid = UnitGUID("player")
    local total = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
    if total == 0 then return end

    local myFaction
    for i = 1, total do
        local ok, score = pcall(C_PvP.GetScoreInfo, i)
        if ok and score and score.guid == myGuid then myFaction = score.faction; break end
    end

    for i = 1, total do
        local ok, score = pcall(C_PvP.GetScoreInfo, i)
        if ok and score and score.guid and score.guid ~= myGuid then
            if myFaction ~= nil and score.faction ~= myFaction then
                local name = (score.name and score.name ~= "") and ns.FormatNameRealm(score.name) or nil
                if name then enemyNames[#enemyNames + 1] = name end
            end
        end
    end

    local req = "CQ" .. ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, req = true })
    if req then
        for _, name in ipairs(enemyNames) do
            if IsPlayerValid(name) then ns.SendWhisper(req, name) end
        end
    end

    local batch = ns.GetRandomCacheBatch()
    if batch then ns.SendGroup(batch) end

    ns.BroadcastHandshake()
end

local function HandlePlayerLogin()
    ns.ResetSessionSent()
    C_Timer.After(3, function()
        if not ns.CanSendAddonMessage() then return end
        local fullSnapshot = ns.BuildFullCacheSnapshot()
        if fullSnapshot then ns.SendGuild(fullSnapshot) end
        ns.SendHandshake("GUILD", nil)
    end)
end

-- ============================================================================
-- 7. EVENT FRAME
-- ============================================================================
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGOUT")
f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        if AceComm then
            Comm:RegisterComm(ns.PREFIX, function(prefix, message, distribution, sender)
                OnCommReceived(prefix, message, sender, distribution)
            end)
        end
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("PVP_MATCH_COMPLETE")
        self:RegisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_LOGIN" then
        HandlePlayerLogin()
    elseif event == "PLAYER_LOGOUT" then
        if suppressWatcher then suppressWatcher:Cancel(); suppressWatcher = nil end
        SetSystemMessagesSuppressed(false)
    elseif event == "GROUP_ROSTER_UPDATE" then
        HandleRosterUpdate()
    elseif event == "PVP_MATCH_COMPLETE" then
        HandleMatchComplete()
    end
end)