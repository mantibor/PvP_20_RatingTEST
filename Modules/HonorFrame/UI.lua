local addonName, ns = ...

-- ============================================================================
-- TIER FRAME CREATION
-- ============================================================================
function ns.CreateHonorTierFrame()
    if not (PVPQueueFrame and PVPQueueFrame.HonorInset and PVPQueueFrame.HonorInset.CasualPanel) then return end
    local casualPanel = PVPQueueFrame.HonorInset.CasualPanel
    if casualPanel.Tier then return end
    local honorLevelDisplay = casualPanel.HonorLevelDisplay
    if not honorLevelDisplay then return end
    local tierFrame = CreateFrame("Frame", nil, casualPanel, "TierFrame")
    tierFrame:SetPoint("TOP", honorLevelDisplay, "BOTTOM", 0, -70)
    casualPanel.Tier = tierFrame
end

-- ============================================================================
-- BUTTON SETUP
-- ============================================================================
function ns.SetupHonorAllButtons()
    local bf = HonorFrame.BonusFrame
    bf.WorldBattlesTexture:SetAtlas("pvpqueue-background-rated")
    bf.BrawlButton:Hide()
    bf.BrawlButton2:HookScript("OnShow", function(self) if self:IsShown() then self:Hide() end end)

    for _, key in ipairs(ns.GetHonorAllButtonKeys()) do
        local isCustom = ns.IsHonorCustomButton(key)
        local btn = bf[key]
        if not btn and isCustom then
            btn = CreateFrame("Button", nil, bf, "PvP20RatingButtonTemplate")
            btn.key = key
            bf[key] = btn
        end
        if btn then
            local meta = ns.GetHonorButtonMeta(key)
            btn:SetPushedAtlas("pvpqueue-button-down")
            btn:SetNormalAtlas("pvpqueue-button-up")
            btn:SetHighlightAtlas("pvpqueue-button-highlight", "ADD")
            btn.SelectedTexture:SetAtlas("pvpqueue-button-selected")
            btn:HookScript("OnSizeChanged", function(self, width, height)
                if width ~= 365 or height ~= 56 then
                    self:SetSize(365, 56)
                    self.Anchor:SetSize(365, 56)
                end
            end)
            if btn.Reward then
                btn.Reward:SetPoint("RIGHT", btn.Anchor, "RIGHT", -16, -2)
            end
            if meta and meta.sizeText then
                if not btn.TeamSizeText then
                    if btn.Title then btn.Title:Hide() end
                    btn.TeamSizeText = btn:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
                    btn.TeamSizeText:SetPoint("LEFT", btn.Anchor, 20, 7)

                    btn.TeamTypeText = btn:CreateFontString(nil, "ARTWORK", "GameFontDisable")
                    btn.TeamTypeText:SetPoint("LEFT", btn.Anchor, 19, 0)
                    btn.TeamTypeText:SetPoint("TOP", btn.TeamSizeText, "BOTTOM", 0, -3)

                    btn.TierIcon = btn:CreateTexture(nil, "ARTWORK")
                    btn.TierIcon:SetSize(40, 40)
                    btn.TierIcon:SetPoint("CENTER", btn.Anchor, -4, -1)

                    btn.Tier = btn.Tier or CreateFrame("Frame", nil, btn, "PVPTierTemplate")
                    btn.Tier:SetPoint("CENTER", btn.Anchor, -4, -1)

                    btn.CurrentRating = btn:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
                    btn.CurrentRating:SetPoint("LEFT", btn.TierIcon, "RIGHT", 4, 0)

                    btn.Winrate = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    btn.Winrate:SetPoint("TOPLEFT", btn.CurrentRating, "BOTTOMLEFT", 0, 0)
                end
                btn.TeamSizeText:SetText(meta.sizeText)
                if meta.typeText then btn.TeamTypeText:SetText(meta.typeText) end
                btn.Tier.Icon:SetTexture(2023043)
                btn.CurrentRating:SetText("0")
                btn.Winrate:SetText("0 - 0 (0.0%)")
            end
        end
    end
end

-- ============================================================================
-- BUTTON LAYOUT
-- ============================================================================
function ns.SetHonorCustomPoints()
    local buttons = {
        "RandomBGButton", "Arena1Button", "RandomEpicBGButton",
        "BrawlButton", "BrawlButton2", "SoloShuffleButton", "Arena5v5Button",
    }
    local function Layout()
        local prev
        for _, key in ipairs(buttons) do
            local btn = HonorFrame.BonusFrame[key]
            if btn and btn:IsShown() then
                btn:ClearAllPoints()
                if not prev then btn:SetPoint("TOP", HonorFrame.BonusFrame, "TOP", 0, -8)
                else btn:SetPoint("TOP", prev, "BOTTOM", 0, 0) end
                prev = btn
            end
        end
    end
    Layout()
    for _, key in ipairs(buttons) do
        local btn = HonorFrame.BonusFrame[key]
        if btn then
            btn:HookScript("OnShow", Layout)
            btn:HookScript("OnHide", Layout)
        end
    end
end

-- ============================================================================
-- FAKE QUEUE BUTTON
-- ============================================================================
local FakeQueueButton

local function OnCustomQueueClick(btnKey)
    if btnKey == "SoloShuffleButton" then
        ns.JoinSoloShuffle()
    elseif btnKey == "Arena5v5Button" then
        ns.JoinArena5v5()
    end
end

function ns.UpdateHonorFakeQueueButton()
    if not FakeQueueButton then return end
    local bf = HonorFrame.BonusFrame
    local isCustom, selectedKey = false, nil
    for _, key in ipairs(ns.GetHonorCustomButtonKeys()) do
        if bf.customSelectedButton == bf[key] then isCustom = true; selectedKey = key; break end
    end

    if isCustom then
        HonorFrame.QueueButton:Hide()
        FakeQueueButton:Show()
        FakeQueueButton:SetText(selectedKey == "SoloShuffleButton" and BATTLEFIELD_JOIN or HonorFrame.QueueButton:GetText())
        if selectedKey == "Arena5v5Button" and IsInGroup(1) and not UnitIsGroupLeader("player", 1) then
            FakeQueueButton:Disable()
        else
            FakeQueueButton:Enable()
        end
    else
        FakeQueueButton:Hide()
        HonorFrame.QueueButton:Show()
    end
end

function ns.SetupHonorFakeQueueButton()
    local bf = HonorFrame.BonusFrame
    if FakeQueueButton then return end
    local real = HonorFrame.QueueButton
    if not real then return end
    FakeQueueButton = CreateFrame("Button", "HonorFrame.QueueButton", HonorFrame, "UIPanelButtonTemplate")
    FakeQueueButton:SetAllPoints(real)
    FakeQueueButton:SetText(real:GetText())
    FakeQueueButton:Hide()
    FakeQueueButton:SetMotionScriptsWhileDisabled(true)
    FakeQueueButton:SetScript("OnClick", function()
        for _, key in ipairs(ns.GetHonorCustomButtonKeys()) do
            if bf.customSelectedButton == bf[key] then
                OnCustomQueueClick(key)
                break
            end
        end
    end)
    FakeQueueButton:SetScript("OnEnter", function(self)
        local isSoloShuffle = false
        for _, key in ipairs(ns.GetHonorCustomButtonKeys()) do
            if bf.customSelectedButton == bf[key] and key == "SoloShuffleButton" then
                isSoloShuffle = true
                break
            end
        end
        if not isSoloShuffle and IsInGroup(1) and not UnitIsGroupLeader("player", 1) then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ERR_NOT_LEADER, 1, 0, 0, 1, 1)
            GameTooltip:Show()
        end
    end)
    FakeQueueButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for _, key in ipairs(ns.GetHonorRegularButtonKeys()) do
        local realBtn = HonorFrame.BonusFrame[key]
        if realBtn then
            realBtn:HookScript("OnClick", function(self)
                if bf.customSelectedButton then
                    bf.customSelectedButton.SelectedTexture:Hide()
                    bf.customSelectedButton = nil
                    if not self.SelectedTexture:IsShown() then self.SelectedTexture:Show() end
                end
                ns.UpdateHonorFakeQueueButton()
            end)
            realBtn.SelectedTexture:HookScript("OnShow", function(self)
                if bf.customSelectedButton and self:IsShown() then self:Hide() end
            end)
        end
    end
    ns.UpdateHonorFakeQueueButton()
end

-- ============================================================================
-- CUSTOM BUTTON SELECTION
-- ============================================================================
function ns.SelectHonorCustomButton(key)
    if not ns.IsHonorFrameReady() then return false end
    local bf = HonorFrame.BonusFrame
    local btn = HonorFrame.BonusFrame[key]
    if not btn or bf.customSelectedButton == btn then return false end
    if bf.customSelectedButton then bf.customSelectedButton.SelectedTexture:Hide() end
    btn.SelectedTexture:Show()
    bf.customSelectedButton = btn
    if bf.selectedButton then
        bf.selectedButton.SelectedTexture:Hide()
        bf.selectedButton = nil
    end
    ns.UpdateHonorFakeQueueButton()
    return true
end

-- ============================================================================
-- UI UPDATES (RATING OVERLAYS, TIER FRAME)
-- ============================================================================
local function UpdateRankOverlay(btn, rating, bracket)
    if not btn or not btn.Tier then return end
    local rank = nil
    if rating > 2300 and ns.Leaderboard and ns.Leaderboard.GetLeaderboardRank then
        rank = ns.Leaderboard.GetLeaderboardRank(UnitGUID("player"), bracket)
    end
    if rank and btn.Tier.Ranking and btn.Tier.RankingShadow then
        btn.Tier.Ranking:SetText(rank)
        btn.Tier.Ranking:Show()
        btn.Tier.RankingShadow:Show()
    else
        if btn.Tier.Ranking then btn.Tier.Ranking:Hide() end
        if btn.Tier.RankingShadow then btn.Tier.RankingShadow:Hide() end
    end
end

function ns.UpdateHonorQueueButtonsStats()
    if not ns.IsHonorFrameReady() then return end
    local myGuid = UnitGUID("player")

    -- A. DataArchive Buttons (RandomBG, SoloShuffle, Arena5v5)
    local archiveStats = ns.GetArchiveStatsForGuid and ns.GetArchiveStatsForGuid(myGuid)
    local archiveMapping = {
        RandomBGButton    = { stats = archiveStats and archiveStats.randomBG,    bracket = "RANDOM_BATTLEGROUNDS" },
        SoloShuffleButton = { stats = archiveStats and archiveStats.soloShuffle, bracket = "SOLO_SHUFFLE" },
        Arena5v5Button    = { stats = archiveStats and archiveStats.wargame,     bracket = "WARGAMES" },
    }
    for btnKey, data in pairs(archiveMapping) do
        local btn = HonorFrame.BonusFrame[btnKey]
        if btn then
            local rating, played, won = 0, 0, 0
            if data.stats then
                rating = data.stats.rating or 0
                won = data.stats.wins or 0
                played = won + (data.stats.losses or 0)
            end
            if btn.Tier and btn.Tier.Icon then btn.Tier.Icon:SetTexture(ns.GetHonorTier(rating).icon) end
            if btn.CurrentRating then btn.CurrentRating:SetText(tostring(rating)) end
            if btn.Winrate then
                local winrate = played > 0 and math.floor(100 * won / played) or 0
                btn.Winrate:SetText(format("%d - %d (%.1f%%)", won, played - won, winrate))
            end
            UpdateRankOverlay(btn, rating, data.bracket)
        end
    end

    -- B. Arena1Button (Skirmish)
    local c = ns.GetMySkirmishData and ns.GetMySkirmishData()
    local has = c and (tonumber(c.rating) or 0) > 0 and (tonumber(c.played) or 0) > 0
    if not has and myGuid and ns.SkirmishDB then
        local rec = ns.SkirmishDB[myGuid]
        if rec and (tonumber(rec.rating) or 0) > 0 then c = rec; has = true end
    end
    local skirmishRating = has and (tonumber(c.rating) or 0) or 0
    local skirmishPlayed = has and (tonumber(c.played) or 0) or 0
    local skirmishWon = has and (tonumber(c.won) or 0) or 0
    local arenaBtn = HonorFrame.BonusFrame.Arena1Button
    if arenaBtn then
        if arenaBtn.Tier and arenaBtn.Tier.Icon then arenaBtn.Tier.Icon:SetTexture(ns.GetHonorTier(skirmishRating).icon) end
        if arenaBtn.CurrentRating then arenaBtn.CurrentRating:SetText(tostring(skirmishRating)) end
        if arenaBtn.Winrate then
            local winrate = skirmishPlayed > 0 and math.floor(100 * skirmishWon / skirmishPlayed) or 0
            arenaBtn.Winrate:SetText(format("%d - %d (%.1f%%)", skirmishWon, skirmishPlayed - skirmishWon, winrate))
        end
        UpdateRankOverlay(arenaBtn, skirmishRating, "SKIRMISH")
    end
end

function ns.UpdateHonorTierFrame()
    if not ns.IsHonorFrameReady() then return end
    local bestRating = ns.GetHonorBestRating()
    if PVPQueueFrame and PVPQueueFrame.HonorInset and PVPQueueFrame.HonorInset.CasualPanel then
        local tf = PVPQueueFrame.HonorInset.CasualPanel.Tier
        if tf then
            local bestTier = ns.GetHonorTier(bestRating)
            tf.Icon:SetTexture(bestTier.icon)
            tf.currentTierName = bestTier.name
            if bestTier.min < 2300 then
                local tierMap = {[0]=1, [1000]=2, [1200]=3, [1400]=4, [1600]=5, [1800]=6, [1950]=7, [2100]=8}
                local nextIdx = tierMap[bestTier.min] + 1
                local nt = ns.PvPTiers[nextIdx]
                if nt then
                    tf.NextTier:Show()
                    tf.NextTier.Icon:SetTexture(nt.icon)
                    tf.nextTierName = nt.name
                    tf.nextTierRating = nt.min
                else
                    tf.NextTier:Hide()
                end
            else
                tf.NextTier:Hide()
            end
        end
    end
end

-- ============================================================================
-- TOOLTIP CALLBACKS (глобальные — вызываются из XML)
-- ============================================================================
function _G.CustomButton_OnClick(self)
    ns.SelectHonorCustomButton(self.key)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
end

function _G.CustomButton_OnEnter(self)
    _G.PvP20RatingButton_OnEnter(self)
end

function _G.CustomButton_OnLeave(self)
    _G.PvP20RatingButton_OnLeave(self)
end

function _G.PvP20RatingButton_OnEnter(self)
    if self.HighlightTexture then self.HighlightTexture:Show() end
    if not PvP20RatingTooltip then return end
    if GameTooltip then GameTooltip:Hide() end

    local key = self.key
    local meta = ns.GetHonorButtonMeta(key)
    local s = ns.GetHonorButtonStats(key)
    local t = PvP20RatingTooltip
    local isShuffle = (key == "SoloShuffleButton")

    t.Title:SetText((meta and (meta.tooltipTitle or meta.sizeText)) or PVP_RANK_0_NAME)
    local tierName = ns.PvPTiers[1].name
    for _, tier in ipairs(ns.PvPTiers) do
        if s.rating >= tier.min and s.rating <= tier.max then tierName = tier.name; break end
    end
    t.Tier:SetText(tierName .. " (" .. s.rating .. ")")

    t.WeeklyLabel:SetText(ARENA_WEEKLY_STATS)
    t.WeeklyBest:SetText(PVP_BEST_RATING .. s.weeklyBest)
    t.WeeklyWon:SetText(isShuffle and (PVP_ROUNDS_WON .. s.weeklyWon) or (PVP_GAMES_WON .. s.weeklyWon))
    t.WeeklyPlayed:SetText(isShuffle and (PVP_ROUNDS_PLAYED .. s.weeklyPlayed) or (PVP_GAMES_PLAYED .. s.weeklyPlayed))

    t.SeasonLabel:SetText(ARENA_SEASON_STATS)
    t.SeasonBest:SetText(PVP_BEST_RATING .. s.seasonBest)
    t.SeasonWon:SetText(isShuffle and (PVP_ROUNDS_WON .. s.seasonWon) or (PVP_GAMES_WON .. s.seasonWon))
    t.SeasonPlayed:SetText(isShuffle and (PVP_ROUNDS_PLAYED .. s.seasonPlayed) or (PVP_GAMES_PLAYED .. s.seasonPlayed))

    t.ModeDescription:SetWidth(t.maximumWidth - 40)
    t.ModeDescription:SetText((meta and meta.tooltipBody) or "")
    t.ModeDescription:SetShown((meta and meta.tooltipBody) ~= nil)

    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", self, "TOPRIGHT", 0, 0)
    if t.Layout then t:Layout() end
    t:Show()
end

function _G.PvP20RatingButton_OnLeave(self)
    if self.HighlightTexture then self.HighlightTexture:Hide() end
    if PvP20RatingTooltip then PvP20RatingTooltip:Hide() end
end

function _G.TierFrame_OnLoad(self)
    self.Icon:SetTexture(2023043)
    self.currentTierName = PVP_RANK_0_NAME
end

function _G.TierFrame_OnEnter(self)
    if self.currentTierName then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip_SetTitle(GameTooltip, self.currentTierName)
        GameTooltip:Show()
    end
end

function _G.TierFrame_NextTier_OnEnter(self)
    local f = self:GetParent()
    if f.nextTierName then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local text = TOOLTIP_PVP_NEXT_RANK:format(f.nextTierName) .. " (" .. tostring(f.nextTierRating) .. ")"
        GameTooltip_SetTitle(GameTooltip, text)
        GameTooltip:Show()
    end
end