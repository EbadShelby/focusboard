--!nonstrict
-- Tab 1: Minimal 3-column Kanban Board (TODO / DOING / DONE) with drag-and-drop,
-- theme-native tags, subtasks, aging badges, soft WIP nudge, and archive-to-history.

local Model = require("../lib/model.luau")

local Board = {}

Board.DRAG_TYPE = "focusboard-card"

local PANEL_WIDTH = 980 -- keep synced with [[panel]] width in plugin.toml
local PANEL_PADDING = 14
local COLUMN_COUNT = 3
local COLUMN_GAP = 10
local COLUMN_PADDING = 8
local SCROLLBAR_GUTTER = 14
local CARD_PADDING = 10

local function tr(key)
    return noctalia.tr(key)
end

local function columnInnerWidth()
    local usable = PANEL_WIDTH - 2 * PANEL_PADDING - COLUMN_GAP * (COLUMN_COUNT - 1)
    return math.floor(usable / COLUMN_COUNT - 2 * COLUMN_PADDING)
end

local function cardTextWidth()
    return math.max(160, columnInnerWidth() - SCROLLBAR_GUTTER - 2 * CARD_PADDING)
end

local function effectiveWip(column, defaultWip)
    if column.role ~= "doing" then
        return 0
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

    -- Show time-in-column aging: >= 1h in DOING, >= 24h in TODO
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

local function cardNode(data, column, card, actions, nowSec)
    local isDone = column.role == "done"
    local textW = cardTextWidth()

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
        maxWidth = isDone and math.max(80, textW - 20) or textW,
        maxLines = 2,
        fontSize = 13,
        color = isDone and "on_surface_variant" or "on_surface",
    })
    bodyNodes[#bodyNodes + 1] = ui.row({ gap = 6, align = "center" }, titleRowNodes)

    local meta = cardMetaRow(column, card, nowSec)
    if meta then
        bodyNodes[#bodyNodes + 1] = meta
    end

    return ui.row({
        key = "card-" .. card.id,
        fill = "surface_container/0.55",
        border = "outline_variant/0.35",
        borderWidth = 1,
        radius = 10,
        align = "stretch",
    }, {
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
    })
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

local function columnHeader(column, cards, uiState)
    local count = #cards
    local wip = effectiveWip(column, uiState.defaultWip)
    local overWip = wip > 0 and count > wip
    local glyphName, glyphColor = roleGlyph(column.role)
    if overWip then
        glyphColor = "error"
    end
    local countBadgeText = (wip > 0) and string.format("%d/%d", count, wip) or tostring(count)
    local countColor = overWip and "error" or "on_surface_variant"

    return ui.row({ key = "head-" .. column.id, align = "center", gap = 6, paddingH = 2 }, {
        ui.glyph({ name = glyphName, size = 14, color = glyphColor }),
        ui.label({
            text = column.name,
            fontSize = 13,
            fontWeight = "bold",
            color = "on_surface",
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
    })
end

local function columnNode(data, column, uiState, actions, nowSec)
    local cards = Model.cardsInColumn(data, column.id, uiState.searchQuery, uiState.filterTagId)
    local cardNodes = {}
    for i, card in ipairs(cards) do
        cardNodes[#cardNodes + 1] = insertionZone(column, i)
        cardNodes[#cardNodes + 1] = cardNode(data, column, card, actions, nowSec)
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
                maxWidth = columnInnerWidth() - 16,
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

    footerNodes[#footerNodes + 1] = ui.input({
        key = "quick-add-" .. column.id .. "-" .. tostring(uiState.inputRev),
        placeholder = tr("board.add_card_placeholder"),
        onSubmit = function(text)
            actions.addCard(column.id, text)
        end,
    })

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
    }, {
        columnHeader(column, cards, uiState),
        ui.scroll({
            flexGrow = 1,
            gap = 4,
            revealKey = uiState.revealCardId and ("card-" .. uiState.revealCardId) or nil,
        }, cardNodes),
        ui.column({ gap = 6 }, footerNodes),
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
    local colNodes = {}
    for _, col in ipairs(data.columns) do
        colNodes[#colNodes + 1] = columnNode(data, col, uiState, actions, nowSec)
    end

    local rows = {}
    local fbar = filterBar(data, uiState, actions)
    if fbar then
        rows[#rows + 1] = fbar
    end
    rows[#rows + 1] = ui.row({
        gap = COLUMN_GAP,
        align = "stretch",
        flexGrow = 1,
    }, colNodes)

    return ui.column({ key = "board-tab-root", flexGrow = 1, gap = 8 }, rows)
end

return Board
