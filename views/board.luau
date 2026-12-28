--!nonstrict
-- Tab 1: Customizable Kanban Board with drag-and-drop, tags, subtasks, aging badges,
-- soft WIP nudges, Today's Focus pinning, and DONE-to-history archiving.

local Model = require("../lib/model.luau")

local Board = {}

Board.DRAG_TYPE = "focusboard-card"

local PANEL_WIDTH = 980 -- keep synced with [[panel]] width in plugin.toml
local PANEL_PADDING = 14
local ADD_TILE_WIDTH = 36
local COLUMN_GAP = 10
local COLUMN_PADDING = 8
local SCROLLBAR_GUTTER = 14
local CARD_PADDING = 10
local PIN_BTN_WIDTH = 28

local function tr(key)
    return noctalia.tr(key)
end

local function isEditing(uiState, kind, id)
    return uiState.editing ~= nil and uiState.editing.kind == kind and uiState.editing.id == id
end

local function columnInnerWidth(colCount)
    local usable = PANEL_WIDTH - 2 * PANEL_PADDING - ADD_TILE_WIDTH - COLUMN_GAP * colCount
    return math.max(150, math.floor(usable / math.max(colCount, 1) - 2 * COLUMN_PADDING))
end

local function cardTextWidth(colCount, hasPinBtn)
    local extra = hasPinBtn and (PIN_BTN_WIDTH + 4) or 0
    return math.max(90, columnInnerWidth(colCount) - SCROLLBAR_GUTTER - 2 * CARD_PADDING - extra)
end

local function effectiveWip(column, defaultWip)
    if column.role ~= "doing" then
        return 0
    end
    if (column.wipLimit or 0) > 0 then
        return column.wipLimit
    end
    return defaultWip or 0
end

local function tagChipsRow(data, card)
    local tagIds = card.tagIds or {}
    if #tagIds == 0 then
        return nil
    end
    local chips = {}
    for _, tid in ipairs(tagIds) do
        local tag = Model.getTag(data, tid)
        if tag then
            local style = Model.tagStyle(tag)
            chips[#chips + 1] = ui.column({
                fill = style.fill,
                border = style.border,
                borderWidth = 1,
                radius = 5,
                paddingH = 6,
                paddingV = 1,
            }, {
                ui.label({
                    text = tag.name,
                    fontSize = 10,
                    fontWeight = "bold",
                    color = style.text,
                }),
            })
        end
    end
    if #chips == 0 then
        return nil
    end
    return ui.row({ gap = 4, align = "center" }, chips)
end

local function cardMetaRow(column, card, nowSec)
    local items = {}
    local subDone, subTotal = Model.subtaskProgress(card)
    if subTotal > 0 then
        local allSubDone = subDone == subTotal
        items[#items + 1] = ui.row({
            gap = 3,
            align = "center",
            fill = allSubDone and "primary/0.20" or "surface_container_high/0.6",
            radius = 4,
            paddingH = 5,
            paddingV = 1,
        }, {
            ui.glyph({
                name = allSubDone and "square-check" or "list-check",
                size = 11,
                color = allSubDone and "primary" or "on_surface_variant",
            }),
            ui.label({
                text = string.format("%d/%d", subDone, subTotal),
                fontSize = 11,
                color = allSubDone and "primary" or "on_surface_variant",
            }),
        })
    end

    if type(card.notes) == "string" and card.notes ~= "" then
        items[#items + 1] = ui.glyph({
            name = "file-text",
            size = 13,
            color = "on_surface_variant",
            tooltip = tr("board.has_notes"),
        })
    end

    -- Show time-in-column aging: >= 1h in doing columns, >= 24h in normal columns
    if column.role ~= "done" and type(card.enteredColumnAt) == "number" then
        local elapsed = math.max(0, nowSec - card.enteredColumnAt)
        local showAge = (column.role == "doing" and elapsed >= 3600) or (column.role == "normal" and elapsed >= 86400)
        if showAge then
            local ageLabel = Model.formatAge(card.enteredColumnAt, nowSec)
            if ageLabel then
                local stale = column.role == "doing" and elapsed >= (3 * 86400)
                items[#items + 1] = ui.row({
                    gap = 3,
                    align = "center",
                    fill = stale and "error/0.18" or "surface_container_high/0.6",
                    radius = 4,
                    paddingH = 5,
                    paddingV = 1,
                    tooltip = tr("board.aging_hint"),
                }, {
                    ui.glyph({
                        name = "hourglass",
                        size = 11,
                        color = stale and "error" or "on_surface_variant",
                    }),
                    ui.label({
                        text = ageLabel,
                        fontSize = 11,
                        color = stale and "error" or "on_surface_variant",
                    }),
                })
            end
        end
    end

    if #items == 0 then
        return nil
    end
    return ui.row({ gap = 6, align = "center" }, items)
end

local function cardNode(data, column, card, uiState, actions, colCount, nowSec)
    local isDone = column.role == "done"
    local pinned = Model.isCardPinned(card, uiState.pinnedMidnight)
    local showPinBtn = not isDone
    local textW = cardTextWidth(colCount, showPinBtn)

    local bodyNodes = {}
    local tagsRow = tagChipsRow(data, card)
    if tagsRow then
        bodyNodes[#bodyNodes + 1] = tagsRow
    end

    local titleRowNodes = {}
    if isDone then
        titleRowNodes[#titleRowNodes + 1] = ui.glyph({
            name = "circle-check",
            size = 14,
            color = "primary",
        })
    end
    titleRowNodes[#titleRowNodes + 1] = ui.label({
        text = card.title,
        maxWidth = isDone and math.max(70, textW - 20) or textW,
        maxLines = 2,
        fontSize = 13,
        color = isDone and "on_surface_variant" or "on_surface",
    })
    bodyNodes[#bodyNodes + 1] = ui.row({ gap = 6, align = "center" }, titleRowNodes)

    local meta = cardMetaRow(column, card, nowSec)
    if meta then
        bodyNodes[#bodyNodes + 1] = meta
    end

    local rowChildren = {
        ui.dragSource({
            key = "drag-" .. card.id,
            dragType = Board.DRAG_TYPE,
            payload = card.id,
            previewAncestor = 1,
            liftFromLayout = true,
            grabCursor = false,
            flexGrow = 1,
            onClick = function()
                actions.openCard(card.id)
            end,
        }, {
            ui.column({ gap = 5, padding = CARD_PADDING }, bodyNodes),
        }),
    }

    if showPinBtn then
        rowChildren[#rowChildren + 1] = ui.column({ padding = 4, justify = "start" }, {
            ui.button({
                key = "pin-" .. card.id .. (pinned and "-on" or ""),
                glyph = pinned and "star-filled" or "star",
                variant = "ghost",
                controlSize = "sm",
                opacity = pinned and 1 or 0.45,
                tooltip = pinned and tr("board.unpin_focus") or tr("board.pin_focus"),
                onClick = function()
                    actions.togglePinFocus(card.id)
                end,
            }),
        })
    end

    return ui.row({
        key = "card-" .. card.id,
        fill = pinned and "primary/0.12" or "surface_container/0.55",
        border = pinned and "primary/0.5" or "outline_variant/0.35",
        borderWidth = 1,
        radius = 10,
        align = "stretch",
    }, rowChildren)
end

local function insertionZone(column, slot)
    return ui.dropZone({
        key = string.format("slot-%s-%d", column.id, slot),
        accepts = { Board.DRAG_TYPE },
        value = string.format("%s:%d", column.id, slot),
        onDrop = "onCardDropped",
        height = 3,
        radius = 6,
        expandOnDrag = true,
        hitSlop = 26,
    })
end

local function roleGlyph(role)
    if role == "done" then
        return "circle-check", "primary"
    elseif role == "doing" then
        return "flame", "tertiary"
    end
    return "circle", "on_surface_variant"
end

local function columnHeader(data, column, cards, uiState, actions, colCount)
    local count = #cards
    local innerW = columnInnerWidth(colCount)
    local wip = effectiveWip(column, uiState.defaultWip)
    local overWip = wip > 0 and count > wip

    -- Delete confirmation header
    if isEditing(uiState, "deleteColumn", column.id) then
        return ui.column({ key = "head-del-" .. column.id, gap = 6 }, {
            ui.label({
                text = string.format(tr("board.delete_col_confirm"), column.name, count),
                fontSize = 12,
                fontWeight = "bold",
                color = "error",
                maxWidth = innerW,
                maxLines = 2,
            }),
            ui.row({ gap = 6, align = "center" }, {
                ui.button({
                    glyph = "trash",
                    text = tr("common.delete"),
                    variant = "destructive",
                    controlSize = "sm",
                    onClick = function()
                        actions.deleteColumn(column.id, true)
                    end,
                }),
                ui.button({
                    text = tr("common.cancel"),
                    variant = "ghost",
                    controlSize = "sm",
                    onClick = actions.cancelEdit,
                }),
            }),
        })
    end

    -- Column edit mode (rename, reorder, role, WIP, delete)
    if isEditing(uiState, "column", column.id) then
        local isLastDone = column.role == "done" and Model.countColumnsWithRole(data, "done") <= 1
        local canDelete = #data.columns > 1 and not isLastDone and (count == 0 or not uiState.confirmDelete)

        local function rolePill(roleVal, label)
            local active = column.role == roleVal
            local locked = isLastDone and roleVal ~= "done"
            return ui.button({
                key = "role-" .. column.id .. "-" .. roleVal .. (active and "-on" or ""),
                text = label,
                variant = active and "primary" or "ghost",
                controlSize = "sm",
                opacity = locked and 0.4 or 1,
                tooltip = locked and tr("board.last_done_hint") or nil,
                onClick = function()
                    if not locked then
                        actions.setColumnRole(column.id, roleVal)
                    end
                end,
            })
        end

        local editRows = {
            ui.input({
                key = "edit-col-" .. column.id,
                value = column.name,
                focus = true,
                onSubmit = function(text)
                    actions.renameColumn(column.id, text)
                end,
            }),
            ui.row({ gap = 2, align = "center" }, {
                ui.button({
                    glyph = "chevron-left",
                    variant = "ghost",
                    controlSize = "sm",
                    tooltip = tr("board.move_left"),
                    onClick = function()
                        actions.moveColumn(column.id, -1)
                    end,
                }),
                ui.button({
                    glyph = "chevron-right",
                    variant = "ghost",
                    controlSize = "sm",
                    tooltip = tr("board.move_right"),
                    onClick = function()
                        actions.moveColumn(column.id, 1)
                    end,
                }),
                ui.spacer({ flexGrow = 1 }),
                ui.button({
                    key = "del-col-" .. column.id,
                    glyph = "trash",
                    variant = "ghost",
                    controlSize = "sm",
                    opacity = (#data.columns > 1 and not isLastDone) and 1 or 0.35,
                    tooltip = isLastDone and tr("board.last_done_hint") or tr("board.delete_column"),
                    onClick = function()
                        if #data.columns <= 1 or isLastDone then
                            return
                        end
                        if count > 0 and uiState.confirmDelete then
                            actions.beginEdit("deleteColumn", column.id)
                        else
                            actions.deleteColumn(column.id, canDelete or count == 0)
                        end
                    end,
                }),
                ui.button({
                    glyph = "close",
                    variant = "ghost",
                    controlSize = "sm",
                    tooltip = tr("common.cancel"),
                    onClick = actions.cancelEdit,
                }),
            }),
            ui.row({ gap = 4, align = "center" }, {
                rolePill("normal", tr("board.role_normal")),
                rolePill("doing", tr("board.role_doing")),
                rolePill("done", tr("board.role_done")),
            }),
        }

        if column.role == "doing" then
            local curWip = column.wipLimit or 0
            local wipText = curWip > 0 and ("WIP: " .. tostring(curWip))
                or ("WIP: " .. (uiState.defaultWip > 0 and tostring(uiState.defaultWip) .. " (default)" or "Off"))
            editRows[#editRows + 1] = ui.row({ gap = 4, align = "center" }, {
                ui.label({ text = wipText, fontSize = 11, color = "on_surface_variant", flexGrow = 1 }),
                ui.button({
                    glyph = "minus",
                    variant = "ghost",
                    controlSize = "sm",
                    onClick = function()
                        local base = curWip > 0 and curWip or (uiState.defaultWip or 3)
                        actions.setColumnWip(column.id, math.max(0, base - 1))
                    end,
                }),
                ui.button({
                    glyph = "plus",
                    variant = "ghost",
                    controlSize = "sm",
                    onClick = function()
                        local base = curWip > 0 and curWip or (uiState.defaultWip or 0)
                        actions.setColumnWip(column.id, math.min(20, base + 1))
                    end,
                }),
            })
        end

        return ui.column({ key = "head-edit-" .. column.id, gap = 6 }, editRows)
    end

    -- Standard column header
    local glyphName, glyphColor = roleGlyph(column.role)
    if overWip then
        glyphColor = "error"
    end
    local countBadgeText = (wip > 0) and string.format("%d/%d", count, wip) or tostring(count)
    local countColor = overWip and "error" or "on_surface_variant"

    local headerNodes = {
        ui.glyph({ name = glyphName, size = 14, color = glyphColor }),
        ui.label({
            text = column.name,
            fontSize = 13,
            fontWeight = "bold",
            color = "on_surface",
            maxWidth = math.max(60, innerW - 92),
            maxLines = 1,
            flexGrow = 1,
        }),
        ui.column({
            fill = overWip and "error/0.18" or "surface_container_high/0.6",
            radius = 999,
            paddingH = 7,
            paddingV = 1,
            tooltip = overWip and tr("board.wip_exceeded") or nil,
        }, {
            ui.label({
                text = countBadgeText,
                fontSize = 11,
                fontWeight = "bold",
                color = countColor,
            }),
        }),
        ui.button({
            glyph = "pencil",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("board.edit_column"),
            onClick = function()
                actions.beginEdit("column", column.id)
            end,
        }),
    }

    return ui.row({ key = "head-" .. column.id, align = "center", gap = 5 }, headerNodes)
end

local function columnNode(data, column, uiState, actions, colCount, nowSec)
    local cards = Model.cardsInColumn(data, column.id, uiState.searchQuery, uiState.filterTagId)
    local cardNodes = {}
    for i, card in ipairs(cards) do
        cardNodes[#cardNodes + 1] = insertionZone(column, i)
        cardNodes[#cardNodes + 1] = cardNode(data, column, card, uiState, actions, colCount, nowSec)
    end
    cardNodes[#cardNodes + 1] = insertionZone(column, #cards + 1)

    if #cards == 0 then
        local emptyHint = (uiState.searchQuery ~= "" or uiState.filterTagId ~= nil)
            and tr("board.no_matches")
            or (column.role == "done" and tr("board.empty_done") or tr("board.empty_col"))
        cardNodes[#cardNodes + 1] = ui.column({ paddingV = 14, align = "center" }, {
            ui.label({
                text = emptyHint,
                fontSize = 12,
                color = "on_surface_variant",
                opacity = 0.65,
                maxWidth = columnInnerWidth(colCount) - 16,
                textAlign = "center",
            }),
        })
    end

    local footerNodes = {}
    if column.role == "done" then
        local totalInDone = #Model.cardsInColumn(data, column.id)
        if totalInDone > 0 then
            footerNodes[#footerNodes + 1] = ui.button({
                key = "archive-done-" .. column.id,
                glyph = "archive",
                text = string.format(tr("board.archive_done"), totalInDone),
                variant = "outline",
                controlSize = "sm",
                tooltip = tr("board.archive_done_hint"),
                onClick = actions.archiveDoneNow,
            })
        end
    end

    -- Inline quick-add card input at bottom of column
    footerNodes[#footerNodes + 1] = ui.input({
        key = "quick-add-" .. column.id .. "-" .. tostring(uiState.inputRev),
        placeholder = tr("board.add_card_placeholder"),
        onSubmit = function(text)
            actions.addCard(column.id, text)
        end,
    })

    local children = {
        columnHeader(data, column, cards, uiState, actions, colCount),
        ui.scroll({
            flexGrow = 1,
            gap = 4,
            revealKey = uiState.revealCardId and ("card-" .. uiState.revealCardId) or nil,
        }, cardNodes),
        ui.column({ gap = 6 }, footerNodes),
    }

    return ui.dropZone({
        key = "col-" .. column.id,
        accepts = { Board.DRAG_TYPE },
        value = column.id,
        onDrop = "onCardDropped",
        gap = 8,
        padding = COLUMN_PADDING,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
        flexGrow = 1,
    }, children)
end

local function addColumnTile(uiState, actions)
    if isEditing(uiState, "newColumn", "new") then
        return ui.column({
            key = "new-col-box",
            width = 180,
            gap = 6,
            padding = 8,
            radius = 12,
            fill = "surface_container/0.25",
            border = "outline_variant/0.35",
            borderWidth = 1,
        }, {
            ui.label({ text = tr("board.new_column"), fontSize = 12, fontWeight = "bold", color = "on_surface_variant" }),
            ui.input({
                key = "new-col-input-" .. tostring(uiState.inputRev),
                placeholder = tr("board.column_placeholder"),
                focus = true,
                onSubmit = actions.addColumn,
            }),
            ui.row({ gap = 4 }, {
                ui.button({
                    text = tr("common.cancel"),
                    variant = "ghost",
                    controlSize = "sm",
                    onClick = actions.cancelEdit,
                }),
            }),
        })
    end

    return ui.column({ key = "add-col-tile", width = ADD_TILE_WIDTH, align = "center" }, {
        ui.button({
            glyph = "plus",
            variant = "ghost",
            tooltip = tr("board.add_column"),
            onClick = function()
                actions.beginEdit("newColumn", "new")
            end,
        }),
    })
end

local function filterBar(data, uiState, actions)
    if not uiState.searchOpen and uiState.searchQuery == "" and uiState.filterTagId == nil then
        return nil
    end

    local tagPills = {
        ui.button({
            key = "ftag-all" .. (uiState.filterTagId == nil and "-on" or ""),
            text = tr("common.all"),
            variant = uiState.filterTagId == nil and "primary" or "ghost",
            controlSize = "sm",
            onClick = function()
                actions.setFilterTag(nil)
            end,
        }),
    }
    for _, tag in ipairs(data.tags) do
        local active = uiState.filterTagId == tag.id
        tagPills[#tagPills + 1] = ui.button({
            key = "ftag-" .. tag.id .. (active and "-on" or ""),
            text = tag.name,
            variant = active and "primary" or "outline",
            controlSize = "sm",
            onClick = function()
                actions.setFilterTag(active and nil or tag.id)
            end,
        })
    end

    return ui.row({
        key = "board-filter-bar",
        gap = 8,
        align = "center",
        paddingH = 8,
        paddingV = 6,
        radius = 10,
        fill = "surface_container/0.35",
    }, {
        ui.glyph({ name = "search", size = 14, color = "on_surface_variant" }),
        ui.input({
            key = "board-search-input-" .. tostring(uiState.searchRev),
            value = uiState.searchQuery,
            placeholder = tr("board.search_placeholder"),
            width = 230,
            focus = uiState.searchOpen,
            onChange = actions.setSearchQuery,
        }),
        ui.row({ gap = 4, align = "center", flexGrow = 1 }, tagPills),
        ui.button({
            glyph = "close",
            variant = "ghost",
            controlSize = "sm",
            tooltip = tr("board.clear_filters"),
            onClick = actions.closeSearch,
        }),
    })
end

function Board.render(data, uiState, actions)
    local nowSec = Model.nowSec()
    local colCount = #data.columns
    local colNodes = {}
    for _, col in ipairs(data.columns) do
        colNodes[#colNodes + 1] = columnNode(data, col, uiState, actions, colCount, nowSec)
    end
    colNodes[#colNodes + 1] = addColumnTile(uiState, actions)

    local rows = {}
    local fbar = filterBar(data, uiState, actions)
    if fbar then
        rows[#rows + 1] = fbar
    end
    rows[#rows + 1] = ui.row({ gap = COLUMN_GAP, align = "stretch", flexGrow = 1 }, colNodes)

    return ui.column({ key = "board-tab-root", flexGrow = 1, gap = 8 }, rows)
end

return Board
