local addonName, ns = ...
local L = ns.L

-- ============================================================================
-- BUTTON DEFINITIONS
-- ============================================================================
local BUTTONS = {
    regular = {
        RandomBGButton = {
            sizeText = L["Random"], typeText = BATTLEGROUNDS,
            tooltipTitle = BONUS_BUTTON_RANDOM_BG_TITLE, tooltipBody = BONUS_BUTTON_RANDOM_BG_DESC,
            matchTypes = { random_bg = true }
        },
        Arena1Button = {
            sizeText = ARENA_CASUAL, typeText = ARENA,
            tooltipTitle = SKIRMISH, tooltipBody = BONUS_BUTTON_SKIRMISH_DESC
        },
        RandomEpicBGButton = {},
        BrawlButton = {},
        BrawlButton2 = {},
    },
    custom = {
        SoloShuffleButton = {
            sizeText = RATED_SOLO_SHUFFLE_SIZE, typeText = ARENA,
            tooltipTitle = PVP_RATED_SOLO_SHUFFLE, tooltipBody = RATED_SOLO_SHUFFLE_MODE_DESCRIPTION,
            matchTypes = { solo_shuffle = true }
        },
        Arena5v5Button = {
            sizeText = ARENA_5V5, typeText = ARENA,
            tooltipTitle = ARENA_BATTLES_5V5, matchTypes = { arena_5v5 = true }
        },
    },
}

local BUTTON_MATCH_TYPES = {}
for _, group in pairs(BUTTONS) do
    for btn, def in pairs(group) do
        if def.matchTypes then BUTTON_MATCH_TYPES[btn] = def.matchTypes end
    end
end

function ns.GetHonorButtons() return BUTTONS end
function ns.GetHonorButtonMatchTypes() return BUTTON_MATCH_TYPES end

function ns.GetHonorRegularButtonKeys()
    local k = {}
    for key in pairs(BUTTONS.regular) do k[#k + 1] = key end
    return k
end

function ns.GetHonorCustomButtonKeys()
    local k = {}
    for key in pairs(BUTTONS.custom) do k[#k + 1] = key end
    return k
end

function ns.GetHonorAllButtonKeys()
    local k = ns.GetHonorRegularButtonKeys()
    for _, key in ipairs(ns.GetHonorCustomButtonKeys()) do k[#k + 1] = key end
    return k
end

function ns.IsHonorCustomButton(key) return BUTTONS.custom[key] ~= nil end

function ns.GetHonorButtonMeta(key)
    for _, group in pairs(BUTTONS) do if group[key] then return group[key] end end
end

-- ============================================================================
-- TIER UTILITIES
-- ============================================================================
function ns.GetHonorTier(rating)
    for _, t in ipairs(ns.PvPTiers) do
        if rating >= t.min and rating <= t.max then return t end
    end
    return ns.PvPTiers[1]
end

-- ============================================================================
-- READINESS CHECK
-- ============================================================================
function ns.IsHonorFrameReady()
    return C_AddOns.IsAddOnLoaded("Blizzard_PVPUI") and HonorFrame and HonorFrame.BonusFrame
end