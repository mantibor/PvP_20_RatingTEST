local addonName, ns = ...

-- ============================================================================
-- MAIN SETUP
-- ============================================================================
local function SetupBonusFrame()
    if not ns.IsHonorFrameReady() or HonorFrame.BonusFrame.setupDone then return end

    ns.SetupHonorAllButtons()
    ns.CreateHonorTierFrame()
    ns.UpdateHonorTierFrame()
    ns.UpdateHonorQueueButtonsStats()
    ns.SetHonorCustomPoints()
    ns.SetupHonorFakeQueueButton()

    local bf = HonorFrame.BonusFrame
    local tooltipButtons = { "RandomBGButton", "Arena1Button", "SoloShuffleButton", "Arena5v5Button" }
    for _, key in ipairs(tooltipButtons) do
        local btn = bf[key]
        if btn then
            btn.key = key
            btn:HookScript("OnEnter", function(b)
                if GameTooltip then GameTooltip:Hide() end
                _G.PvP20RatingButton_OnEnter(b)
            end)
            btn:HookScript("OnLeave", _G.PvP20RatingButton_OnLeave)
        end
    end

    HonorFrame:HookScript("OnShow", function()
        ns.EnsureWeeklyFresh()
        ns.UpdateHonorQueueButtonsStats()
        ns.UpdateHonorTierFrame()
        if HonorFrame:IsShown() and CanInspect("player") and not (InspectFrame and InspectFrame:IsShown()) then
            NotifyInspect("player")
        end
    end)
    HonorFrame.BonusFrame.setupDone = true
end

-- ============================================================================
-- EVENT FRAME
-- ============================================================================
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("INSPECT_READY")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            ns.InitWeeklyDB()
        elseif arg1 == "Blizzard_PVPUI" then
            SetupBonusFrame()
        end
    elseif event == "INSPECT_READY" and arg1 == UnitGUID("player") then
        ns.UpdateHonorQueueButtonsStats()
        ns.UpdateHonorTierFrame()
        if GetInspectArenaData then
            local r, _, _, wp, ww = GetInspectArenaData(5)
            if (tonumber(r) or 0) > 0 then
                ns.RecordWeeklyArenaRating(r, wp, ww)
            end
        end
    end
end)

-- ============================================================================
-- EXPORTS
-- ============================================================================
ns.MainUI = {
    SelectCustomButton = ns.SelectHonorCustomButton,
    UpdateQueueButtonsStats = ns.UpdateHonorQueueButtonsStats,
    RecordWeeklyArenaRating = ns.RecordWeeklyArenaRating,
}