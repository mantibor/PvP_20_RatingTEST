local addonName, ns = ...

-- ============================================================================
-- 1. MESSAGE HANDLER REGISTRY (Event Bus для текстовых сообщений)
-- ============================================================================
local MESSAGE_HANDLERS = {}

function ns.RegisterMessageHandler(prefix, handler)
    if type(prefix) == "string" and #prefix == 2 and type(handler) == "function" then
        MESSAGE_HANDLERS[prefix] = handler
    end
end

function ns.GetRegisteredPrefixes()
    local out = {}
    for k in pairs(MESSAGE_HANDLERS) do out[#out + 1] = k end
    table.sort(out)
    return out
end

-- ============================================================================
-- 2. CACHE & HANDSHAKE HELPERS
-- ============================================================================
local SessionSentGUIDs = {}

function ns.ResetSessionSent()
    SessionSentGUIDs = {}
end

function ns.GetAllMatchTimestamps()
    local matchDB = ns.GetMatchDB()
    if not matchDB then return {} end
    local timestamps = {}
    for ts in pairs(matchDB) do
        if type(ts) == "number" then timestamps[#timestamps + 1] = ts end
    end
    table.sort(timestamps)
    return timestamps
end

function ns.GetWhitelistStats()
    local pd = ns.GetWhitelistDB()
    local count, latest = 0, 0
    for name, ts in pairs(pd) do
        count = count + 1
        if type(ts) == "number" and ts > latest then latest = ts end
    end
    return count, latest
end

-- ============================================================================
-- 3. CACHE BATCH FORMATION
-- ============================================================================
function ns.GetRandomCacheBatch()
    ns.ScanGroupForBlacklist()
    local allGuids, now = {}, time()
    for guid, rec in pairs(ns.SkirmishDB) do
        if type(guid) == "string" and type(rec) == "table" and not ns.IsBlacklisted(rec.name)
        and (tonumber(rec.rating) or 0) > 0 and ns.IsNew(rec.lastUpdate) and not SessionSentGUIDs[guid] then
            table.insert(allGuids, guid)
        end
    end
    if #allGuids == 0 then
        ns.ResetSessionSent()
        for guid, rec in pairs(ns.SkirmishDB) do
            if type(guid) == "string" and type(rec) == "table" and not ns.IsBlacklisted(rec.name)
            and (tonumber(rec.rating) or 0) > 0 and ns.IsNew(rec.lastUpdate) then
                table.insert(allGuids, guid)
            end
        end
    end
    if #allGuids == 0 then return nil end

    for i = #allGuids, 2, -1 do
        local j = math.random(i)
        allGuids[i], allGuids[j] = allGuids[j], allGuids[i]
    end

    local count = math.min(ns.MAX_RECORDS_PER_SEND or 19, #allGuids)
    local snapshot = {}
    for i = 1, count do
        local guid = allGuids[i]
        local rec = ns.SkirmishDB[guid]
        snapshot[guid] = {
            n = rec.name, r = rec.rating, b = rec.bestRating or rec.rating,
            p = rec.played or 0, w = rec.won or 0, c = rec.class, u = rec.lastUpdate or now
        }
        SessionSentGUIDs[guid] = true
    end
    return "CR" .. ns.EncodeForSend({ v = ns.VERSION, s = ns.CompactSnapshot(snapshot, ns.SeasonBase()) })
end

function ns.BuildFullCacheSnapshot()
    ns.ScanGroupForBlacklist()
    local now, snapshot = time(), {}
    for guid, rec in pairs(ns.SkirmishDB) do
        if type(guid) == "string" and type(rec) == "table" and not ns.IsBlacklisted(rec.name)
        and (tonumber(rec.rating) or 0) > 0 and ns.IsNew(rec.lastUpdate) then
            snapshot[guid] = {
                n = rec.name, r = rec.rating, b = rec.bestRating or rec.rating,
                p = rec.played or 0, w = rec.won or 0, c = rec.class, u = rec.lastUpdate or now
            }
        end
    end
    return "CS" .. ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, s = ns.CompactSnapshot(snapshot, ns.SeasonBase()) })
end

-- ============================================================================
-- 4. HANDSHAKE PAYLOAD FORMATION
-- ============================================================================
local function BuildHandshakePayload()
    local timestamps = ns.GetAllMatchTimestamps()
    local matchCount = #timestamps
    local matchLastTs = matchCount > 0 and timestamps[matchCount] or nil
    local pdCount = ns.GetWhitelistStats()
    if matchCount == 0 and pdCount == 0 then return nil end

    return "ML" .. ns.EncodeForSend({
        v = ns.PROTOCOL_VERSION,
        mth = matchCount > 0 and { c = matchCount, l = matchLastTs - ns.SeasonBase() } or nil,
        pdh = pdCount > 0 and { c = pdCount } or nil
    })
end

function ns.SendHandshake(channel, target)
    local payload = BuildHandshakePayload()
    if payload then ns.SendAddonMessage(channel, target, payload, "BULK") end
end

function ns.BroadcastHandshake()
    local payload = BuildHandshakePayload()
    if payload then ns.SendInstance(payload) end
end

-- ============================================================================
-- 5. WHITELIST MERGE
-- ============================================================================
function ns.MergeWhitelist(list)
    if type(list) ~= "table" then return end
    local localPD, now = ns.GetWhitelistDB(), GetServerTime()
    for name, ts in pairs(list) do
        if type(name) == "string" and type(ts) == "number" and now - ts <= ns.MAX_CACHE_AGE
        and not ns.IsBlacklisted(name) then
            if not localPD[name] or ts > localPD[name] then localPD[name] = ts end
        end
    end
end

-- ============================================================================
-- 6. INCOMING MESSAGE HANDLERS (приватные)
-- ============================================================================
local function HandleCacheQuery(sender, data, distribution)
    local base = ns.SeasonBase()

    if data.req then
        local batch = ns.GetRandomCacheBatch()
        if distribution == "PARTY" or distribution == "RAID" or distribution == "INSTANCE_CHAT" then
            if batch then ns.SendGroup(batch) end
            ns.BroadcastHandshake()
        else
            if batch then ns.SendWhisper(batch, sender) end
            ns.SendHandshake("WHISPER", sender)
        end
        return
    end

    if data.pdr then
        local pd = ns.GetWhitelistDB()
        if next(pd) then
            local wlPayload = ns.PackWhitelist(pd)
            if wlPayload then ns.SendWhisper(wlPayload, sender) end
        end
        return
    end

    if data.mtr then
        local timestamps = ns.GetAllMatchTimestamps()
        if #timestamps > 0 then
            local diffs = {}
            for i, ts in ipairs(timestamps) do diffs[i] = ts - base end
            local p = ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, mt = diffs })
            if p then ns.SendWhisper("ML" .. p, sender) end
        end
        return
    end

    if type(data.mr) == "table" then
        local matchDB = ns.GetMatchDB()
        if matchDB then
            local matches = {}
            for _, d in ipairs(data.mr) do
                local ts = base + d
                local raw = matchDB[ts]
                if raw then
                    matches[tostring(d)] = (type(raw) == "string") and raw or (ns.CanCompress() and ns.EncodeMatch(raw) or raw)
                end
            end
            if next(matches) then
                local resp = ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, md = matches })
                if resp then ns.SendWhisper("MR" .. resp, sender) end
            end
        end
        return
    end
end

local function HandleMatchesList(sender, data)
    local base = ns.SeasonBase()

    if type(data.mt) == "table" then
        local matchDB = ns.GetMatchDB()
        if matchDB then
            local missing = {}
            for _, d in ipairs(data.mt) do
                if not matchDB[base + d] then missing[#missing + 1] = d end
            end
            if #missing > 0 then
                local req = ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, mr = missing })
                if req then ns.SendWhisper("MQ" .. req, sender) end
            end
        end
        return
    end

    if type(data.mth) == "table" then
        local remoteCount = data.mth.c
        local remoteLastTs = base + (tonumber(data.mth.l) or 0)
        local myTs = ns.GetAllMatchTimestamps()
        if #myTs < remoteCount or (myTs[#myTs] or 0) < remoteLastTs then
            local reqPayload = ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, mtr = true })
            if reqPayload then ns.SendWhisper("CQ" .. reqPayload, sender) end
        end
        return
    end

    if type(data.pdh) == "table" then
        if ns.GetWhitelistStats() < (tonumber(data.pdh.c) or 0) then
            local reqPayload = ns.EncodeForSend({ v = ns.PROTOCOL_VERSION, pdr = true })
            if reqPayload then ns.SendWhisper("CQ" .. reqPayload, sender) end
        end
        return
    end
end

local function HandleMatchesResponse(data)
    if type(data.md) ~= "table" then return end
    local matchDB = ns.GetMatchDB()
    if not matchDB then return end

    local base = ns.SeasonBase()
    local added = 0
    for dStr, d in pairs(data.md) do
        local ts = tonumber(dStr) and base + tonumber(dStr)
        if ts and not matchDB[ts] then
            matchDB[ts] = d
            added = added + 1
        end
    end
    if added > 0 and ns.Leaderboard_Update then ns.Leaderboard_Update() end
end

-- ============================================================================
-- 7. MAIN DISPATCH ENTRY POINT
-- ============================================================================
function ns.DispatchMessage(sender, payload, distribution)
    if not payload or #payload < 2 then return end

    local myName = ns.FormatNameRealm(UnitName("player"))
    local normalizedSender = ns.FormatNameRealm(sender)
    local isSelf = (normalizedSender == myName)

    if ns.MarkHeard then ns.MarkHeard(sender) end

    local key = payload:sub(1, 2)

    if ns.IsWargamePaused and ns.IsWargamePaused() and key ~= "QL" 
       and not (ns.IsInRoster and ns.IsInRoster(normalizedSender)) then
        return
    end

    -- 1. Whitelist (бинарный WL)
    if key == "WL" then
        ns.MergeWhitelist(ns.UnpackWhitelist(payload))
        return
    end

    -- 2. Текстовые сообщения очереди/варгеймов → модули
    if ns.IsQueuePayload(payload) then
        local unpacked = ns.UnpackQueueKeys(payload)
        local handler = MESSAGE_HANDLERS[key]
        if handler then
            handler(normalizedSender, unpacked, distribution, isSelf)
        end
        return
    end

    -- 3. AceSerializer: кэш и матчи
    local data = ns.DecodePayload(payload:sub(3))
    if not data or data.v ~= ns.PROTOCOL_VERSION then return end

    if key == "CQ" then
        HandleCacheQuery(normalizedSender, data, distribution)
    elseif key == "CS" or key == "CR" then
        if type(data.s) == "table" then
            ns.MergeSnapshot(ns.ExpandSnapshot(data.s, ns.SeasonBase()))
        end
    elseif key == "ML" then
        HandleMatchesList(normalizedSender, data)
    elseif key == "MR" then
        HandleMatchesResponse(data)
    end
end