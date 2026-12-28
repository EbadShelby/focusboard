--!nonstrict
-- Full card detail view: title, column move, Today's Focus pin, tags, subtask checklist, and Markdown notes.

local Model = require("../lib/model.luau")

local Detail = {}

local TITLE_MAX_WIDTH = 420
local SUBTASK_TEXT_WIDTH = 240

local function tr(key)
    return noctalia.tr(key)
end

local function isEditing(uiState, kind, id)
    return uiState.editing ~= nil and uiState.editing.kind == kind and uiState.editing.id == id
end

local function hasTag(card, tagId)
    for _, tid in ipairs(card.tagIds or {}) do
        if tid == tagId then
            return true
        end
    end
    return false
end

local function titleSection(card, uiState, actions)
    if isEditing(uiState, "cardTitle", card.id) then
        return ui.row({ key = "detail-title-edit", gap = 4, align = "center", flexGrow = 1 }, {
            ui.input({
                key = "edit-card-title-" .. card.id,
                value = card.title,
                focus = true,
                flexGrow = 1,
                onSubmit = function(text)
                    actions.renameCard(card.id, text)
                end,
            }),
            ui.button({
                glyph = "close",
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.cancelEdit,
            }),
        })
    end

    if isEditing(uiState, "deleteCard", card.id) then
        return ui.row({ key = "detail-delete-confirm", gap = 6, align = "center", flexGrow = 1 }, {
            ui.label({
                text = tr("detail.delete_confirm"),
                fontWeight = "bold",
                color = "error",
            }),
            ui.button({
                glyph = "trash",
                text = tr("common.delete"),
                variant = "destructive",
                controlSize = "sm",
                onClick = function()
                    actions.deleteCard(card.id)
                end,
            }),
            ui.button({
                text = tr("common.cancel"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.cancelEdit,
            }),
        })
    end

    return ui.row({ key = "detail-title-view", gap = 4, align = "center", flexGrow = 1 }, {
        ui.label({
            text = card.title,
            fontSize = 16,
            fontWeight = "bold",
            color = "on_surface",
            maxWidth = TITLE_MAX_WIDTH,
            maxLines = 2,
        }),
        ui.button({
            glyph = "pencil",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("detail.rename"),
            onClick = function()
                actions.beginEdit("cardTitle", card.id)
            end,
        }),
        ui.spacer({ flexGrow = 1 }),
    })
end

local function tagsBar(data, card, uiState, actions)
    local items = {
        ui.label({ text = tr("detail.tags"), fontSize = 12, fontWeight = "bold", color = "on_surface_variant" }),
    }
    for _, tag in ipairs(data.tags) do
        local attached = hasTag(card, tag.id)
        local style = Model.tagStyle(tag)
        items[#items + 1] = ui.button({
            key = "dtag-" .. tag.id .. (attached and "-on" or ""),
            text = (attached and "✓ " or "+ ") .. tag.name,
            controlSize = "sm",
            customFill = attached and style.fill or nil,
            customBorder = attached and style.border or nil,
            customText = attached and style.text or nil,
            variant = attached and "primary" or "outline",
            onClick = function()
                actions.toggleCardTag(card.id, tag.id)
            end,
        })
    end

    if isEditing(uiState, "quickTag", card.id) then
        items[#items + 1] = ui.input({
            key = "quick-tag-in-" .. tostring(uiState.inputRev),
            placeholder = tr("detail.new_tag_placeholder"),
            width = 120,
            focus = true,
            onSubmit = function(text)
                actions.quickCreateTagForCard(card.id, text)
            end,
        })
        items[#items + 1] = ui.button({
            glyph = "close",
            variant = "ghost",
            controlSize = "sm",
            onClick = actions.cancelEdit,
        })
    else
        items[#items + 1] = ui.button({
            glyph = "plus",
            text = tr("detail.new_tag"),
            variant = "ghost",
            controlSize = "sm",
            onClick = function()
                actions.beginEdit("quickTag", card.id)
            end,
        })
    end

    return ui.row({ gap = 6, align = "center" }, items)
end

local function subtaskRow(card, sub, uiState, actions)
    if isEditing(uiState, "subtask", sub.id) then
        return ui.row({ key = "sub-edit-" .. sub.id, gap = 4, align = "center" }, {
            ui.input({
                key = "edit-sub-" .. sub.id,
                value = sub.title,
                focus = true,
                flexGrow = 1,
                onSubmit = function(text)
                    actions.renameSubtask(card.id, sub.id, text)
                end,
            }),
            ui.button({ glyph = "close", variant = "ghost", controlSize = "sm", onClick = actions.cancelEdit }),
        })
    end

    return ui.row({
        key = "sub-" .. sub.id,
        gap = 8,
        align = "center",
        paddingH = 8,
        paddingV = 6,
        fill = "surface_container/0.45",
        radius = 8,
    }, {
        ui.toggle({
            checked = sub.done == true,
            onChange = function(val)
                actions.setSubtaskDone(card.id, sub.id, val == "true")
            end,
        }),
        ui.label({
            text = sub.title,
            maxWidth = SUBTASK_TEXT_WIDTH,
            maxLines = 2,
            flexGrow = 1,
            color = sub.done and "on_surface_variant" or "on_surface",
        }),
        ui.button({
            glyph = "pencil",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("detail.rename"),
            onClick = function()
                actions.beginEdit("subtask", sub.id)
            end,
        }),
        ui.button({
            glyph = "trash",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("common.delete"),
            onClick = function()
                actions.deleteSubtask(card.id, sub.id)
            end,
        }),
    })
end

local function subtasksPanel(card, uiState, actions)
    local doneCount, totalCount = Model.subtaskProgress(card)
    local rows = {}
    for _, sub in ipairs(card.subtasks or {}) do
        rows[#rows + 1] = subtaskRow(card, sub, uiState, actions)
    end
    if #rows == 0 then
        rows[#rows + 1] = ui.label({
            text = tr("detail.no_subtasks"),
            fontSize = 12,
            color = "on_surface_variant",
            opacity = 0.7,
        })
    end

    local progressLabel = totalCount > 0 and string.format("%d/%d", doneCount, totalCount) or ""
    return ui.column({
        flexGrow = 2,
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "list-check", size = 15, color = "primary" }),
            ui.label({ text = tr("detail.subtasks"), fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
            ui.label({
                text = progressLabel,
                fontSize = 12,
                fontWeight = "bold",
                color = (totalCount > 0 and doneCount == totalCount) and "primary" or "on_surface_variant",
            }),
        }),
        ui.input({
            key = "add-sub-" .. card.id .. "-" .. tostring(uiState.inputRev),
            placeholder = tr("detail.add_subtask_placeholder"),
            onSubmit = function(text)
                actions.addSubtask(card.id, text)
            end,
        }),
        ui.scroll({
            flexGrow = 1,
            gap = 4,
            revealKey = uiState.revealSubtaskId and ("sub-" .. uiState.revealSubtaskId) or nil,
        }, rows),
    })
end

local function notesPanel(data, card, uiState, actions)
    local editing = uiState.detailMode == "edit"
    local body
    if editing then
        body = ui.input({
            key = "notes-edit-" .. card.id,
            value = card.notes or "",
            multiline = true,
            focus = true,
            flexGrow = 1,
            placeholder = tr("detail.notes_placeholder"),
            onChange = function(text)
                actions.editCardNotes(card.id, text)
            end,
            onSubmit = function(text)
                actions.saveCardNotes(card.id, text)
            end,
        })
    elseif (card.notes or "") == "" then
        body = ui.column({ flexGrow = 1, justify = "center", align = "center", gap = 6 }, {
            ui.label({ text = tr("detail.notes_empty"), color = "on_surface_variant", fontSize = 12 }),
            ui.button({
                glyph = "pencil",
                text = tr("detail.add_notes"),
                variant = "outline",
                controlSize = "sm",
                onClick = actions.toggleDetailMode,
            }),
        })
    else
        body = ui.scroll({ flexGrow = 1 }, {
            ui.markdown({ text = card.notes }),
        })
    end

    local col = Model.getColumn(data, card.columnId)
    local now = Model.nowSec()
    local metaParts = {}
    if card.createdAt then
        metaParts[#metaParts + 1] = "Created " .. os.date("%b %d", card.createdAt)
    end
    if col and col.role ~= "done" and card.enteredColumnAt then
        local age = Model.formatAge(card.enteredColumnAt, now)
        if age then
            metaParts[#metaParts + 1] = string.format("In %s for %s", col.name, age)
        end
    end
    if card.completedDay then
        metaParts[#metaParts + 1] = "Completed " .. card.completedDay
    end

    return ui.column({
        flexGrow = 3,
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "file-text", size = 15, color = "on_surface_variant" }),
            ui.label({ text = tr("detail.notes"), fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
            ui.button({
                key = "notes-mode-" .. uiState.detailMode,
                glyph = editing and "eye" or "pencil",
                text = editing and tr("detail.preview") or tr("detail.edit"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.toggleDetailMode,
            }),
        }),
        body,
        ui.label({
            text = table.concat(metaParts, "  ·  "),
            fontSize = 11,
            color = "on_surface_variant",
            opacity = 0.75,
        }),
    })
end

function Detail.render(data, card, uiState, actions)
    local colNames = {}
    local selectedIdx = 0
    for i, col in ipairs(data.columns) do
        colNames[i] = col.name
        if col.id == card.columnId then
            selectedIdx = i - 1
        end
    end

    local isDone = Model.isCardDone(data, card)
    local pinned = Model.isCardPinned(card, uiState.pinnedMidnight)

    local headerNodes = {
        ui.button({
            glyph = "chevron-left",
            text = tr("common.back"),
            variant = "ghost",
            controlSize = "sm",
            onClick = actions.closeCard,
        }),
        titleSection(card, uiState, actions),
    }

    if not isDone then
        headerNodes[#headerNodes + 1] = ui.button({
            key = "detail-pin-" .. (pinned and "on" or "off"),
            glyph = pinned and "star-filled" or "star",
            text = pinned and tr("detail.focused") or tr("detail.focus"),
            variant = pinned and "primary" or "outline",
            controlSize = "sm",
            onClick = function()
                actions.togglePinFocus(card.id)
            end,
        })
    end

    headerNodes[#headerNodes + 1] = ui.select({
        key = "detail-col-select-" .. card.id .. "-" .. tostring(selectedIdx),
        options = colNames,
        selectedIndex = selectedIdx,
        width = 140,
        onChange = function(pos)
            actions.moveCardToColumnIndex(card.id, pos)
        end,
    })

    headerNodes[#headerNodes + 1] = ui.button({
        glyph = "arrow-up",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("detail.move_up"),
        onClick = function()
            actions.shiftCard(card.id, -1)
        end,
    })
    headerNodes[#headerNodes + 1] = ui.button({
        glyph = "arrow-down",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("detail.move_down"),
        onClick = function()
            actions.shiftCard(card.id, 1)
        end,
    })
    headerNodes[#headerNodes + 1] = ui.button({
        glyph = "trash",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("common.delete"),
        onClick = function()
            if uiState.confirmDelete then
                actions.beginEdit("deleteCard", card.id)
            else
                actions.deleteCard(card.id)
            end
        end,
    })

    return ui.column({ key = "detail-view-root", flexGrow = 1, gap = 10 }, {
        ui.row({ align = "center", gap = 6 }, headerNodes),
        tagsBar(data, card, uiState, actions),
        ui.row({ gap = 12, align = "stretch", flexGrow = 1 }, {
            subtasksPanel(card, uiState, actions),
            notesPanel(data, card, uiState, actions),
        }),
    })
end

return Detail
