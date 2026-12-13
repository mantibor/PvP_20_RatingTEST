local addonName, ns = ...

local L = ns.L

-- ============================================================================
-- WARGAME-SPECIFIC CONSTANTS
-- ============================================================================

local RANDOM_BG_POOLS = {
    { ids = { [1014] = true, [120] = true },                            maxPlayers = 10 },
    { ids = { [1018] = true, [7] = true },                              maxPlayers = 15 },
    { ids = { [1] = true,      [30] = true, [1017] = true, [1020] = true },  maxPlayers = 40 },
}

local BRACKETS = {
    { name = BATTLEGROUNDS,          size = 0 },
    { name = PVP_RATED_SOLO_SHUFFLE, size = 3 },
    { name = ARENA_2V2,              size = 2 },
    { name = ARENA_3V3,              size = 3 },
    { name = ARENA_5V5,              size = 5 },
}

local MODES = {
    WARGAMES = {
        title = WARGAMES,
        icon = "InterfaceIconsability_warrior_offensivestance",
        showBracket = true,
        showTarget = true,
    },
    SPECTATOR = {
        title = L["Spectator Mode"],
        icon = "InterfaceIconsinv_leatherworking_70_loveseat",
        showBracket = true,
        showTarget = false,
    }
}

local UI_EVENTS = {
    "LFG_UPDATE", "LFG_QUEUE_STATUS_UPDATE", "UPDATE_BATTLEFIELD_STATUS",
    "LOBBY_MATCHMAKER_QUEUE_STATUS_UPDATE", "LFG_LIST_ACTIVE_ENTRY_UPDATE",
    "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_RESULT_UPDATED",
    "LFG_LIST_APPLICANT_UPDATED", "PET_BATTLE_QUEUE_STATUS",
    "GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED", "PARTY_LEADER_CHANGED",
    "PLAYER_ENTERING_WORLD"
}

local FRIEND_EVENTS = {
    "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE",
    "BN_FRIEND_ACCOUNT_OFFLINE", "BN_FRIEND_LIST_SIZE_CHANGED",
    "FRIENDLIST_UPDATE"
}

-- ============================================================================
-- INTERNAL STATE
-- ============================================================================
local state = {
    currentMode = MODES.WARGAMES,
    currentBracket = 1,
    mapArena = nil,
    mapBattleground = nil,
    useTarget = false,
    bnetPartyLeader = nil,
    spectatorLeaders = {},
    pendingQueries = {},
}

-- ============================================================================
-- STATE EXPORTS
-- ============================================================================
function ns.GetWargameFrameMode() return state.currentMode end
function ns.SetWargameFrameMode(mode) state.currentMode = mode end
function ns.GetWargameFrameModes() return MODES end

function ns.GetWargameFrameBracket() return state.currentBracket end
function ns.SetWargameFrameBracket(idx) state.currentBracket = idx end

function ns.GetWargameFrameMapArena() return state.mapArena end
function ns.SetWargameFrameMapArena(idx) state.mapArena = idx end
function ns.GetWargameFrameMapBattleground() return state.mapBattleground end
function ns.SetWargameFrameMapBattleground(idx) state.mapBattleground = idx end

function ns.IsWargameFrameUseTarget() return state.useTarget end
function ns.SetWargameFrameUseTarget(val) state.useTarget = val end

function ns.GetWargameFrameBnetLeader() return state.bnetPartyLeader end
function ns.SetWargameFrameBnetLeader(tag) state.bnetPartyLeader = tag end

function ns.GetWargameFrameSpectatorLeaders() return state.spectatorLeaders end
function ns.SetWargameFrameSpectatorLeader(tag, info) state.spectatorLeaders[tag] = info end
function ns.ClearWargameFrameSpectatorLeader(tag) state.spectatorLeaders[tag] = nil end

function ns.GetWargameFramePendingQueries() return state.pendingQueries end
function ns.SetWargameFramePendingQuery(nameRealm, data) state.pendingQueries[nameRealm] = data end
function ns.ClearWargameFramePendingQuery(nameRealm) state.pendingQueries[nameRealm] = nil end

function ns.GetWargameFrameUIEvents() return UI_EVENTS end
function ns.GetWargameFrameFriendEvents() return FRIEND_EVENTS end

function ns.GetWargameRandomBGPools() return RANDOM_BG_POOLS end
function ns.GetWargameBrackets() return BRACKETS end

-- ============================================================================
-- BASE HELPERS
-- ============================================================================
function ns.WargameFrameChatPrint(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cFFFF8000PvP 20 Rating:|r " .. msg)
end

function ns.WargameFrameErrorPrint(msg)
    UIErrorsFrame:AddMessage("PvP 20 Rating: " .. msg, 1, 0.1, 0.1, 1)
end

function ns.GetWargameFrameGroupSize()
    return math.max(GetNumGroupMembers(1) or 0, 1)
end

function ns.IsWarGameTargetValid()
    return UnitExists("target") and UnitIsPlayer("target")
        and not UnitIsUnit("player", "target") and UnitLeadsAnyGroup("target")
end

function ns.GetWargameLevelBracket(level)
    if level < 20 then return 10, 19 end
    local min = math.floor((level - 20) / 10) * 10 + 20
    return min, min + 9
end

function ns.IsWargameFrameWargameMode()
    return state.currentMode == MODES.WARGAMES
end

function ns.IsWargameFrameSpectatorMode()
    return state.currentMode == MODES.SPECTATOR
end

function ns.IsWargameFrameTargetAllowed()
    if not ns.IsWargameFrameWargameMode() then return false end
    local bracket = ns.BRACKETS[state.currentBracket]
    return bracket == nil or bracket.name ~= PVP_RATED_SOLO_SHUFFLE
end

function ns.IsWargameFrameBattleground()
    local bracket = ns.BRACKETS[state.currentBracket]
    return (ns.IsWargameFrameWargameMode() or ns.IsWargameFrameSpectatorMode()) and bracket and bracket.size == 0
end

function ns.GetWargameFrameCurrentMapIndex()
    return ns.IsWargameFrameBattleground() and state.mapBattleground or state.mapArena
end

function ns.SetWargameFrameCurrentMapIndex(index)
    if ns.IsWargameFrameBattleground() then state.mapBattleground = index else state.mapArena = index end
end

function ns.FindWargameFrameDefaultMapIndex(pvpType)
    for i, map in ipairs(ns.MAPS) do
        if map.isRandom and map.pvpType == pvpType then return i end
    end
    return 1
end

function ns.GetWargameFrameGroupUnitToken()
    local size = ns.GetWargameFrameGroupSize()
    return size > (MAX_PARTY_MEMBERS + 1) and "raid" or "party", size > (MAX_PARTY_MEMBERS + 1) and size or size - 1
end

function ns.GetWargameFrameLeaderDisplayText(info)
    if not info then return end
    local accName = info.accountName or info.battleTag
    local charName = info.gameAccountInfo and info.gameAccountInfo.characterName
    local className = info.gameAccountInfo and info.gameAccountInfo.className
    if charName and charName ~= "" then
        return "|cff82c5ff" .. accName .. "|r " .. ns.GetClassColorText(className, "(" .. charName .. ")")
    end
    return "|cff82c5ff" .. accName .. "|r"
end