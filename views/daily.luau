--!nonstrict
-- Tab 2: Today's Focus (pinned Kanban cards), Recurring Daily Habits,
-- 20-week GitHub Consistency Heatmap (All / Tasks / Dailies), and clickable Day Inspector.

local Model = require("../lib/model.luau")
local Heatmap = require("../lib/heatmap.luau")

local Daily = {}

local LEFT_COL_WIDTH = 365
local HEATMAP_WEEKS = 30
local CELL_SIZE = 12
local CELL_GAP = 2
local AXIS_WIDTH = 24

local function tr(key)
    return noctalia.tr(key)
end

local function daysContain(days, d)
    for _, v in ipairs(days or {}) do
        if v == d then
            return true
        end
    end
    return false
end

local function focusSection(data, uiState, actions)
    local pinned = Model.pinnedFocusCards(data, uiState.pinnedMidnight)
    local doneCount = 0
    for _, card in ipairs(pinned) do
        if Model.isCardDone(data, card) then
            doneCount += 1
        end
    end

    local rows = {}
    if #pinned == 0 then
        rows[#rows + 1] = ui.label({
            text = tr("daily.focus_empty"),
            fontSize = 12,
            color = "on_surface_variant",
            opacity = 0.75,
            maxWidth = LEFT_COL_WIDTH - 24,
        })
    else
        for _, card in ipairs(pinned) do
            local isDone = Model.isCardDone(data, card)
            local firstTag = (card.tagIds and #card.tagIds > 0) and Model.getTag(data, card.tagIds[1]) or nil
            local rowItems = {
                ui.button({
                    key = "foc-chk-" .. card.id .. (isDone and "-on" or ""),
                    glyph = isDone and "circle-check" or "circle",
                    variant = "ghost",
                    controlSize = "sm",
                    tooltip = isDone and tr("daily.reopen_card") or tr("daily.complete_card"),
                    onClick = function()
                        actions.toggleFocusCardDone(card.id)
                    end,
                }),
                ui.button({
                    key = "foc-open-" .. card.id,
                    text = card.title,
                    variant = "ghost",
                    controlSize = "sm",
                    contentAlign = "start",
                    flexGrow = 1,
                    opacity = isDone and 0.65 or 1,
                    onClick = function()
                        actions.openCard(card.id)
                    end,
                }),
            }
            if firstTag then
                local style = Model.tagStyle(firstTag)
                rowItems[#rowItems + 1] = ui.box({
                    width = 8,
                    height = 8,
                    radius = 4,
                    fill = style.swatch,
                    tooltip = firstTag.name,
                })
            end
            rowItems[#rowItems + 1] = ui.button({
                glyph = "close",
                variant = "ghost",
                controlSize = "sm",
                opacity = 0.65,
                tooltip = tr("board.unpin_focus"),
                onClick = function()
                    actions.togglePinFocus(card.id)
                end,
            })

            rows[#rows + 1] = ui.row({
                key = "focus-row-" .. card.id,
                gap = 4,
                align = "center",
                paddingH = 6,
                paddingV = 4,
                radius = 8,
                fill = isDone and "primary/0.10" or "surface_container/0.5",
            }, rowItems)
        end
    end

    return ui.column({
        gap = 6,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "star-filled", size = 14, color = "primary" }),
            ui.label({ text = tr("daily.focus_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
            ui.label({
                text = string.format("%d/%d", doneCount, #pinned > 0 and #pinned or Model.MAX_PINNED_FOCUS),
                fontSize = 11,
                fontWeight = "bold",
                color = (#pinned > 0 and doneCount == #pinned) and "primary" or "on_surface_variant",
            }),
        }),
        ui.column({ gap = 4 }, rows),
    })
end

local function habitForm(uiState, actions)
    if not uiState.habitFormOpen then
        return nil
    end

    local dayLabels = { "M", "T", "W", "T", "F", "S", "S" }
    local dayBtns = {}
    for d = 1, 7 do
        local on = daysContain(uiState.habitFormDays, d)
        dayBtns[#dayBtns + 1] = ui.button({
            key = "hday-" .. tostring(d) .. (on and "-on" or ""),
            text = dayLabels[d],
            variant = on and "primary" or "ghost",
            controlSize = "sm",
            onClick = function()
                actions.toggleHabitFormDay(d)
            end,
        })
    end

    return ui.column({
        key = "habit-form-box",
        gap = 6,
        padding = 8,
        radius = 10,
        fill = "surface_container/0.55",
        border = "primary/0.4",
        borderWidth = 1,
    }, {
        ui.input({
            key = "habit-title-in-" .. tostring(uiState.habitFormRev),
            value = uiState.habitFormTitle,
            placeholder = tr("daily.habit_placeholder"),
            focus = true,
            onChange = actions.setHabitFormTitle,
            onSubmit = actions.submitHabitForm,
        }),
        ui.row({ gap = 4, align = "center" }, {
            ui.button({
                text = tr("daily.preset_everyday"),
                variant = "ghost",
                controlSize = "sm",
                onClick = function()
                    actions.setHabitFormDays({ 1, 2, 3, 4, 5, 6, 7 })
                end,
            }),
            ui.button({
                text = tr("daily.preset_weekdays"),
                variant = "ghost",
                controlSize = "sm",
                onClick = function()
                    actions.setHabitFormDays({ 1, 2, 3, 4, 5 })
                end,
            }),
            ui.button({
                text = tr("daily.preset_weekends"),
                variant = "ghost",
                controlSize = "sm",
                onClick = function()
                    actions.setHabitFormDays({ 6, 7 })
                end,
            }),
        }),
        ui.row({ gap = 2, align = "center" }, dayBtns),
        ui.row({ gap = 6, align = "center" }, {
            ui.spacer({ flexGrow = 1 }),
            ui.button({
                text = tr("common.cancel"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.closeHabitForm,
            }),
            ui.button({
                text = uiState.editingHabitId and tr("common.save") or tr("daily.add_habit"),
                variant = "primary",
                controlSize = "sm",
                onClick = function()
                    actions.submitHabitForm()
                end,
            }),
        }),
    })
end

local function habitRow(habit, isOffDay, uiState, actions)
    local armedDelete = uiState.pendingDeleteKey == ("habit:" .. habit.id)
    local sched = Model.daysScheduleLabel(habit.days)
    local showSched = sched ~= "Every day"

    local labelNodes = {
        ui.label({
            text = habit.title,
            fontSize = 13,
            color = (habit.completedToday or isOffDay) and "on_surface_variant" or "on_surface",
            maxWidth = 170,
            maxLines = 1,
        }),
    }
    if showSched then
        labelNodes[#labelNodes + 1] = ui.label({
            text = sched,
            fontSize = 10,
            color = "on_surface_variant",
            opacity = 0.7,
        })
    end

    local items = {
        ui.button({
            key = "hab-chk-" .. habit.id .. (habit.completedToday and "-on" or ""),
            glyph = habit.completedToday and "square-check" or "square",
            variant = "ghost",
            controlSize = "sm",
            opacity = isOffDay and 0.45 or 1,
            onClick = function()
                actions.toggleHabit(habit.id)
            end,
        }),
        ui.column({ flexGrow = 1, gap = 1 }, labelNodes),
    }

    if (habit.streak or 0) > 0 then
        items[#items + 1] = ui.row({
            gap = 2,
            align = "center",
            fill = "primary/0.16",
            radius = 999,
            paddingH = 6,
            paddingV = 1,
            tooltip = string.format("Streak: %d (Best: %d)", habit.streak, habit.bestStreak or habit.streak),
        }, {
            ui.glyph({ name = "flame", size = 11, color = "primary" }),
            ui.label({ text = tostring(habit.streak), fontSize = 11, fontWeight = "bold", color = "primary" }),
        })
    end

    items[#items + 1] = ui.button({
        glyph = "pencil",
        variant = "ghost",
        controlSize = "sm",
        opacity = 0.65,
        tooltip = tr("daily.edit_habit"),
        onClick = function()
            actions.openEditHabit(habit.id)
        end,
    })
    items[#items + 1] = ui.button({
        key = "hab-del-" .. habit.id .. (armedDelete and "-arm" or ""),
        glyph = armedDelete and "alert-triangle" or "trash",
        variant = armedDelete and "destructive" or "ghost",
        controlSize = "sm",
        opacity = armedDelete and 1 or 0.65,
        tooltip = armedDelete and tr("common.confirm_delete_tap") or tr("common.delete"),
        onClick = function()
            actions.deleteHabit(habit.id)
        end,
    })

    return ui.row({
        key = "hab-row-" .. habit.id,
        gap = 4,
        align = "center",
        paddingH = 6,
        paddingV = 4,
        radius = 8,
        fill = habit.completedToday and "primary/0.10" or "surface_container/0.45",
        opacity = isOffDay and 0.65 or 1,
    }, items)
end

local function habitsSection(data, uiState, actions)
    local todayIso = Model.isoWeekday()
    local doneCount, totalCount = Model.dailyProgress(data)
    local activeHabits = {}
    local offDayHabits = {}

    for _, h in ipairs(data.habits) do
        if Model.isHabitActiveOnDay(h, todayIso) then
            activeHabits[#activeHabits + 1] = h
        else
            offDayHabits[#offDayHabits + 1] = h
        end
    end

    local listRows = {}
    for _, h in ipairs(activeHabits) do
        listRows[#listRows + 1] = habitRow(h, false, uiState, actions)
    end
    if #activeHabits == 0 and #offDayHabits == 0 then
        listRows[#listRows + 1] = ui.label({
            text = tr("daily.habits_empty"),
            fontSize = 12,
            color = "on_surface_variant",
            opacity = 0.75,
            maxWidth = LEFT_COL_WIDTH - 24,
        })
    elseif #activeHabits == 0 and #offDayHabits > 0 then
        listRows[#listRows + 1] = ui.label({
            text = tr("daily.rest_day"),
            fontSize = 12,
            color = "primary",
        })
    end

    if #offDayHabits > 0 then
        listRows[#listRows + 1] = ui.button({
            key = "toggle-offdays-" .. (uiState.showOffDayHabits and "on" or "off"),
            glyph = uiState.showOffDayHabits and "chevron-down" or "chevron-right",
            text = string.format(tr("daily.offday_count"), #offDayHabits),
            variant = "ghost",
            controlSize = "sm",
            contentAlign = "start",
            onClick = actions.toggleShowOffDays,
        })
        if uiState.showOffDayHabits then
            for _, h in ipairs(offDayHabits) do
                listRows[#listRows + 1] = habitRow(h, true, uiState, actions)
            end
        end
    end

    local bodyChildren = {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "repeat", size = 14, color = "primary" }),
            ui.label({ text = tr("daily.habits_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
            ui.label({
                text = string.format("%d/%d", doneCount, totalCount),
                fontSize = 11,
                fontWeight = "bold",
                color = (totalCount > 0 and doneCount == totalCount) and "primary" or "on_surface_variant",
            }),
            ui.button({
                glyph = uiState.habitFormOpen and "close" or "plus",
                text = uiState.habitFormOpen and nil or tr("common.add"),
                variant = "ghost",
                controlSize = "sm",
                onClick = function()
                    if uiState.habitFormOpen then
                        actions.closeHabitForm()
                    else
                        actions.openNewHabit()
                    end
                end,
            }),
        }),
    }

    local form = habitForm(uiState, actions)
    if form then
        bodyChildren[#bodyChildren + 1] = form
    end

    bodyChildren[#bodyChildren + 1] = ui.scroll({ flexGrow = 1, gap = 4 }, listRows)

    return ui.column({
        flexGrow = 1,
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, bodyChildren)
end

local function kpiBox(label, valueText, highlight)
    return ui.column({
        flexGrow = 1,
        align = "center",
        paddingV = 6,
        paddingH = 6,
        radius = 8,
        fill = "surface_container/0.45",
        gap = 1,
    }, {
        ui.label({
            text = valueText,
            fontSize = 15,
            fontWeight = "bold",
            color = highlight and "primary" or "on_surface",
        }),
        ui.label({
            text = label,
            fontSize = 10,
            color = "on_surface_variant",
        }),
    })
end

local function heatmapCard(data, uiState, actions)
    local filter = uiState.heatmapFilter or "all"
    local hm = Heatmap.build(data, HEATMAP_WEEKS, filter)
    local selectedDay = uiState.selectedDay or hm.todayKey

    local function filterPill(val, label)
        local active = filter == val
        return ui.button({
            key = "hm-filter-" .. val .. (active and "-on" or ""),
            text = label,
            variant = active and "primary" or "ghost",
            controlSize = "sm",
            onClick = function()
                actions.setHeatmapFilter(val)
            end,
        })
    end

    -- Month labels spanning across each month's week columns so labels never clip
    local monthNodes = { ui.box({ width = AXIS_WIDTH - CELL_GAP, height = 1, fill = "on_surface/0" }) }
    local wIdx = 1
    while wIdx <= #hm.weeks do
        local span = 1
        while wIdx + span <= #hm.weeks and hm.weeks[wIdx + span].monthLabel == "" do
            span += 1
        end
        local text = hm.weeks[wIdx].monthLabel
        if span < 2 then
            text = ""
        end
        monthNodes[#monthNodes + 1] = ui.column({
            width = span * CELL_SIZE + (span - 1) * CELL_GAP,
            align = "start",
        }, {
            ui.label({
                text = text,
                fontSize = 9,
                color = "on_surface_variant",
                maxLines = 1,
            }),
        })
        wIdx += span
    end

    -- Compact row-major grid (Mon/Wed/Fri labels + 30 weeks of crisp 12px clickable tiles)
    local dayNames = { "Mon", "", "Wed", "", "Fri", "", "" }
    local gridRows = { ui.row({ gap = CELL_GAP }, monthNodes) }
    for wd = 1, 7 do
        local rowCells = {
            ui.column({ width = AXIS_WIDTH - CELL_GAP, height = CELL_SIZE, justify = "center" }, {
                ui.label({ text = dayNames[wd], fontSize = 9, color = "on_surface_variant" }),
            }),
        }
        for _, wk in ipairs(hm.weeks) do
            local cell = wk.days[wd]
            if cell.isFuture then
                rowCells[#rowCells + 1] = ui.box({
                    width = CELL_SIZE,
                    height = CELL_SIZE,
                    fill = "on_surface/0",
                })
            else
                local isSelected = selectedDay == cell.dateKey
                local dateKey = cell.dateKey
                local borderColor = nil
                local borderW = nil
                if isSelected then
                    borderColor = "on_surface"
                    borderW = 1.5
                elseif cell.isToday then
                    borderColor = "primary"
                    borderW = 1
                end
                rowCells[#rowCells + 1] = ui.column({
                    key = "hm-" .. dateKey,
                    width = CELL_SIZE,
                    height = CELL_SIZE,
                    radius = 3,
                    fill = Heatmap.LEVEL_FILLS[(cell.level or 0) + 1] or Heatmap.LEVEL_FILLS[1],
                    border = borderColor,
                    borderWidth = borderW,
                    tooltip = cell.tooltip,
                    onClick = function()
                        actions.selectHeatmapDay(dateKey)
                    end,
                }, {})
            end
        end
        gridRows[#gridRows + 1] = ui.row({ gap = CELL_GAP }, rowCells)
    end

    local legendNodes = {
        ui.label({ text = tr("daily.less"), fontSize = 10, color = "on_surface_variant" }),
    }
    for i = 1, 5 do
        legendNodes[#legendNodes + 1] = ui.box({
            width = 10,
            height = 10,
            radius = 2,
            fill = Heatmap.LEVEL_FILLS[i],
        })
    end
    legendNodes[#legendNodes + 1] = ui.label({ text = tr("daily.more"), fontSize = 10, color = "on_surface_variant" })

    return ui.column({
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "calendar-stats", size = 15, color = "primary" }),
            ui.label({ text = tr("daily.heatmap_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
            filterPill("all", tr("common.all")),
            filterPill("tasks", tr("daily.filter_tasks")),
            filterPill("dailies", tr("daily.filter_dailies")),
        }),
        ui.row({ gap = 6 }, {
            kpiBox(tr("daily.kpi_streak"), tostring(hm.currentStreak) .. "d", hm.currentStreak > 0),
            kpiBox(tr("daily.kpi_best"), tostring(hm.bestStreak) .. "d", false),
            kpiBox(tr("daily.kpi_week"), tostring(hm.weekActions), false),
            kpiBox(tr("daily.kpi_active"), tostring(hm.activeDays) .. "d", false),
        }),
        ui.column({ gap = CELL_GAP, align = "center" }, gridRows),
        ui.row({ align = "center", gap = 4 }, {
            ui.label({ text = tr("daily.click_day_hint"), fontSize = 10, color = "on_surface_variant", flexGrow = 1 }),
            ui.row({ gap = 3, align = "center" }, legendNodes),
        }),
    }), selectedDay, hm.todayKey
end

local function inspectorCard(data, selectedDay, todayKey, uiState, actions)
    local filter = uiState.heatmapFilter or "all"
    local entries = Heatmap.dayEntries(data, selectedDay, filter)
    local isToday = selectedDay == todayKey

    local headerNodes = {
        ui.label({
            text = Model.formatDayLabel(selectedDay) .. (isToday and (" (" .. tr("daily.today") .. ")") or ""),
            fontSize = 13,
            fontWeight = "bold",
            color = "on_surface",
            flexGrow = 1,
        }),
        ui.label({
            text = string.format("%d %s", #entries, #entries == 1 and tr("daily.action_singular") or tr("daily.action_plural")),
            fontSize = 11,
            color = "on_surface_variant",
        }),
    }
    if not isToday then
        headerNodes[#headerNodes + 1] = ui.button({
            text = tr("daily.today"),
            variant = "ghost",
            controlSize = "sm",
            onClick = function()
                actions.selectHeatmapDay(todayKey)
            end,
        })
    end

    local entryRows = {}
    if #entries == 0 then
        entryRows[#entryRows + 1] = ui.column({ paddingV = 12, align = "center" }, {
            ui.label({
                text = tr("daily.day_empty"),
                fontSize = 12,
                color = "on_surface_variant",
                opacity = 0.7,
            }),
        })
    else
        for idx, e in ipairs(entries) do
            local glyphName = "circle-check"
            local glyphColor = "primary"
            local kindTag = tr("daily.kind_card")
            if e.kind == "subtask" then
                glyphName = "list-check"
                glyphColor = "secondary"
                kindTag = tr("daily.kind_subtask")
            elseif e.kind == "habit" then
                glyphName = "repeat"
                glyphColor = "tertiary"
                kindTag = tr("daily.kind_habit")
            end

            local linkedCard = e.cardId and Model.getCard(data, e.cardId) or nil
            local isArchivedCard = e.kind == "card" and linkedCard ~= nil and linkedCard.archived == true
            local timeStr = Model.formatTime(e.at)

            local rowItems = {
                ui.glyph({ name = glyphName, size = 14, color = glyphColor }),
                ui.column({ flexGrow = 1, gap = 1 }, {
                    ui.label({
                        text = e.title,
                        fontSize = 12,
                        color = "on_surface",
                        maxWidth = isArchivedCard and 330 or 410,
                        maxLines = 1,
                    }),
                    ui.label({
                        text = kindTag .. (timeStr ~= "" and (" · " .. timeStr) or ""),
                        fontSize = 10,
                        color = "on_surface_variant",
                    }),
                }),
            }

            if isArchivedCard then
                rowItems[#rowItems + 1] = ui.button({
                    key = "restore-" .. linkedCard.id,
                    glyph = "arrow-back-up",
                    text = tr("daily.restore"),
                    variant = "outline",
                    controlSize = "sm",
                    tooltip = tr("daily.restore_hint"),
                    onClick = function()
                        actions.restoreArchivedCard(linkedCard.id)
                    end,
                })
            end

            entryRows[#entryRows + 1] = ui.row({
                key = "ins-" .. tostring(idx) .. "-" .. e.key,
                gap = 8,
                align = "center",
                paddingH = 8,
                paddingV = 5,
                radius = 8,
                fill = "surface_container/0.45",
            }, rowItems)
        end
    end

    return ui.column({
        flexGrow = 1,
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, headerNodes),
        ui.scroll({ flexGrow = 1, gap = 4 }, entryRows),
    })
end

function Daily.render(data, uiState, actions)
    local hmNode, selectedDay, todayKey = heatmapCard(data, uiState, actions)

    return ui.row({ key = "daily-tab-root", flexGrow = 1, gap = 12, align = "stretch" }, {
        ui.column({ width = LEFT_COL_WIDTH, gap = 10 }, {
            focusSection(data, uiState, actions),
            habitsSection(data, uiState, actions),
        }),
        ui.column({ flexGrow = 1, gap = 10 }, {
            hmNode,
            inspectorCard(data, selectedDay, todayKey, uiState, actions),
        }),
    })
end

return Daily
