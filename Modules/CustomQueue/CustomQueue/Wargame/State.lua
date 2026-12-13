local addonName, ns = ...

-- ============================================================================
-- INTERNAL STATE
-- ============================================================================
local state = {
    paused = false,
    roster = nil,
    accepted = {},
    declined = {},
    assignedRole = nil,
    pendingRequest = nil,
    opponentReady = false,
    expectedFrom = nil,
    autoAcceptUntil = 0,
    teamLeader = nil,
    autoInviteUntil = 0,
    setupSent = {},
    lastSetupNotice = {},
    earlyReady = {},
    lastSetupMessage = nil,
    lastSetupAt = 0,
    specSwap = nil,
    specPortButton = nil,
    customButton = nil,
    ourPort = nil,
    readyTimeoutFn = nil,
    resultTimer = nil,
}

-- ============================================================================
-- STATE MANAGEMENT EXPORTS
-- ============================================================================
function ns.IsWargamePaused() return state.paused end
function ns.SetWargamePaused(val) state.paused = val end

function ns.GetWargameRoster() return state.roster end
function ns.SetWargameRoster(roster) state.roster = roster end

function ns.GetWargameAssignedRole() return state.assignedRole end
function ns.SetWargameAssignedRole(role) state.assignedRole = role end

function ns.GetWargameEarlyReady() return state.earlyReady end
function ns.ClearWargameEarlyReady() state.earlyReady = {} end

function ns.GetWargameSetupMeta() return state.lastSetupMessage, state.lastSetupAt end
function ns.SetWargameSetupMeta(msg, time) state.lastSetupMessage, state.lastSetupAt = msg, time end

function ns.GetWargameSentTime(queueKey) return state.setupSent[queueKey] end
function ns.SetWargameSentTime(queueKey, time) state.setupSent[queueKey] = time end

function ns.GetWargameNoticeTime(key) return state.lastSetupNotice[key] end
function ns.SetWargameNoticeTime(key, time) state.lastSetupNotice[key] = time end

function ns.GetWargamePendingRequest() return state.pendingRequest end
function ns.SetWargamePendingRequest(req) state.pendingRequest = req end

function ns.IsWargameOpponentReady() return state.opponentReady end
function ns.SetWargameOpponentReady(val) state.opponentReady = val end

function ns.GetWargameAutoAcceptData() return state.expectedFrom, state.autoAcceptUntil end
function ns.SetWargameAutoAcceptData(from, untilTime) state.expectedFrom, state.autoAcceptUntil = from, untilTime end

function ns.GetWargameInviteData() return state.teamLeader, state.autoInviteUntil end
function ns.SetWargameInviteData(leader, untilTime) state.teamLeader, state.autoInviteUntil = leader, untilTime end

function ns.GetWargameTimers() return state.resultTimer, state.readyTimeoutFn end
function ns.SetWargameResultTimer(timer) state.resultTimer = timer end

function ns.GetWargameSpecSwap() return state.specSwap end
function ns.SetWargameSpecSwap(swap) state.specSwap = swap end

function ns.GetWargamePortButton() return state.specPortButton end
function ns.SetWargamePortButton(btn) state.specPortButton = btn end

function ns.GetWargameCustomButton() return state.customButton end
function ns.SetWargameCustomButton(btn) state.customButton = btn end

function ns.GetWargameOurPort() return state.ourPort end
function ns.SetWargameOurPort(port) state.ourPort = port end

function ns.GetWargameAccepted() return state.accepted end
function ns.ClearWargameAccepted() state.accepted = {} end

function ns.GetWargameDeclined() return state.declined end
function ns.ClearWargameDeclined() state.declined = {} end

function ns.IsInRoster(nameRealm)
    return state.roster and state.roster.set and state.roster.set[nameRealm] == true
end

-- ============================================================================
-- RESET LOGIC
-- ============================================================================
local function ResetWargameRequest()
    state.expectedFrom, state.autoAcceptUntil = nil, 0
    state.pendingRequest, state.opponentReady = nil, false
end

function ns.ResetWargameState()
    state.paused, state.roster, state.assignedRole = false, nil, nil
    state.accepted, state.declined = {}, {}
    ResetWargameRequest()
    if state.resultTimer then state.resultTimer:Cancel(); state.resultTimer = nil end
    if state.specPortButton then state.specPortButton:Hide() end
    if state.customButton then state.customButton:Hide() end
    if PVPReadyDialog then
        if PVPReadyDialog.enterButton then PVPReadyDialog.enterButton:Show() end
        if PVPReadyDialog.EnterBattleButton then PVPReadyDialog.EnterBattleButton:Show() end
    end
    if QueueStatusFrame and QueueStatusFrame.Update then QueueStatusFrame:Update() end
end

function ns.GetWargameDebugState()
    return {
        readyPause = state.paused, roster = state.roster, accepted = state.accepted,
        pending = state.pendingRequest, opponentGroupReady = state.opponentReady,
        expectedFrom = state.expectedFrom, acceptLeft = state.autoAcceptUntil - GetTime(),
        myTeamLeader = state.teamLeader,
    }
end