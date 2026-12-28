--!nonstrict
-- Manage view: Board motto, custom category tags, pure-Luau JSON Export/Import backup, and maintenance.

local Model = require("../lib/model.luau")

local Manage = {}

local function tr(key)
    return noctalia.tr(key)
end

local function mottoCard(data, uiState, actions)
    return ui.column({
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "sparkles", size = 15, color = "primary" }),
            ui.label({ text = tr("manage.motto_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
        }),
        ui.label({
            text = tr("manage.motto_hint"),
            fontSize = 11,
            color = "on_surface_variant",
            maxWidth = 430,
        }),
        ui.row({ gap = 6, align = "center" }, {
            ui.input({
                key = "motto-input-" .. tostring(uiState.manageRev),
                value = uiState.mottoDraft,
                placeholder = tr("manage.motto_placeholder"),
                flexGrow = 1,
                onChange = actions.setMottoDraft,
                onSubmit = actions.saveMotto,
            }),
            ui.button({
                text = tr("common.save"),
                variant = "primary",
                controlSize = "sm",
                onClick = function()
                    actions.saveMotto()
                end,
            }),
        }),
    })
end

local function tagsCard(data, uiState, actions)
    local tagRows = {}
    for _, tag in ipairs(data.tags) do
        local armed = uiState.pendingDeleteKey == ("tag:" .. tag.id)
        local style = Model.tagStyle(tag)
        tagRows[#tagRows + 1] = ui.row({
            key = "mtag-" .. tag.id .. "-" .. style.id,
            gap = 8,
            align = "center",
            paddingH = 8,
            paddingV = 5,
            radius = 8,
            fill = "surface_container/0.45",
        }, {
            ui.button({
                key = "mtag-tone-" .. tag.id .. "-" .. style.id,
                text = style.label,
                controlSize = "sm",
                customFill = style.fill,
                customBorder = style.border,
                customText = style.text,
                tooltip = tr("manage.cycle_tone_hint"),
                onClick = function()
                    actions.cycleTagColor(tag.id)
                end,
            }),
            ui.label({ text = tag.name, fontSize = 13, color = "on_surface", flexGrow = 1 }),
            ui.button({
                key = "mtag-del-" .. tag.id .. (armed and "-arm" or ""),
                glyph = armed and "alert-triangle" or "trash",
                variant = armed and "destructive" or "ghost",
                controlSize = "sm",
                tooltip = armed and tr("common.confirm_delete_tap") or tr("common.delete"),
                onClick = function()
                    actions.deleteTag(tag.id)
                end,
            }),
        })
    end

    local swatches = {}
    local activeTone = Model.normalizeTagColor(uiState.newTagColor)
    for _, tone in ipairs(Model.TAG_TONES) do
        local selected = activeTone == tone.id
        swatches[#swatches + 1] = ui.button({
            key = "tone-" .. tone.id .. (selected and "-on" or ""),
            text = (selected and "✓ " or "") .. tone.label,
            controlSize = "sm",
            customFill = selected and tone.fill or nil,
            customBorder = selected and tone.border or nil,
            customText = selected and tone.text or nil,
            variant = selected and "primary" or "ghost",
            onClick = function()
                actions.setNewTagColor(tone.id)
            end,
        })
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
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "tag", size = 15, color = "primary" }),
            ui.label({ text = tr("manage.tags_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
        }),
        ui.row({ gap = 6, align = "center" }, {
            ui.input({
                key = "new-tag-name-" .. tostring(uiState.manageRev),
                value = uiState.newTagName,
                placeholder = tr("manage.tag_placeholder"),
                flexGrow = 1,
                onChange = actions.setNewTagName,
                onSubmit = actions.createTag,
            }),
            ui.button({
                glyph = "plus",
                text = tr("common.add"),
                variant = "primary",
                controlSize = "sm",
                onClick = function()
                    actions.createTag()
                end,
            }),
        }),
        ui.row({ gap = 6, align = "center" }, swatches),
        ui.scroll({ flexGrow = 1, gap = 4 }, tagRows),
    })
end

local function backupCard(uiState, actions)
    local nodes = {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "file-export", size = 15, color = "primary" }),
            ui.label({ text = tr("manage.backup_title"), fontSize = 13, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
        }),
        ui.label({
            text = tr("manage.backup_hint"),
            fontSize = 11,
            color = "on_surface_variant",
            maxWidth = 440,
        }),
        ui.input({
            key = "backup-path-in",
            value = uiState.backupPath,
            placeholder = "~/focusboard-backup.json",
            onChange = actions.setBackupPath,
        }),
        ui.row({ gap = 6, align = "center" }, {
            ui.button({
                glyph = "file-export",
                text = tr("manage.export"),
                variant = "primary",
                controlSize = "sm",
                onClick = actions.exportBackup,
            }),
            ui.button({
                glyph = "file-import",
                text = tr("manage.import"),
                variant = "outline",
                controlSize = "sm",
                onClick = actions.importBackup,
            }),
        }),
    }

    if uiState.exportOverwritePath then
        nodes[#nodes + 1] = ui.row({ gap = 6, align = "center" }, {
            ui.label({
                text = tr("manage.overwrite_confirm"),
                fontSize = 11,
                color = "error",
                flexGrow = 1,
                maxWidth = 280,
            }),
            ui.button({
                text = tr("manage.overwrite"),
                variant = "destructive",
                controlSize = "sm",
                onClick = actions.confirmExportOverwrite,
            }),
            ui.button({
                text = tr("common.cancel"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.cancelExportOverwrite,
            }),
        })
    end

    if uiState.backupStatus then
        nodes[#nodes + 1] = ui.label({
            text = uiState.backupStatus.text,
            fontSize = 11,
            color = uiState.backupStatus.isErr and "error" or "primary",
            maxWidth = 440,
        })
    end

    return ui.column({
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, nodes)
end

local function maintenanceCard(data, uiState, actions)
    local doneCount = 0
    for _, c in ipairs(data.cards) do
        if not c.archived and Model.isCardDone(data, c) then
            doneCount += 1
        end
    end
    local wipeReady = uiState.wipeText == "RESET"

    return ui.column({
        flexGrow = 1,
        gap = 8,
        padding = 10,
        radius = 12,
        fill = "surface_container/0.22",
        border = "outline_variant/0.25",
        borderWidth = 1,
    }, {
        ui.row({ align = "center", gap = 6 }, {
            ui.glyph({ name = "tool", size = 15, color = "on_surface_variant" }),
            ui.label({ text = tr("manage.maintenance_title"), fontSize = 13, fontWeight = "bold", color = "on_surface" }),
        }),
        ui.row({ gap = 6, align = "center" }, {
            ui.button({
                glyph = "archive",
                text = string.format(tr("board.archive_done"), doneCount),
                variant = "outline",
                controlSize = "sm",
                opacity = doneCount > 0 and 1 or 0.45,
                onClick = function()
                    if doneCount > 0 then
                        actions.archiveDoneNow()
                    end
                end,
            }),
            ui.button({
                glyph = "refresh",
                text = tr("manage.check_rollover"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.forceRolloverCheck,
            }),
        }),
        ui.separator(),
        ui.label({ text = tr("manage.reset_title"), fontSize = 12, fontWeight = "bold", color = "error" }),
        ui.label({
            text = tr("manage.reset_hint"),
            fontSize = 11,
            color = "on_surface_variant",
            maxWidth = 440,
        }),
        ui.row({ gap = 6, align = "center" }, {
            ui.input({
                key = "wipe-in-" .. tostring(uiState.manageRev),
                value = uiState.wipeText,
                placeholder = tr("manage.reset_placeholder"),
                flexGrow = 1,
                onChange = actions.setWipeText,
            }),
            ui.button({
                key = "wipe-btn-" .. (wipeReady and "on" or "off"),
                glyph = "trash",
                text = tr("manage.reset_button"),
                variant = "destructive",
                controlSize = "sm",
                enabled = wipeReady,
                onClick = actions.resetAllData,
            }),
        }),
    })
end

function Manage.render(data, uiState, actions)
    return ui.column({ key = "manage-root", flexGrow = 1, gap = 10 }, {
        ui.row({ align = "center", gap = 8 }, {
            ui.button({
                glyph = "chevron-left",
                text = tr("common.back"),
                variant = "ghost",
                controlSize = "sm",
                onClick = actions.closeManage,
            }),
            ui.label({ text = tr("manage.title"), fontSize = 15, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
        }),
        ui.row({ gap = 12, align = "stretch", flexGrow = 1 }, {
            ui.column({ flexGrow = 1, gap = 10 }, {
                mottoCard(data, uiState, actions),
                tagsCard(data, uiState, actions),
            }),
            ui.column({ flexGrow = 1, gap = 10 }, {
                backupCard(uiState, actions),
                maintenanceCard(data, uiState, actions),
            }),
        }),
    })
end

return Manage
