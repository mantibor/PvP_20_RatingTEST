local addonName, ns = ...
local L = ns.L

-- ============================================================================
-- STATE
-- ============================================================================
ns._matchRatings = ns._matchRatings or {}
ns.lastMatchApprox = nil

local hooks = {
    table = false,
    cell = false,
    matchmaking = false,
    earnings = false,
}

function ns.GetScoreboardHooks() return hooks end