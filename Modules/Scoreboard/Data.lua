local addonName, ns = ...

-- ============================================================================
-- CACHED RATING HELPER
-- ============================================================================
local function CachedRating(guid)
    guid = ns.SafeGuid(guid)
    if not guid then return 0, false end
    local rec = ns.SkirmishDB and ns.SkirmishDB[guid]
    if rec and rec.rating ~= nil then
        return tonumber(rec.rating) or 0, true
    end
    return 0, false
end

-- ============================================================================
-- BG / 5V5 RATING LOGIC
-- ============================================================================
local function ComputeBGRatings(playerData, myFaction, matchComplete, realAllyAvgPost, realEnemyAvgPost)
    local allySumOld, allyNOld = 0, 0
    local enemySumOld, enemyNOld = 0, 0

    for _, data in ipairs(playerData) do
        if data.guid then
            local entry
            if matchComplete then
                local enemyAvg = (data.faction == myFaction) and realEnemyAvgPost or realAllyAvgPost
                local calcDelta = ns.CalculateBGRatingDelta and ns.CalculateBGRatingDelta(data.postRating, enemyAvg, data.won) or 0
                local oldRating = data.postRating - calcDelta
                if oldRating < 0 then oldRating = 0; calcDelta = data.postRating end
                entry = { new = data.postRating, change = calcDelta, old = oldRating, hasData = true }
            else
                entry = { new = data.postRating, change = 0, old = data.postRating, hasData = data.postRating > 0 }
            end

            ns._matchRatings[data.guid] = entry

            local avgVal = matchComplete and entry.old or entry.new
            if entry.hasData then
                if data.faction == myFaction then
                    allySumOld = allySumOld + avgVal
                    allyNOld = allyNOld + 1
                else
                    enemySumOld = enemySumOld + avgVal
                    enemyNOld = enemyNOld + 1
                end
            end
        end
    end

    return allySumOld, allyNOld, enemySumOld, enemyNOld
end

-- ============================================================================
-- SKIRMISH / SOLO SHUFFLE RATING LOGIC
-- ============================================================================
local function ComputeSkirmishRatings(playerData, myFaction)
    local allySum, allyN = 0, 0
    local enemySum, enemyN = 0, 0
    for _, data in ipairs(playerData) do
        local r, hasR = CachedRating(data.guid)
        if hasR then
            if data.faction == myFaction then
                allySum = allySum + r
                allyN = allyN + 1
            else
                enemySum = enemySum + r
                enemyN = enemyN + 1
            end
        end
    end

    local realAllyAvg = allyN > 0 and math.floor(allySum / allyN + 0.5) or 0
    local realEnemyAvg = enemyN > 0 and math.floor(enemySum / enemyN + 0.5) or 0
    local BASELINE = 1500
    local function EffectiveAvg(avg, count) return count > 0 and avg or BASELINE end
    local effAllyAvg = EffectiveAvg(realAllyAvg, allyN)
    local effEnemyAvg = EffectiveAvg(realEnemyAvg, enemyN)

    for _, data in ipairs(playerData) do
        if data.guid then
            local isAlly = (data.faction == myFaction)
            local old, has = CachedRating(data.guid)
            local newRating = ns.ComputeNewRatingSkirmish(old, has, data.won, isAlly and effEnemyAvg or effAllyAvg, isAlly and effAllyAvg or effEnemyAvg)
            local change = has and (newRating - old) or 0

            ns._matchRatings[data.guid] = {
                new = has and newRating or 0,
                change = change,
                old = has and old or 0,
                hasData = has,
            }
        end
    end

    return realAllyAvg, realEnemyAvg
end

-- ============================================================================
-- MAIN RECOMPUTE ENGINE
-- ============================================================================
function ns.RecomputeScoreboardRatings()
    wipe(ns._matchRatings)
    ns.lastMatchApprox = nil

    local kind = ns.GetMatchType()
    if not kind then return end

    local total = GetNumBattlefieldScores() or 0
    if total == 0 then return end

    local myGuid = UnitGUID("player")
    local myFaction = 0
    local winnerFaction = GetBattlefieldWinner()
    if winnerFaction ~= 0 and winnerFaction ~= 1 then winnerFaction = nil end

    local matchComplete = C_PvP.IsMatchComplete()

    -- 1. Первый проход: сбор данных и определение своей фракции
    local playerData = {}
    local allySumPost, allyN = 0, 0
    local enemySumPost, enemyN = 0, 0

    for i = 1, total do
        local ok, score = pcall(C_PvP.GetScoreInfo, i)
        if ok and score then
            local guid = ns.SafeGuid(score.guid)
            local postRating = 0

            if kind == "RANDOM_BG" or kind == "ARENA_5V5" then
                local archiveKey = (kind == "ARENA_5V5") and "wargame" or "randomBG"
                if ns.GetArchiveStatsForGuid then
                    local stats = ns.GetArchiveStatsForGuid(guid)
                    if stats and stats[archiveKey] then postRating = stats[archiveKey].rating or 0 end
                end
            else
                -- SKIRMISH и SOLO_SHUFFLE идут через кэш стычек
                postRating = CachedRating(guid)
            end

            if guid == myGuid then myFaction = score.faction end

            playerData[i] = {
                guid = guid,
                faction = score.faction,
                postRating = postRating,
                won = winnerFaction ~= nil and score.faction == winnerFaction,
            }

            if score.faction == myFaction then
                allySumPost = allySumPost + postRating
                allyN = allyN + 1
            else
                enemySumPost = enemySumPost + postRating
                enemyN = enemyN + 1
            end
        end
    end

    if myFaction == 0 then return end

    local realAllyAvgPost = allyN > 0 and math.floor(allySumPost / allyN + 0.5) or 0
    local realEnemyAvgPost = enemyN > 0 and math.floor(enemySumPost / enemyN + 0.5) or 0

    -- 2. Второй проход: расчёт дельт и сохранение по GUID
    local allyAvg, enemyAvg

    if kind == "RANDOM_BG" or kind == "ARENA_5V5" then
        local allySumOld, allyNOld, enemySumOld, enemyNOld = ComputeBGRatings(
            playerData, myFaction, matchComplete, realAllyAvgPost, realEnemyAvgPost
        )
        allyAvg = allyNOld > 0 and math.floor(allySumOld / allyNOld + 0.5) or 0
        enemyAvg = enemyNOld > 0 and math.floor(enemySumOld / enemyNOld + 0.5) or 0
    else
        -- SKIRMISH и SOLO_SHUFFLE используют одну и ту же логику
        allyAvg, enemyAvg = ComputeSkirmishRatings(playerData, myFaction)
    end

    -- 3. Формирование итоговых данных для UI
    local mine = myGuid and ns._matchRatings[myGuid]
    if mine and mine.hasData then
        ns.lastMatchApprox = {
            approxRating = mine.new,
            ratingChange = mine.change,
            oldRating = mine.old,
            realAllyAvg = allyAvg,
            realEnemyAvg = enemyAvg,
        }
    end
end

function ns.GetScoreboardLastApprox() return ns.lastMatchApprox end