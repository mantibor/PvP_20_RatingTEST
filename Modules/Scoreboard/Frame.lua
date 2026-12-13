local addonName, ns = ...
local L = ns.L

-- ============================================================================
-- EARNINGS UI UPDATE
-- ============================================================================
local function UpdateEarningsRating()
    if not ns.GetMatchType() then return end
    local results = _G.PVPMatchResults
    if not results then return end

    local approx = ns.lastMatchApprox
    if not approx then ns.RecomputeScoreboardRatings(); approx = ns.lastMatchApprox end
    if not approx then return end

    local ratingVal = tonumber(approx.approxRating) or 0
    local tier = ns.PvPTiers[1]
    for _, t in ipairs(ns.PvPTiers) do
        if ratingVal >= t.min and ratingVal <= t.max then tier = t; break end
    end

    local ratingButton = results.ratingButton
    if ratingButton and ratingButton.Icon then
        ratingButton.Icon:SetTexture(tier.icon)
        ratingButton.Icon:Show()
    end

    if ratingButton and ratingButton.Init then
        ratingButton:Init(approx.oldRating or 0, approx.ratingChange or 0)
    end
    if ratingButton and ratingButton.RankingShadow then ratingButton.RankingShadow:Hide() end
    if ratingButton and ratingButton.Ranking then ratingButton.Ranking:Hide() end

    local change = approx.ratingChange or 0
    local ratingText = results.ratingText
    if ratingText then
        if change ~= 0 then ratingText:SetText(PVP_RATING_CHANGE:format(FormatValueWithSign(change)))
        else ratingText:SetText(PVP_RATING_UNCHANGED) end
        ratingText:Show()
    end

    local ratingFrame = results.ratingFrame
    ratingFrame:ClearAllPoints()
    local prev = (results.conquestFrame and results.conquestFrame:IsShown() and results.conquestFrame) or
                 (results.honorFrame and results.honorFrame:IsShown() and results.honorFrame)
    if prev then ratingFrame:SetPoint("LEFT", prev, "RIGHT", 22, 0)
    else ratingFrame:SetPoint("TOPLEFT", results.progressHeader, "BOTTOMLEFT", 3, -11) end
    ratingFrame:Show()

    local progress = results.progressContainer
    local hasItems = results.rewardsContainer and results.rewardsContainer:IsShown()
    progress:ClearAllPoints()
    if hasItems then progress:SetPoint("TOPLEFT", results.rewardsContainer, "TOPRIGHT", 50, 0)
    else progress:SetPoint("TOPLEFT") end
    progress:Show()

    local earnings = results.earningsContainer
    if earnings then earnings:Show(); earnings:MarkDirty() end
    progress:MarkDirty()
    ratingFrame:MarkDirty()
end

-- ============================================================================
-- HOOKS SETUP
-- ============================================================================
local function SetupScoreboardHooks()
    ns.SetupScoreboardTableHooks()

    local hooks = ns.GetScoreboardHooks()

    -- Matchmaking Text — средний рейтинг команд
    if not hooks.matchmaking and PVPMatchUtil and PVPMatchUtil.UpdateMatchmakingText then
        hooks.matchmaking = true
        hooksecurefunc(PVPMatchUtil, "UpdateMatchmakingText", function(fontString)
            if not ns.GetMatchType() or not fontString then return end
            ns.RecomputeScoreboardRatings()
            local approx = ns.lastMatchApprox
            if not approx then return end

            local allyText = HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(BreakUpLargeNumbers(approx.realAllyAvg))
            local enemyText = HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(BreakUpLargeNumbers(approx.realEnemyAvg))
            local text = L["Your Team's Average Rating: %s"]:format(allyText) .. "\n" .. L["Enemy Team's Average Rating: %s"]:format(enemyText)

            fontString:SetText(text)
            fontString:Show()
        end)
    end

    -- Earnings — окно наград
    if not hooks.earnings then
        local frame = _G.PVPMatchResults
        if frame and frame.DisplayRewards then
            hooks.earnings = true
            hooksecurefunc(frame, "DisplayRewards", UpdateEarningsRating)
        end
    end
end

-- ============================================================================
-- EVENT FRAME
-- ============================================================================
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PVP_MATCH_COMPLETE")
f:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then SetupScoreboardHooks() end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if ns.GetMatchType() then ns.RecomputeScoreboardRatings() end
    elseif event == "PVP_MATCH_COMPLETE" then
        if ns.GetMatchType() then
            ns.RecomputeScoreboardRatings()
            UpdateEarningsRating()
        end
    end
end)