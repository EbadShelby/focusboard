--!nonstrict
-- Atomic state.json persistence, cross-entry summary broadcast, and pure-Luau JSON backup/import.

local Model = require("./model.luau")
local Heatmap = require("./heatmap.luau")

local Storage = {}

Storage.BACKUP_FORMAT = "focusboard-backup"
Storage.BACKUP_VERSION = 1
Storage.DEFAULT_BACKUP_PATH = "~/focusboard-backup.json"
Storage.MAX_IMPORT_BYTES = 4 * 1024 * 1024

local function statePath()
    local dir = noctalia.pluginDataDir()
    if not dir then
        return nil
    end
    return dir .. "/state.json"
end

local function atomicWrite(path, content)
    if not path or type(content) ~= "string" then
        return false, "invalid_path"
    end
    local tmp = path .. ".tmp"
    local ok, err = noctalia.writeFile(tmp, content)
    if not ok then
        return false, err or "write_failed"
    end
    local rok, rerr = noctalia.renameFile(tmp, path)
    if not rok then
        -- Fallback to direct write if rename is unsupported on a target mount
        local dok, derr = noctalia.writeFile(path, content)
        if not dok then
            return false, rerr or derr or "rename_failed"
        end
    end
    return true
end

function Storage.load()
    local path = statePath()
    local raw = path and noctalia.readFile(path) or nil
    local parsed = nil
    if raw and raw ~= "" then
        local ok, decoded = pcall(noctalia.json.decode, raw)
        if ok and type(decoded) == "table" then
            parsed = decoded
        end
    end
    local state, migrated = Model.ensureSchema(parsed)
    if migrated and raw and raw ~= "" and path then
        atomicWrite(path, noctalia.json.encode(state, true))
    end
    return state
end

function Storage.publishSummary(state, keepMode)
    local dailyDone, dailyTotal = Model.dailyProgress(state)
    local doingCount = Model.activeDoingCount(state)
    local pinned = Model.pinnedFocusCards(state, keepMode)
    local pinnedDone = 0
    for _, c in ipairs(pinned) do
        if Model.isCardDone(state, c) then
            pinnedDone += 1
        end
    end
    local hm = Heatmap.build(state, 16, "all")
    local todayBucket = state.activity and state.activity[Model.todayKey()]
    local todayCount = (todayBucket and todayBucket.entries) and #todayBucket.entries or 0

    noctalia.state.set("summary", {
        rev = state.rev or 1,
        doingCount = doingCount,
        dailyDone = dailyDone,
        dailyTotal = dailyTotal,
        pinnedTotal = #pinned,
        pinnedDone = pinnedDone,
        topTitle = Model.topPinnedTitle(state, keepMode),
        streak = hm.currentStreak or 0,
        todayCount = todayCount,
    })
    noctalia.state.set("rev", state.rev or 1)
end

function Storage.save(state, keepMode)
    state.rev = (state.rev or 0) + 1
    local path = statePath()
    local encoded = noctalia.json.encode(state, true)
    if path and encoded then
        atomicWrite(path, encoded)
    end
    Storage.publishSummary(state, keepMode)
    return state
end

function Storage.mutate(fn, keepMode)
    local state = Storage.load()
    local result = fn(state)
    Storage.save(state, keepMode)
    return state, result
end

-- Pure-Luau Export / Import Backup
function Storage.resolvePath(rawPath)
    local trimmed = Model.trim(rawPath)
    if trimmed == "" then
        trimmed = Storage.DEFAULT_BACKUP_PATH
    end
    if noctalia.expandPath then
        return noctalia.expandPath(trimmed)
    end
    return trimmed
end

function Storage.exportBackup(state, rawPath)
    local path = Storage.resolvePath(rawPath)
    local payload = {
        format = Storage.BACKUP_FORMAT,
        version = Storage.BACKUP_VERSION,
        exportedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        state = state,
    }
    local encoded = noctalia.json.encode(payload, true)
    if not encoded then
        return false, "Could not encode backup JSON."
    end
    local ok, err = atomicWrite(path, encoded)
    if not ok then
        return false, "Export failed: " .. tostring(err)
    end
    return true, path
end

function Storage.importBackup(rawPath, keepMode)
    local path = Storage.resolvePath(rawPath)
    if not noctalia.fileExists(path) then
        return false, "File not found: " .. path
    end
    local raw, rerr = noctalia.readFile(path)
    if not raw or raw == "" then
        return false, "Could not read file: " .. tostring(rerr or "empty")
    end
    if #raw > Storage.MAX_IMPORT_BYTES then
        return false, "Backup file is too large (max 4 MB)."
    end

    local ok, parsed = pcall(noctalia.json.decode, raw)
    if not ok or type(parsed) ~= "table" then
        return false, "Invalid JSON file."
    end

    local candidate = nil
    if parsed.format == Storage.BACKUP_FORMAT and type(parsed.state) == "table" then
        candidate = parsed.state
    elseif type(parsed.columns) == "table" and type(parsed.cards) == "table" then
        -- Also allow importing a raw state.json directly
        candidate = parsed
    else
        return false, "Not a valid FocusBoard backup file."
    end

    -- Snapshot current state before overwriting
    local curPath = statePath()
    if curPath and noctalia.fileExists(curPath) then
        local curRaw = noctalia.readFile(curPath)
        if curRaw and curRaw ~= "" then
            atomicWrite(noctalia.pluginDataDir() .. "/state.pre_import.json", curRaw)
        end
    end

    local validated = Model.ensureSchema(candidate)
    Storage.save(validated, keepMode)
    return true, validated
end

return Storage
