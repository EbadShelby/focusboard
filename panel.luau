--!nonstrict
-- FocusBoard Main Panel ([[panel]] id = "panel").
-- Two-Tab Hub: Board (Kanban) | Daily & Activity (Today's Focus, Habits, 20-week Heatmap).

local Model = require("./lib/model.luau")
local Storage = require("./lib/storage.luau")
local Heatmap = require("./lib/heatmap.luau")
local BoardView = require("./views/board.luau")
local DetailView = require("./views/detail.luau")
local DailyView = require("./views/daily.luau")
local ManageView = require("./views/manage.luau")

local AUTOSAVE_IDLE_TICKS = 2
local PANEL_PADDING = 14

local data = nil
local lastLoadedRev = -1
local closeButton = true
local notesDirty = false
local idleTicks = 0
local lastOpenTabTs = 0

local uiState = {
    activeTab = "board", -- "board" | "daily"
    openCardId = nil,
    manageOpen = false,
    editing = nil,
    inputRev = 1,
    searchOpen = false,
    searchQuery = "",
    searchRev = 1,
    filterTagId = nil,
    revealCardId = nil,
    revealSubtaskId = nil,
    detailMode = "preview", -- "preview" | "edit"

    -- Daily & Heatmap state
    habitFormOpen = false,
    habitFormRev = 1,
    editingHabitId = nil,
    habitFormTitle = "",
    habitFormDays = { 1, 2, 3, 4, 5, 6, 7 },
    showOffDayHabits = false,
    heatmapFilter = "all", -- "all" | "tasks" | "dailies"
    selectedDay = nil,

    -- Manage state
    manageRev = 1,
    mottoDraft = "",
    newTagName = "",
    newTagColor = "primary",
    backupPath = Storage.DEFAULT_BACKUP_PATH,
    backupStatus = nil,
    exportOverwritePath = nil,
    wipeText = "",

    -- Safety & undo toast
    pendingDeleteKey = nil,
    toast = nil, -- { text = string, undoJson = string|nil, expiresAt = number }

    -- Cached settings
    defaultWip = 3,
    autoArchive = "midnight",
    pinnedMidnight = "clear",
    confirmDelete = true,
}

local render -- forward declaration

local function tr(key)
    return noctalia.tr(key)
end

local function readSettings()
    local wip = tonumber(noctalia.getConfig("wip_limit"))
    uiState.defaultWip = (wip ~= nil) and math.max(0, math.min(20, math.floor(wip))) or 3

    local arch = noctalia.getConfig("auto_archive_done")
    uiState.autoArchive = (arch == "midnight" or arch == "week" or arch == "manual") and arch or "midnight"

    local pin = noctalia.getConfig("pinned_midnight")
    uiState.pinnedMidnight = (pin == "clear" or pin == "keep") and pin or "clear"

    uiState.confirmDelete = noctalia.getConfig("confirm_delete") ~= false
    closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
end

local function rolloverOpts()
    return {
        autoArchive = uiState.autoArchive,
        pinnedMidnight = uiState.pinnedMidnight,
    }
end

local function showToast(text, undoJson)
    uiState.toast = {
        text = text,
        undoJson = undoJson,
        expiresAt = Model.nowSec() + 8,
    }
end

local function snapshotJson()
    return data and noctalia.json.encode(data) or nil
end

local function persist()
    if not data then
        return
    end
    Storage.save(data, uiState.pinnedMidnight)
    lastLoadedRev = data.rev or lastLoadedRev
    notesDirty = false
end

local function flushNotes()
    if notesDirty then
        persist()
    end
end

local function ensureDataLoaded(forceReload)
    if forceReload or data == nil then
        data = Storage.load()
        local rolled = Model.checkMidnightRollover(data, rolloverOpts())
        if rolled then
            Storage.save(data, uiState.pinnedMidnight)
        else
            Storage.publishSummary(data, uiState.pinnedMidnight)
        end
        lastLoadedRev = data.rev or 1
    end
end

local function clearHabitForm()
    uiState.habitFormOpen = false
    uiState.editingHabitId = nil
    uiState.habitFormTitle = ""
    uiState.habitFormDays = { 1, 2, 3, 4, 5, 6, 7 }
    uiState.habitFormRev += 1
end

local actions = {}

-- Navigation & header actions
function actions.selectTab(tabName)
    flushNotes()
    uiState.activeTab = tabName
    uiState.openCardId = nil
    uiState.manageOpen = false
    uiState.editing = nil
    uiState.pendingDeleteKey = nil
    render()
end

function actions.toggleSearch()
    uiState.searchOpen = not uiState.searchOpen
    if not uiState.searchOpen then
        uiState.searchQuery = ""
        uiState.filterTagId = nil
    end
    uiState.searchRev += 1
    render()
end

function actions.closeSearch()
    uiState.searchOpen = false
    uiState.searchQuery = ""
    uiState.filterTagId = nil
    uiState.searchRev += 1
    render()
end

function actions.setSearchQuery(text)
    uiState.searchQuery = text or ""
    render()
end

function actions.setFilterTag(tagId)
    uiState.filterTagId = tagId
    render()
end

function actions.openManage()
    flushNotes()
    uiState.manageOpen = true
    uiState.openCardId = nil
    uiState.editing = nil
    uiState.pendingDeleteKey = nil
    uiState.mottoDraft = data.motto or ""
    uiState.backupStatus = nil
    uiState.exportOverwritePath = nil
    uiState.wipeText = ""
    uiState.manageRev += 1
    render()
end

function actions.closeManage()
    uiState.manageOpen = false
    uiState.pendingDeleteKey = nil
    render()
end

function actions.closePanel()
    flushNotes()
    panel.close()
end

function actions.dismissToast()
    uiState.toast = nil
    render()
end

function actions.undoToast()
    local toast = uiState.toast
    if not toast or not toast.undoJson then
        return
    end
    local ok, decoded = pcall(noctalia.json.decode, toast.undoJson)
    if ok and type(decoded) == "table" then
        data = Model.ensureSchema(decoded)
        uiState.toast = nil
        uiState.openCardId = nil
        uiState.editing = nil
        persist()
        render()
    end
end

-- Generic inline edit helpers
function actions.beginEdit(kind, id)
    uiState.editing = { kind = kind, id = id }
    uiState.pendingDeleteKey = nil
    uiState.inputRev += 1
    render()
end

function actions.cancelEdit()
    uiState.editing = nil
    uiState.pendingDeleteKey = nil
    render()
end

-- Board & column actions
function actions.addColumn(name)
    local col = Model.addColumn(data, name, "normal")
    if col then
        uiState.editing = nil
        uiState.inputRev += 1
        persist()
    end
    render()
end

function actions.renameColumn(colId, name)
    if Model.renameColumn(data, colId, name) then
        uiState.editing = nil
        persist()
    else
        uiState.editing = nil
    end
    render()
end

function actions.setColumnRole(colId, roleVal)
    local ok = Model.setColumnRole(data, colId, roleVal)
    if ok then
        persist()
    end
    render()
end

function actions.setColumnWip(colId, wip)
    if Model.setColumnWip(data, colId, wip) then
        persist()
    end
    render()
end

function actions.moveColumn(colId, delta)
    if Model.moveColumn(data, colId, delta) then
        persist()
    end
    render()
end

function actions.deleteColumn(colId, deleteCards)
    local snap = snapshotJson()
    local col = Model.getColumn(data, colId)
    local colName = col and col.name or "Column"
    local ok = Model.deleteColumn(data, colId, deleteCards)
    if ok then
        uiState.editing = nil
        persist()
        showToast(string.format(tr("toast.deleted_column"), colName), snap)
    end
    render()
end

function actions.addCard(colId, title)
    local tagIds = uiState.filterTagId and { uiState.filterTagId } or nil
    local card = Model.addCard(data, colId, title, tagIds)
    if card then
        uiState.inputRev += 1
        uiState.revealCardId = card.id
        persist()
    end
    render()
end

function actions.archiveDoneNow()
    local snap = snapshotJson()
    local count = Model.archiveDoneCards(data, 0)
    if count > 0 then
        persist()
        showToast(string.format(tr("toast.archived_done"), count), snap)
    end
    render()
end

-- Card detail actions
function actions.openCard(cardId)
    flushNotes()
    if Model.getCard(data, cardId) then
        uiState.openCardId = cardId
        uiState.manageOpen = false
        uiState.editing = nil
        uiState.detailMode = "preview"
        uiState.revealSubtaskId = nil
        render()
    end
end

function actions.closeCard()
    flushNotes()
    uiState.openCardId = nil
    uiState.editing = nil
    render()
end

function actions.renameCard(cardId, title)
    if Model.renameCard(data, cardId, title) then
        persist()
    end
    uiState.editing = nil
    render()
end

function actions.deleteCard(cardId)
    local snap = snapshotJson()
    local removed = Model.deleteCard(data, cardId)
    if removed then
        uiState.openCardId = nil
        uiState.editing = nil
        notesDirty = false
        persist()
        showToast(string.format(tr("toast.deleted_card"), removed.title), snap)
    end
    render()
end

function actions.toggleCardTag(cardId, tagId)
    if Model.toggleCardTag(data, cardId, tagId) then
        persist()
    end
    render()
end

function actions.quickCreateTagForCard(cardId, text)
    local tag = Model.addTag(data, text)
    if tag then
        Model.toggleCardTag(data, cardId, tag.id)
        persist()
    end
    uiState.editing = nil
    uiState.inputRev += 1
    render()
end

function actions.moveCardToColumnIndex(cardId, pos)
    local idx = (tonumber(pos) or -1) + 1
    local col = data.columns[idx]
    if col and Model.moveCard(data, cardId, col.id, nil) then
        persist()
    end
    render()
end

function actions.shiftCard(cardId, delta)
    if Model.shiftCard(data, cardId, delta) then
        persist()
    end
    render()
end

function actions.addSubtask(cardId, title)
    local sub = Model.addSubtask(data, cardId, title)
    if sub then
        uiState.inputRev += 1
        uiState.revealSubtaskId = sub.id
        persist()
    end
    render()
end

function actions.renameSubtask(cardId, subId, title)
    if Model.renameSubtask(data, cardId, subId, title) then
        persist()
    end
    uiState.editing = nil
    render()
end

function actions.setSubtaskDone(cardId, subId, done)
    if Model.setSubtaskDone(data, cardId, subId, done) then
        persist()
    end
    render()
end

function actions.deleteSubtask(cardId, subId)
    if Model.deleteSubtask(data, cardId, subId) then
        persist()
    end
    render()
end

function actions.toggleDetailMode()
    if uiState.detailMode == "edit" then
        flushNotes()
        uiState.detailMode = "preview"
    else
        uiState.detailMode = "edit"
    end
    render()
end

function actions.editCardNotes(cardId, text)
    if Model.setCardNotes(data, cardId, text) then
        notesDirty = true
        idleTicks = 0
    end
end

function actions.saveCardNotes(cardId, text)
    Model.setCardNotes(data, cardId, text)
    persist()
    uiState.detailMode = "preview"
    render()
end

-- Today's Focus pinning & completion
function actions.togglePinFocus(cardId)
    local ok, reason = Model.togglePinFocus(data, cardId, uiState.pinnedMidnight)
    if ok then
        persist()
    elseif reason == "limit" then
        showToast(tr("toast.focus_limit"), nil)
    end
    render()
end

function actions.toggleFocusCardDone(cardId)
    local card = Model.getCard(data, cardId)
    if not card then
        return
    end
    local snap = snapshotJson()
    if Model.isCardDone(data, card) then
        local target = Model.findColumnByRole(data, "doing")
            or Model.findColumnByRole(data, "normal")
            or data.columns[1]
        if target and Model.moveCard(data, card.id, target.id, nil) then
            persist()
        end
    else
        local doneCol = Model.findColumnByRole(data, "done")
        if doneCol and Model.moveCard(data, card.id, doneCol.id, nil) then
            persist()
            showToast(string.format(tr("toast.completed_card"), card.title), snap)
        end
    end
    render()
end

-- Daily Habits & Heatmap actions
function actions.openNewHabit()
    uiState.habitFormOpen = true
    uiState.editingHabitId = nil
    uiState.habitFormTitle = ""
    uiState.habitFormDays = { 1, 2, 3, 4, 5, 6, 7 }
    uiState.habitFormRev += 1
    uiState.pendingDeleteKey = nil
    render()
end

function actions.openEditHabit(habitId)
    local h = Model.getHabit(data, habitId)
    if not h then
        return
    end
    uiState.habitFormOpen = true
    uiState.editingHabitId = h.id
    uiState.habitFormTitle = h.title
    local copyDays = {}
    for _, d in ipairs(h.days or { 1, 2, 3, 4, 5, 6, 7 }) do
        copyDays[#copyDays + 1] = d
    end
    uiState.habitFormDays = copyDays
    uiState.habitFormRev += 1
    uiState.pendingDeleteKey = nil
    render()
end

function actions.closeHabitForm()
    clearHabitForm()
    render()
end

function actions.setHabitFormTitle(text)
    uiState.habitFormTitle = text or ""
end

function actions.setHabitFormDays(days)
    uiState.habitFormDays = Model.normalizeDays(days)
    render()
end

function actions.toggleHabitFormDay(d)
    local nextDays = {}
    local found = false
    for _, v in ipairs(uiState.habitFormDays or {}) do
        if v == d then
            found = true
        else
            nextDays[#nextDays + 1] = v
        end
    end
    if not found then
        nextDays[#nextDays + 1] = d
    end
    if #nextDays > 0 then
        uiState.habitFormDays = Model.normalizeDays(nextDays)
    end
    render()
end

function actions.submitHabitForm(submittedText)
    local title = Model.trim(type(submittedText) == "string" and submittedText or uiState.habitFormTitle)
    if title == "" then
        return
    end
    if uiState.editingHabitId then
        Model.updateHabit(data, uiState.editingHabitId, title, uiState.habitFormDays)
    else
        Model.addHabit(data, title, uiState.habitFormDays)
    end
    clearHabitForm()
    persist()
    render()
end

function actions.toggleHabit(habitId)
    uiState.pendingDeleteKey = nil
    if Model.toggleHabit(data, habitId) then
        persist()
    end
    render()
end

function actions.deleteHabit(habitId)
    local key = "habit:" .. habitId
    if uiState.confirmDelete and uiState.pendingDeleteKey ~= key then
        uiState.pendingDeleteKey = key
        render()
        return
    end
    local snap = snapshotJson()
    local h = Model.getHabit(data, habitId)
    local title = h and h.title or "Habit"
    if Model.deleteHabit(data, habitId) then
        uiState.pendingDeleteKey = nil
        if uiState.editingHabitId == habitId then
            clearHabitForm()
        end
        persist()
        showToast(string.format(tr("toast.deleted_habit"), title), snap)
    end
    render()
end

function actions.toggleShowOffDays()
    uiState.showOffDayHabits = not uiState.showOffDayHabits
    render()
end

function actions.setHeatmapFilter(val)
    uiState.heatmapFilter = val
    render()
end

function actions.selectHeatmapDay(dateKey)
    uiState.selectedDay = dateKey
    render()
end

function actions.restoreArchivedCard(cardId)
    if Model.restoreCard(data, cardId) then
        persist()
        showToast(tr("toast.restored_card"), nil)
    end
    render()
end

-- Manage view actions
function actions.setMottoDraft(text)
    uiState.mottoDraft = text or ""
end

function actions.saveMotto(submittedText)
    local val = Model.trim(type(submittedText) == "string" and submittedText or uiState.mottoDraft)
    data.motto = val
    uiState.mottoDraft = val
    persist()
    showToast(tr("toast.motto_saved"), nil)
    render()
end

function actions.setNewTagName(text)
    uiState.newTagName = text or ""
end

function actions.setNewTagColor(toneId)
    uiState.newTagColor = Model.normalizeTagColor(toneId)
    render()
end

function actions.cycleTagColor(tagId)
    if Model.cycleTagColor(data, tagId) then
        persist()
    end
    render()
end

function actions.createTag(submittedText)
    local name = Model.trim(type(submittedText) == "string" and submittedText or uiState.newTagName)
    if name == "" then
        return
    end
    Model.addTag(data, name, uiState.newTagColor)
    uiState.newTagName = ""
    uiState.manageRev += 1
    persist()
    render()
end

function actions.deleteTag(tagId)
    local key = "tag:" .. tagId
    if uiState.confirmDelete and uiState.pendingDeleteKey ~= key then
        uiState.pendingDeleteKey = key
        render()
        return
    end
    uiState.pendingDeleteKey = nil
    if Model.deleteTag(data, tagId) then
        if uiState.filterTagId == tagId then
            uiState.filterTagId = nil
        end
        persist()
    end
    render()
end

function actions.setBackupPath(text)
    uiState.backupPath = text or ""
    uiState.exportOverwritePath = nil
end

local function doExportNow()
    local ok, res = Storage.exportBackup(data, uiState.backupPath)
    uiState.exportOverwritePath = nil
    if ok then
        uiState.backupStatus = { text = string.format(tr("manage.export_ok"), res), isErr = false }
    else
        uiState.backupStatus = { text = tostring(res), isErr = true }
    end
    render()
end

function actions.exportBackup()
    local resolved = Storage.resolvePath(uiState.backupPath)
    if noctalia.fileExists(resolved) then
        uiState.exportOverwritePath = resolved
        uiState.backupStatus = nil
        render()
        return
    end
    doExportNow()
end

function actions.confirmExportOverwrite()
    doExportNow()
end

function actions.cancelExportOverwrite()
    uiState.exportOverwritePath = nil
    render()
end

function actions.importBackup()
    uiState.exportOverwritePath = nil
    local ok, res = Storage.importBackup(uiState.backupPath, uiState.pinnedMidnight)
    if ok then
        data = res
        lastLoadedRev = data.rev or lastLoadedRev
        uiState.mottoDraft = data.motto or ""
        uiState.manageRev += 1
        uiState.backupStatus = { text = tr("manage.import_ok"), isErr = false }
    else
        uiState.backupStatus = { text = tostring(res), isErr = true }
    end
    render()
end

function actions.forceRolloverCheck()
    local rolled = Model.checkMidnightRollover(data, rolloverOpts())
    if rolled then
        persist()
        showToast(tr("toast.rollover_done"), nil)
    else
        showToast(tr("toast.rollover_uptodate"), nil)
    end
    render()
end

function actions.setWipeText(text)
    uiState.wipeText = text or ""
    render()
end

function actions.resetAllData()
    if uiState.wipeText ~= "RESET" then
        return
    end
    local snap = snapshotJson()
    data = Model.newState()
    uiState.wipeText = ""
    uiState.mottoDraft = ""
    uiState.manageRev += 1
    persist()
    showToast(tr("toast.data_reset"), snap)
    render()
end

-- Header bar & Toast rendering
local function headerBar()
    local doingCount = Model.activeDoingCount(data)
    local dailyDone, dailyTotal = Model.dailyProgress(data)
    local pinned = Model.pinnedFocusCards(data, uiState.pinnedMidnight)
    local hm = Heatmap.build(data, 16, "all")

    local titleText = (type(data.motto) == "string" and data.motto ~= "") and data.motto or "FocusBoard"
    local statsParts = {
        tostring(doingCount) .. " " .. tr("header.doing"),
    }
    if #pinned > 0 then
        statsParts[#statsParts + 1] = string.format("★ %d/%d", #pinned, Model.MAX_PINNED_FOCUS)
    end
    if dailyTotal > 0 then
        statsParts[#statsParts + 1] = string.format("✓ %d/%d %s", dailyDone, dailyTotal, tr("header.daily"))
    end
    if (hm.currentStreak or 0) > 0 then
        statsParts[#statsParts + 1] = string.format("🔥 %dd", hm.currentStreak)
    end

    local boardActive = (uiState.activeTab == "board") and (not uiState.manageOpen)
    local dailyActive = (uiState.activeTab == "daily") and (not uiState.manageOpen)

    local rightNodes = {
        ui.row({ gap = 4, align = "center", fill = "surface_container/0.45", radius = 999, padding = 3 }, {
            ui.button({
                key = "tab-board" .. (boardActive and "-on" or ""),
                glyph = "layout-kanban",
                text = tr("tabs.board"),
                variant = boardActive and "primary" or "ghost",
                controlSize = "sm",
                onClick = function()
                    actions.selectTab("board")
                end,
            }),
            ui.button({
                key = "tab-daily" .. (dailyActive and "-on" or ""),
                glyph = "calendar-stats",
                text = tr("tabs.daily"),
                variant = dailyActive and "primary" or "ghost",
                controlSize = "sm",
                onClick = function()
                    actions.selectTab("daily")
                end,
            }),
        }),
    }

    if boardActive and uiState.openCardId == nil then
        local filterActive = uiState.searchOpen or uiState.searchQuery ~= "" or uiState.filterTagId ~= nil
        rightNodes[#rightNodes + 1] = ui.button({
            key = "hdr-search" .. (filterActive and "-on" or ""),
            glyph = "search",
            variant = filterActive and "primary" or "ghost",
            controlSize = "sm",
            tooltip = tr("board.search_toggle"),
            onClick = actions.toggleSearch,
        })
    end

    rightNodes[#rightNodes + 1] = ui.button({
        key = "hdr-manage" .. (uiState.manageOpen and "-on" or ""),
        glyph = "settings",
        variant = uiState.manageOpen and "primary" or "ghost",
        controlSize = "sm",
        tooltip = tr("manage.title"),
        onClick = function()
            if uiState.manageOpen then
                actions.closeManage()
            else
                actions.openManage()
            end
        end,
    })

    if closeButton then
        rightNodes[#rightNodes + 1] = ui.button({
            glyph = "close",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("common.close"),
            onClick = actions.closePanel,
        })
    end

    return ui.row({ key = "panel-header", align = "center", gap = 10 }, {
        ui.column({ flexGrow = 1, gap = 1 }, {
            ui.label({
                text = titleText,
                fontSize = 15,
                fontWeight = "bold",
                color = "on_surface",
                maxWidth = 460,
                maxLines = 1,
            }),
            ui.label({
                text = table.concat(statsParts, "  ·  "),
                fontSize = 11,
                color = "on_surface_variant",
                maxWidth = 460,
                maxLines = 1,
            }),
        }),
        ui.row({ gap = 6, align = "center" }, rightNodes),
    })
end

local function toastBanner()
    local toast = uiState.toast
    if not toast then
        return nil
    end
    if Model.nowSec() > (toast.expiresAt or 0) then
        uiState.toast = nil
        return nil
    end
    local items = {
        ui.label({
            text = toast.text,
            fontSize = 12,
            color = "on_surface",
            flexGrow = 1,
            maxWidth = 760,
            maxLines = 1,
        }),
    }
    if toast.undoJson then
        items[#items + 1] = ui.button({
            glyph = "arrow-back-up",
            text = tr("common.undo"),
            variant = "primary",
            controlSize = "sm",
            onClick = actions.undoToast,
        })
    end
    items[#items + 1] = ui.button({
        glyph = "close",
        variant = "ghost",
        controlSize = "sm",
        onClick = actions.dismissToast,
    })
    return ui.row({
        key = "undo-toast",
        gap = 8,
        align = "center",
        paddingH = 10,
        paddingV = 5,
        radius = 8,
        fill = "primary/0.14",
        border = "primary/0.45",
        borderWidth = 1,
    }, items)
end

render = function()
    ensureDataLoaded(false)

    local body
    if uiState.manageOpen then
        body = ManageView.render(data, uiState, actions)
    elseif uiState.openCardId ~= nil then
        local card = Model.getCard(data, uiState.openCardId)
        if card then
            body = DetailView.render(data, card, uiState, actions)
        else
            uiState.openCardId = nil
            body = BoardView.render(data, uiState, actions)
        end
    elseif uiState.activeTab == "daily" then
        body = DailyView.render(data, uiState, actions)
    else
        body = BoardView.render(data, uiState, actions)
    end

    local rootRows = { headerBar() }
    local toastNode = toastBanner()
    if toastNode then
        rootRows[#rootRows + 1] = toastNode
    end
    rootRows[#rootRows + 1] = body

    panel.render(ui.column({
        key = "focusboard-root",
        flexGrow = 1,
        padding = PANEL_PADDING,
        gap = 10,
    }, rootRows))

    -- One-shot scroll reveal targets clear immediately after render
    uiState.revealCardId = nil
    uiState.revealSubtaskId = nil
end

-- Drag-and-drop callback referenced by views/board.luau
function onCardDropped(cardId, value)
    if type(cardId) ~= "string" or type(value) ~= "string" then
        return
    end
    ensureDataLoaded(false)
    local colId, slotStr = string.match(value, "^(.-):(%d+)$")
    if colId == nil then
        colId = value
    end
    local snap = snapshotJson()
    local card = Model.getCard(data, cardId)
    local ok, info = Model.moveCard(data, cardId, colId, slotStr and tonumber(slotStr) or nil)
    if ok then
        persist()
        if info and not info.wasDone and info.isNowDone and card then
            showToast(string.format(tr("toast.completed_card"), card.title), snap)
        end
    end
    render()
end

-- Keep panel synced if background service updates state (e.g. IPC add or midnight rollover)
noctalia.state.watch("rev", function(rev)
    if type(rev) == "number" and rev ~= lastLoadedRev and not notesDirty then
        ensureDataLoaded(true)
        render()
    end
end)

function onConfigChanged()
    readSettings()
    render()
end

function update()
    if notesDirty then
        idleTicks += 1
        if idleTicks >= AUTOSAVE_IDLE_TICKS then
            flushNotes()
        end
    end
    if uiState.toast and Model.nowSec() > (uiState.toast.expiresAt or 0) then
        uiState.toast = nil
        render()
    end
end

function onOpen(context)
    readSettings()
    panel.setWantsSecondTicks(true)
    flushNotes()
    ensureDataLoaded(true)

    local tabReq = noctalia.state.get("open_tab")
    if context == "daily" or context == "board" then
        uiState.activeTab = context
    elseif type(tabReq) == "table" and (tabReq.ts or 0) > lastOpenTabTs then
        lastOpenTabTs = tabReq.ts or 0
        if tabReq.tab == "daily" or tabReq.tab == "board" then
            uiState.activeTab = tabReq.tab
        end
    end

    uiState.openCardId = nil
    uiState.manageOpen = false
    uiState.editing = nil
    uiState.pendingDeleteKey = nil
    uiState.selectedDay = Model.todayKey()
    uiState.inputRev += 1
    render()
end

function onClose()
    flushNotes()
end

function onExit()
    flushNotes()
end

readSettings()
ensureDataLoaded(true)
render()
