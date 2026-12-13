local addonName, ns = ...

-- ============================================================================
-- COLUMN CONSTANTS
-- ============================================================================
local NEW_RATING_KEY    = "pvp20rNewRating"
local CHANGE_RATING_KEY = "pvp20rRatingChange"
local RATING_KEY        = "pvp20rRating"
local ROUNDS_KEY        = "pvp20rRoundsWon"

local function GetRoundsLabel()
    return GetLocale() == "ruRU" and "Раундов\nвыиграно" or "Rounds\nWon"
end

-- ============================================================================
-- TABLE BUILDER MANIPULATION
-- ============================================================================
local function BuilderHasColumn(tableBuilder, targetKey)
    local columns = tableBuilder.GetColumns and tableBuilder:GetColumns() or tableBuilder.columns
    if type(columns) ~= "table" then return false end
    for _, column in ipairs(columns) do
        if column.dataProviderKey == targetKey then return true end
    end
    return false
end

local function StripColumnByKey(tableBuilder, targetKey)
    local columns = tableBuilder.GetColumns and tableBuilder:GetColumns() or tableBuilder.columns
    if type(columns) ~= "table" then return end
    local pool = tableBuilder.GetHeaderPoolCollection and tableBuilder:GetHeaderPoolCollection()

    for i = #columns, 1, -1 do
        local column = columns[i]
        if column.dataProviderKey == targetKey then
            if column.Reset then column:Reset() end
            local header = column.GetHeaderFrame and column:GetHeaderFrame()
            local released = false
            if header and pool and pool.Release then released = pool:Release(header) end
            if header and not released and header.Hide then header:Hide() end
            table.remove(columns, i)
        end
    end
end

-- ============================================================================
-- HOOKS SETUP
-- ============================================================================
function ns.SetupScoreboardTableHooks()
    local hooks = ns.GetScoreboardHooks()

    -- 1) ConstructPVPMatchTable — добавляем наши колонки
    if not hooks.table and _G.ConstructPVPMatchTable then
        hooks.table = true
        hooksecurefunc("ConstructPVPMatchTable", function(tableBuilder, useAlternateColor)
            if not ns.GetMatchType() then return end

            ns._pendingTableBuilder = tableBuilder
            C_Timer.After(0, function()
                local tb = ns._pendingTableBuilder
                if not tb then return end
                ns._pendingTableBuilder = nil
                if not ns.GetMatchType() then return end

                ns.RecomputeScoreboardRatings()

                local kind = ns.GetMatchType()
                local textPadding = 15

                -- Для SKIRMISH и ARENA_5V5 стандартная колонка "Раунды" не нужна
                if kind == "SKIRMISH" or kind == "ARENA_5V5" then
                    StripColumnByKey(tb, "roundsWon")
                end

                -- Для SOLO_SHUFFLE добавляем колонку "Раунды выиграно", если её нет
                if kind == "SOLO_SHUFFLE" and not BuilderHasColumn(tb, ROUNDS_KEY) then
                    local col = tb:AddColumn()
                    col:ConstructHeader("BUTTON", "PVPHeaderStringTemplate", GetRoundsLabel(), "CENTER", ROUNDS_KEY)
                    col:ConstrainToHeader(textPadding)
                    col:ConstructCells("FRAME", "PVPCellStringTemplate", ROUNDS_KEY, useAlternateColor)
                end

                local matchComplete = C_PvP.IsMatchComplete()
                if matchComplete then
                    local colNew = tb:AddColumn()
                    colNew:ConstructHeader("BUTTON", "PVPHeaderStringTemplate", BATTLEGROUND_NEW_RATING, "CENTER", NEW_RATING_KEY)
                    colNew:ConstrainToHeader(textPadding)
                    colNew:ConstructCells("FRAME", "PVPCellStringTemplate", NEW_RATING_KEY, useAlternateColor)

                    local colChange = tb:AddColumn()
                    colChange:ConstructHeader("BUTTON", "PVPHeaderStringTemplate", SCORE_RATING_CHANGE, "CENTER", CHANGE_RATING_KEY)
                    colChange:ConstrainToHeader(textPadding)
                    colChange:ConstructCells("FRAME", "PVPCellStringTemplate", CHANGE_RATING_KEY, useAlternateColor)
                else
                    local col = tb:AddColumn()
                    col:ConstructHeader("BUTTON", "PVPHeaderStringTemplate", BATTLEGROUND_RATING, "CENTER", RATING_KEY)
                    col:ConstrainToHeader(textPadding)
                    col:ConstructCells("FRAME", "PVPCellStringTemplate", RATING_KEY, useAlternateColor)
                end

                tb:Arrange()
            end)
        end)
    end

    -- 2) Cell Populate — заполняем ячейки НАШИМИ данными по GUID
    if not hooks.cell and PVPCellStringMixin and PVPCellStringMixin.Populate then
        hooks.cell = true
        hooksecurefunc(PVPCellStringMixin, "Populate", function(self, rowData, dataIndex)
            local key = self.dataProviderKey

            if key == NEW_RATING_KEY or key == CHANGE_RATING_KEY or key == RATING_KEY then
                local guid = ns.SafeGuid(rowData and rowData.guid)
                local info = guid and ns._matchRatings[guid]

                if not info or not info.hasData then
                    if self.text then self.text:SetText("0") end
                elseif key == CHANGE_RATING_KEY then
                    local ch = info.change or 0
                    if self.text then self.text:SetText((ch > 0 and ("+" .. ch)) or tostring(ch)) end
                elseif key == RATING_KEY then
                    if self.text then self.text:SetText(tostring(info.old or info.new or "")) end
                else
                    if self.text then self.text:SetText(tostring(info.new or "")) end
                end

            elseif key == ROUNDS_KEY then
                local guid = ns.SafeGuid(rowData and rowData.guid)
                local roundsWon = 0

                if guid and ns.LastShuffleRounds and ns.LastShuffleRounds[guid] then
                    roundsWon = ns.LastShuffleRounds[guid]
                elseif roundsWon == 0 and rowData and type(rowData.stats) == "table" then
                    for _, stat in ipairs(rowData.stats) do
                        if stat.pvpStatID == 1032 then
                            roundsWon = stat.pvpStatValue or 0
                            break
                        end
                    end
                end

                if self.text then self.text:SetText(tostring(roundsWon)) end
            end
        end)
    end
end