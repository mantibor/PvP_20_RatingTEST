local addonName, ns = ...

-- ============================================================================
-- WEEKLY DB & ACE3 INTEGRATION
-- ============================================================================
local AceDB = LibStub and LibStub("AceDB-3.0", true)

function ns.EnsureWeeklyFresh()
    if not (ns.db and ns.db.char) then return end
    local w = ns.db.char.weekly
    local now = GetServerTime()
    local savedReset = tonumber(w.resetTime) or 0
    if savedReset > 0 and now < savedReset then return w end

    local nextReset = ns.GetResetTime()
    w.resetTime = nextReset
    w.bestRating = 0
    w.lastDate = 0
    w.weeklyPlayed = 0
    w.weeklyWon = 0
    return w
end

function ns.RecordWeeklyArenaRating(rating, played, won)
    local w = ns.EnsureWeeklyFresh()
    if not w or (tonumber(played) or 0) <= 0 then return end
    w.weeklyPlayed = played
    w.weeklyWon = math.min(won, played)
    rating = tonumber(rating) or 0
    if rating > 0 and rating > (tonumber(w.bestRating) or 0) then
        w.bestRating = rating
        w.lastDate = GetServerTime()
    end
end

function ns.GetWeeklyArenaStats()
    local w = ns.EnsureWeeklyFresh()
    if not w then return 0, 0, 0 end
    local weeklyPlayed = tonumber(w.weeklyPlayed) or 0
    local weeklyWon = tonumber(w.weeklyWon) or 0
    local weeklyBest = tonumber(w.bestRating) or 0

    if ns.GetMySkirmishData then
        local skirmishData = ns.GetMySkirmishData()
        if skirmishData and (skirmishData.played or 0) > 0 then
            local seasonBest = skirmishData.bestRating or skirmishData.rating or 0
            if weeklyBest > seasonBest then
                w.bestRating = seasonBest
                weeklyBest = seasonBest
            end
        end
    end
    return weeklyPlayed, weeklyWon, weeklyBest
end

function ns.InitWeeklyDB()
    if AceDB and not ns.db then
        ns.db = AceDB:New("PVP20RCharDB", {
            char = { weekly = { resetTime = 0, bestRating = 0, lastDate = 0, weeklyPlayed = 0, weeklyWon = 0 } }
        }, true)
    end
    if ns.db then ns.EnsureWeeklyFresh() end
end

-- ============================================================================
-- ARCHIVE MATCH STATISTICS
-- ============================================================================
local function GetArchivedMatchResult(data, guid)
    local w = data.winner
    if w ~= 0 and w ~= 1 then return nil end
    if type(data.scores) == "table" then
        for _, s in pairs(data.scores) do
            if s and s.guid == guid and s.faction then
                return (s.faction == w) and "win" or "loss"
            end
        end
    end
end

function ns.GetArchiveTotals()
    local keys = ns.GetArchivedMatchKeys and ns.GetArchivedMatchKeys()
    if not keys then return nil end
    local myGuid = UnitGUID("player")
    local totals = {
        RandomBGButton = { wins = 0, losses = 0 },
        SoloShuffleButton = { wins = 0, losses = 0 },
        Arena5v5Button = { wins = 0, losses = 0 }
    }
    local typeToBtn = {
        random_bg = "RandomBGButton",
        solo_shuffle = "SoloShuffleButton",
        arena_5v5 = "Arena5v5Button"
    }

    for _, ts in ipairs(keys) do
        local data = ns.GetArchivedMatch(ts)
        local btnKey = data and typeToBtn[data.matchType]
        if btnKey then
            local w, l = 0, 0
            if data.matchType == "solo_shuffle" then
                local rw, rl = ns.GetShuffleRoundsForGuid and ns.GetShuffleRoundsForGuid(data, myGuid)
                if rw then w, l = rw, rl
                else
                    local r = GetArchivedMatchResult(data, myGuid)
                    if r == "win" then w = 1 elseif r == "loss" then l = 1 end
                end
            else
                local r = GetArchivedMatchResult(data, myGuid)
                if r == "win" then w = 1 elseif r == "loss" then l = 1 end
            end
            totals[btnKey].wins = totals[btnKey].wins + w
            totals[btnKey].losses = totals[btnKey].losses + l
        end
    end
    return totals
end

function ns.AggregateArchiveForTypes(typeSet)
    local season = { played = 0, won = 0 }
    local weekly = { played = 0, won = 0 }
    local keys = ns.GetArchivedMatchKeys and ns.GetArchivedMatchKeys()
    if not keys then return season, weekly end

    local myGuid = UnitGUID("player")
    local nextReset = ns.GetResetTime()
    local weekStart = nextReset - 604800

    for _, ts in ipairs(keys) do
        local data = ns.GetArchivedMatch(ts)
        if data and typeSet[data.matchType] then
            local p, w = 0, 0
            if data.matchType == "solo_shuffle" then
                local rw, rl, total = ns.GetShuffleRoundsForGuid and ns.GetShuffleRoundsForGuid(data, myGuid)
                if rw then p, w = rw + rl, rw
                else
                    local r = GetArchivedMatchResult(data, myGuid)
                    if r == "win" then p, w = 1, 1 elseif r == "loss" then p = 1 end
                end
            else
                local r = GetArchivedMatchResult(data, myGuid)
                if r == "win" then p, w = 1, 1 elseif r == "loss" then p = 1 end
            end
            season.played = season.played + p
            season.won = season.won + w
            if ts >= weekStart then
                weekly.played = weekly.played + p
                weekly.won = weekly.won + w
            end
        end
    end
    return season, weekly
end

-- ============================================================================
-- GLOBAL BEST RATING & BUTTON STATS
-- ============================================================================
function ns.GetHonorBestRating()
    local maxRating = 0
    local skirmishData = ns.GetMySkirmishData and ns.GetMySkirmishData()
    if skirmishData then
        local sBest = tonumber(skirmishData.bestRating or skirmishData.rating) or 0
        if sBest > maxRating then maxRating = sBest end
    else
        local guid = UnitGUID("player")
        if guid and ns.SkirmishDB then
            local rec = ns.SkirmishDB[guid]
            if rec then
                local sBest = tonumber(rec.bestRating or rec.rating) or 0
                if sBest > maxRating then maxRating = sBest end
            end
        end
    end

    if ns.GetArchiveStatsForGuid then
        local stats = ns.GetArchiveStatsForGuid(UnitGUID("player"))
        if stats then
            local buckets = { stats.randomBG, stats.soloShuffle, stats.wargame }
            for _, bucket in ipairs(buckets) do
                if bucket then
                    local bBest = tonumber(bucket.bestRating or bucket.rating) or 0
                    if bBest > maxRating then maxRating = bBest end
                end
            end
        end
    end
    return maxRating
end

function ns.GetHonorButtonStats(key)
    if key == "Arena1Button" then
        local c = ns.GetMySkirmishData and ns.GetMySkirmishData()
        local has = c and (tonumber(c.rating) or 0) > 0 and (tonumber(c.played) or 0) > 0
        if not has then
            local guid = UnitGUID("player")
            if guid and ns.SkirmishDB then
                local rec = ns.SkirmishDB[guid]
                if rec and (tonumber(rec.rating) or 0) > 0 then
                    c = {
                        rating = tonumber(rec.rating) or 0,
                        played = tonumber(rec.played) or 0,
                        won = tonumber(rec.won) or 0,
                        bestRating = tonumber(rec.bestRating) or 0,
                    }
                    has = true
                end
            end
        end
        local wp, ww, wb = ns.GetWeeklyArenaStats()
        return {
            rating = has and (c.rating or 0) or 0,
            seasonBest = has and (c.bestRating or c.rating) or 0,
            seasonWon = has and c.won or 0,
            seasonPlayed = has and c.played or 0,
            weeklyBest = wb, weeklyWon = ww, weeklyPlayed = wp,
        }
    end

    local typeSet = ns.GetHonorButtonMatchTypes()[key]
    local season, weekly = { played = 0, won = 0 }, { played = 0, won = 0 }
    if typeSet then season, weekly = ns.AggregateArchiveForTypes(typeSet) end

    local rating, seasonBest, weeklyBest = 0, 0, 0
    if ns.GetArchiveStatsForGuid then
        local stats = ns.GetArchiveStatsForGuid(UnitGUID("player"))
        if stats then
            local bucket
            if key == "RandomBGButton" then bucket = stats.randomBG
            elseif key == "SoloShuffleButton" then bucket = stats.soloShuffle
            elseif key == "Arena5v5Button" then bucket = stats.wargame end
            if bucket then
                rating = bucket.rating or 0
                seasonBest = bucket.bestRating or rating
                weeklyBest = bucket.weeklyBestRating or rating
            end
        end
    end
    return {
        rating = rating, seasonBest = seasonBest,
        seasonWon = season.won, seasonPlayed = season.played,
        weeklyBest = weeklyBest, weeklyWon = weekly.won, weeklyPlayed = weekly.played,
    }
end