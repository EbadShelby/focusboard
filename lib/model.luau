--!nonstrict
-- FocusBoard domain model: schema, Kanban columns/cards/subtasks/tags,
-- Today's Focus pinning, recurring daily habits, streaks, activity log, and midnight rollover.

local Model = {}

Model.SCHEMA_VERSION = 1
Model.MAX_PINNED_FOCUS = 3
Model.CARD_WEIGHT = 2
Model.SUBTASK_WEIGHT = 1
Model.HABIT_WEIGHT = 1

Model.TAG_TONES = {
    { id = "primary",   label = "Primary",   fill = "primary/0.18",    border = "primary/0.40",         text = "primary",            swatch = "primary" },
    { id = "secondary", label = "Secondary", fill = "secondary/0.18",  border = "secondary/0.40",       text = "secondary",          swatch = "secondary" },
    { id = "tertiary",  label = "Tertiary",  fill = "tertiary/0.18",   border = "tertiary/0.40",        text = "tertiary",           swatch = "tertiary" },
    { id = "error",     label = "Alert",     fill = "error/0.18",      border = "error/0.40",           text = "error",              swatch = "error" },
    { id = "neutral",   label = "Muted",     fill = "on_surface/0.10", border = "outline_variant/0.50", text = "on_surface_variant", swatch = "on_surface_variant" },
}

local TAG_TONE_MAP = {}
for _, tone in ipairs(Model.TAG_TONES) do
    TAG_TONE_MAP[tone.id] = tone
end

function Model.normalizeTagColor(color)
    if type(color) == "string" and TAG_TONE_MAP[color] then
        return color
    end
    return "primary"
end

function Model.tagStyle(tagOrColor)
    local key = type(tagOrColor) == "table" and tagOrColor.color or tagOrColor
    return TAG_TONE_MAP[Model.normalizeTagColor(key)] or Model.TAG_TONES[1]
end

local idSeq = 0

function Model.newId(prefix)
    idSeq += 1
    local ts = (noctalia and noctalia.nowMs and noctalia.nowMs()) or (os.time() * 1000)
    return string.format("%s_%x_%d", prefix, ts, idSeq)
end

function Model.trim(s)
    if type(s) ~= "string" then
        return ""
    end
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- Date helpers using noon anchors to stay immune to DST transitions.
function Model.nowSec()
    return os.time()
end

function Model.noonForTimestamp(ts)
    local t = os.date("*t", ts or os.time())
    return os.time({
        year = t.year,
        month = t.month,
        day = t.day,
        hour = 12,
        min = 0,
        sec = 0,
    })
end

function Model.todayKey(ts)
    return os.date("%Y-%m-%d", Model.noonForTimestamp(ts))
end

function Model.isoWeekday(ts)
    local t = os.date("*t", Model.noonForTimestamp(ts))
    return ((t.wday + 5) % 7) + 1 -- 1=Mon .. 7=Sun
end

function Model.parseDateKey(key)
    if type(key) ~= "string" then
        return nil
    end
    local y, m, d = string.match(key, "^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then
        return nil
    end
    return os.time({
        year = tonumber(y),
        month = tonumber(m),
        day = tonumber(d),
        hour = 12,
        min = 0,
        sec = 0,
    })
end

function Model.daysBetween(fromKey, toKey)
    local a = Model.parseDateKey(fromKey)
    local b = Model.parseDateKey(toKey)
    if not a or not b then
        return 0
    end
    return math.floor((b - a) / 86400 + 0.5)
end

function Model.formatAge(sinceSec, nowSec)
    if type(sinceSec) ~= "number" or sinceSec <= 0 then
        return nil
    end
    local diff = math.max(0, (nowSec or Model.nowSec()) - sinceSec)
    if diff < 3600 then
        local mins = math.floor(diff / 60)
        if mins < 5 then
            return nil
        end
        return tostring(mins) .. "m"
    elseif diff < 86400 then
        return tostring(math.floor(diff / 3600)) .. "h"
    else
        return tostring(math.floor(diff / 86400)) .. "d"
    end
end

function Model.formatDayLabel(dateKey)
    local ts = Model.parseDateKey(dateKey)
    if not ts then
        return tostring(dateKey or "")
    end
    return os.date("%a, %b %d, %Y", ts)
end

function Model.formatTime(ts)
    if type(ts) ~= "number" or ts <= 0 then
        return ""
    end
    return os.date("%H:%M", ts)
end

function Model.normalizeDays(days)
    local seen = {}
    local out = {}
    if type(days) == "table" then
        for _, d in ipairs(days) do
            local n = tonumber(d)
            if n and n >= 1 and n <= 7 then
                n = math.floor(n)
                if not seen[n] then
                    seen[n] = true
                    out[#out + 1] = n
                end
            end
        end
    end
    table.sort(out)
    if #out == 0 then
        return { 1, 2, 3, 4, 5, 6, 7 }
    end
    return out
end

function Model.isHabitActiveOnDay(habit, isoDay)
    local days = habit and habit.days
    if type(days) ~= "table" or #days == 0 then
        return true
    end
    for _, d in ipairs(days) do
        if d == isoDay then
            return true
        end
    end
    return false
end

function Model.isHabitActiveToday(habit, ts)
    return Model.isHabitActiveOnDay(habit, Model.isoWeekday(ts))
end

function Model.daysScheduleLabel(days)
    local norm = Model.normalizeDays(days)
    if #norm == 7 then
        return "Every day"
    end
    if #norm == 5 and norm[1] == 1 and norm[5] == 5 then
        return "Weekdays"
    end
    if #norm == 2 and norm[1] == 6 and norm[2] == 7 then
        return "Weekends"
    end
    local names = { "M", "T", "W", "T", "F", "S", "S" }
    local parts = {}
    for _, d in ipairs(norm) do
        parts[#parts + 1] = names[d] or "?"
    end
    return table.concat(parts, " ")
end

-- Default initial state
function Model.newState()
    local today = Model.todayKey()
    return {
        schemaVersion = Model.SCHEMA_VERSION,
        rev = 1,
        lastDate = today,
        motto = "",
        tags = {
            { id = "tag_work", name = "WORK", color = "primary" },
            { id = "tag_personal", name = "PERSONAL", color = "primary" },
        },
        columns = {
            { id = "col_todo", name = "TODO", role = "normal", wipLimit = 0 },
            { id = "col_doing", name = "DOING", role = "doing", wipLimit = 0 },
            { id = "col_done", name = "DONE", role = "done", wipLimit = 0 },
        },
        cards = {},
        habits = {},
        activity = {},
    }
end

local function normalizeRole(role)
    if role == "doing" or role == "done" then
        return role
    end
    return "normal"
end

function Model.ensureSchema(raw)
    if type(raw) ~= "table" then
        return Model.newState(), true
    end
    local migrated = false
    local st = raw

    if st.schemaVersion ~= Model.SCHEMA_VERSION then
        st.schemaVersion = Model.SCHEMA_VERSION
        migrated = true
    end
    if type(st.rev) ~= "number" then
        st.rev = 1
        migrated = true
    end
    if type(st.lastDate) ~= "string" or not Model.parseDateKey(st.lastDate) then
        st.lastDate = Model.todayKey()
        migrated = true
    end
    if type(st.motto) ~= "string" then
        st.motto = ""
        migrated = true
    end

    if type(st.tags) ~= "table" then
        st.tags = Model.newState().tags
        migrated = true
    else
        local cleanTags = {}
        local seenTag = {}
        for _, tag in ipairs(st.tags) do
            if type(tag) == "table" and type(tag.id) == "string" and tag.id ~= "" and not seenTag[tag.id] then
                seenTag[tag.id] = true
                local name = Model.trim(tag.name)
                if name ~= "" then
                    local normColor = Model.normalizeTagColor(tag.color)
                    if normColor ~= tag.color then
                        migrated = true
                    end
                    cleanTags[#cleanTags + 1] = {
                        id = tag.id,
                        name = name,
                        color = normColor,
                    }
                end
            end
        end
        st.tags = cleanTags
    end

    if type(st.columns) ~= "table" or #st.columns == 0 then
        st.columns = Model.newState().columns
        migrated = true
    else
        local cleanCols = {}
        local seenCol = {}
        for _, col in ipairs(st.columns) do
            if type(col) == "table" and type(col.id) == "string" and col.id ~= "" and not seenCol[col.id] then
                seenCol[col.id] = true
                local name = Model.trim(col.name)
                cleanCols[#cleanCols + 1] = {
                    id = col.id,
                    name = name ~= "" and name or "Column",
                    role = normalizeRole(col.role),
                    wipLimit = math.max(0, math.floor(tonumber(col.wipLimit) or 0)),
                }
            end
        end
        if #cleanCols == 0 then
            cleanCols = Model.newState().columns
            migrated = true
        end
        st.columns = cleanCols
    end

    local colById = {}
    for _, col in ipairs(st.columns) do
        colById[col.id] = col
    end
    local fallbackColId = st.columns[1].id

    if type(st.cards) ~= "table" then
        st.cards = {}
        migrated = true
    else
        local cleanCards = {}
        local seenCard = {}
        local now = Model.nowSec()
        for i, card in ipairs(st.cards) do
            if type(card) == "table" and type(card.id) == "string" and card.id ~= "" and not seenCard[card.id] then
                seenCard[card.id] = true
                local colId = colById[card.columnId] and card.columnId or fallbackColId
                local subs = {}
                if type(card.subtasks) == "table" then
                    for _, sub in ipairs(card.subtasks) do
                        if type(sub) == "table" and type(sub.id) == "string" and sub.id ~= "" then
                            local subTitle = Model.trim(sub.title)
                            if subTitle ~= "" then
                                subs[#subs + 1] = {
                                    id = sub.id,
                                    title = subTitle,
                                    done = sub.done == true,
                                    doneDay = type(sub.doneDay) == "string" and sub.doneDay or nil,
                                }
                            end
                        end
                    end
                end
                local tagIds = {}
                if type(card.tagIds) == "table" then
                    for _, tid in ipairs(card.tagIds) do
                        if type(tid) == "string" and tid ~= "" then
                            tagIds[#tagIds + 1] = tid
                        end
                    end
                end
                local title = Model.trim(card.title)
                if title == "" then
                    title = "Untitled"
                end
                cleanCards[#cleanCards + 1] = {
                    id = card.id,
                    columnId = colId,
                    order = tonumber(card.order) or i,
                    title = title,
                    notes = type(card.notes) == "string" and card.notes or "",
                    tagIds = tagIds,
                    subtasks = subs,
                    pinnedForDay = type(card.pinnedForDay) == "string" and card.pinnedForDay or nil,
                    createdAt = tonumber(card.createdAt) or now,
                    enteredColumnAt = tonumber(card.enteredColumnAt) or now,
                    completedAt = tonumber(card.completedAt) or nil,
                    completedDay = type(card.completedDay) == "string" and card.completedDay or nil,
                    archived = card.archived == true,
                }
            end
        end
        st.cards = cleanCards
    end

    if type(st.habits) ~= "table" then
        st.habits = {}
        migrated = true
    else
        local cleanHabits = {}
        local seenHabit = {}
        for i, h in ipairs(st.habits) do
            if type(h) == "table" and type(h.id) == "string" and h.id ~= "" and not seenHabit[h.id] then
                seenHabit[h.id] = true
                local title = Model.trim(h.title)
                if title ~= "" then
                    cleanHabits[#cleanHabits + 1] = {
                        id = h.id,
                        title = title,
                        order = tonumber(h.order) or i,
                        days = Model.normalizeDays(h.days),
                        completedToday = h.completedToday == true,
                        streak = math.max(0, math.floor(tonumber(h.streak) or 0)),
                        bestStreak = math.max(0, math.floor(tonumber(h.bestStreak) or 0)),
                        lastCompletedDay = type(h.lastCompletedDay) == "string" and h.lastCompletedDay or nil,
                    }
                end
            end
        end
        table.sort(cleanHabits, function(a, b)
            return (a.order or 0) < (b.order or 0)
        end)
        for i, h in ipairs(cleanHabits) do
            h.order = i
        end
        st.habits = cleanHabits
    end

    if type(st.activity) ~= "table" then
        st.activity = {}
        migrated = true
    else
        local cleanAct = {}
        for dayKey, bucket in pairs(st.activity) do
            if type(dayKey) == "string" and Model.parseDateKey(dayKey) and type(bucket) == "table" and type(bucket.entries) == "table" then
                local entries = {}
                for _, e in ipairs(bucket.entries) do
                    if type(e) == "table" and type(e.key) == "string" and e.key ~= "" then
                        entries[#entries + 1] = {
                            key = e.key,
                            kind = (e.kind == "card" or e.kind == "subtask" or e.kind == "habit") and e.kind or "card",
                            title = type(e.title) == "string" and e.title or "",
                            weight = tonumber(e.weight) or 1,
                            at = tonumber(e.at) or 0,
                            cardId = type(e.cardId) == "string" and e.cardId or nil,
                            habitId = type(e.habitId) == "string" and e.habitId or nil,
                        }
                    end
                end
                if #entries > 0 then
                    cleanAct[dayKey] = { entries = entries }
                end
            end
        end
        st.activity = cleanAct
    end

    return st, migrated
end

-- Activity log helpers (exact sourceKey upsert & rollback so heatmap stays honest)
function Model.recordActivity(state, dayKey, entry)
    if not dayKey or not entry or not entry.key then
        return
    end
    state.activity = state.activity or {}
    local bucket = state.activity[dayKey]
    if not bucket then
        bucket = { entries = {} }
        state.activity[dayKey] = bucket
    end
    for i, existing in ipairs(bucket.entries) do
        if existing.key == entry.key then
            bucket.entries[i] = entry
            return
        end
    end
    bucket.entries[#bucket.entries + 1] = entry
end

function Model.removeActivity(state, dayKey, sourceKey)
    if not state.activity or not sourceKey then
        return
    end
    if dayKey then
        local bucket = state.activity[dayKey]
        if not bucket or type(bucket.entries) ~= "table" then
            return
        end
        for i = #bucket.entries, 1, -1 do
            if bucket.entries[i].key == sourceKey then
                table.remove(bucket.entries, i)
            end
        end
        if #bucket.entries == 0 then
            state.activity[dayKey] = nil
        end
        return
    end
    for dk, bucket in pairs(state.activity) do
        if type(bucket.entries) == "table" then
            for i = #bucket.entries, 1, -1 do
                if bucket.entries[i].key == sourceKey then
                    table.remove(bucket.entries, i)
                end
            end
            if #bucket.entries == 0 then
                state.activity[dk] = nil
            end
        end
    end
end

-- Lookup helpers
function Model.getColumn(state, columnId)
    for i, col in ipairs(state.columns) do
        if col.id == columnId then
            return col, i
        end
    end
    return nil, nil
end

function Model.findColumnByRole(state, role)
    for _, col in ipairs(state.columns) do
        if col.role == role then
            return col
        end
    end
    return nil
end

function Model.findColumnByName(state, name)
    local needle = string.lower(Model.trim(name))
    if needle == "" then
        return nil
    end
    for _, col in ipairs(state.columns) do
        if string.lower(col.name) == needle or col.role == needle then
            return col
        end
    end
    return nil
end

function Model.countColumnsWithRole(state, role)
    local n = 0
    for _, col in ipairs(state.columns) do
        if col.role == role then
            n += 1
        end
    end
    return n
end

function Model.getCard(state, cardId)
    for i, card in ipairs(state.cards) do
        if card.id == cardId then
            return card, i
        end
    end
    return nil, nil
end

function Model.getTag(state, tagId)
    for i, tag in ipairs(state.tags) do
        if tag.id == tagId then
            return tag, i
        end
    end
    return nil, nil
end

function Model.findTagByName(state, name)
    local needle = string.lower(Model.trim(name))
    if needle == "" then
        return nil
    end
    for _, tag in ipairs(state.tags) do
        if string.lower(tag.name) == needle then
            return tag
        end
    end
    return nil
end

function Model.getHabit(state, habitId)
    for i, h in ipairs(state.habits) do
        if h.id == habitId then
            return h, i
        end
    end
    return nil, nil
end

function Model.cardMatchesFilter(state, card, query, tagId)
    if tagId and tagId ~= "" then
        local found = false
        for _, tid in ipairs(card.tagIds or {}) do
            if tid == tagId then
                found = true
                break
            end
        end
        if not found then
            return false
        end
    end
    local q = string.lower(Model.trim(query))
    if q == "" then
        return true
    end
    if string.find(string.lower(card.title or ""), q, 1, true) then
        return true
    end
    if string.find(string.lower(card.notes or ""), q, 1, true) then
        return true
    end
    for _, tid in ipairs(card.tagIds or {}) do
        local tag = Model.getTag(state, tid)
        if tag and string.find(string.lower(tag.name), q, 1, true) then
            return true
        end
    end
    for _, sub in ipairs(card.subtasks or {}) do
        if string.find(string.lower(sub.title or ""), q, 1, true) then
            return true
        end
    end
    return false
end

function Model.cardsInColumn(state, columnId, query, tagId)
    local list = {}
    for _, card in ipairs(state.cards) do
        if not card.archived and card.columnId == columnId then
            if Model.cardMatchesFilter(state, card, query, tagId) then
                list[#list + 1] = card
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.order or 0) ~= (b.order or 0) then
            return (a.order or 0) < (b.order or 0)
        end
        return (a.createdAt or 0) < (b.createdAt or 0)
    end)
    return list
end

local function renumberColumn(state, columnId)
    local list = Model.cardsInColumn(state, columnId)
    for i, card in ipairs(list) do
        card.order = i
    end
end

function Model.subtaskProgress(card)
    local subs = card and card.subtasks or {}
    local total = #subs
    local done = 0
    for _, sub in ipairs(subs) do
        if sub.done then
            done += 1
        end
    end
    return done, total
end

function Model.isCardDone(state, card)
    local col = Model.getColumn(state, card.columnId)
    return col ~= nil and col.role == "done"
end

function Model.isCardDoing(state, card)
    local col = Model.getColumn(state, card.columnId)
    return col ~= nil and col.role == "doing"
end

-- Column operations
function Model.addColumn(state, name, role)
    local clean = Model.trim(name)
    if clean == "" then
        return nil
    end
    local col = {
        id = Model.newId("col"),
        name = clean,
        role = normalizeRole(role),
        wipLimit = 0,
    }
    state.columns[#state.columns + 1] = col
    return col
end

function Model.renameColumn(state, columnId, name)
    local col = Model.getColumn(state, columnId)
    local clean = Model.trim(name)
    if not col or clean == "" then
        return false
    end
    col.name = clean
    return true
end

function Model.setColumnRole(state, columnId, role)
    local col = Model.getColumn(state, columnId)
    if not col then
        return false
    end
    local nextRole = normalizeRole(role)
    if col.role == nextRole then
        return false
    end
    if col.role == "done" and nextRole ~= "done" and Model.countColumnsWithRole(state, "done") <= 1 then
        return false, "last_done"
    end
    col.role = nextRole
    return true
end

function Model.setColumnWip(state, columnId, wipLimit)
    local col = Model.getColumn(state, columnId)
    if not col then
        return false
    end
    col.wipLimit = math.max(0, math.min(20, math.floor(tonumber(wipLimit) or 0)))
    return true
end

function Model.moveColumn(state, columnId, delta)
    local _, idx = Model.getColumn(state, columnId)
    if not idx then
        return false
    end
    local target = idx + delta
    if target < 1 or target > #state.columns then
        return false
    end
    state.columns[idx], state.columns[target] = state.columns[target], state.columns[idx]
    return true
end

function Model.deleteColumn(state, columnId, deleteCards)
    local col, idx = Model.getColumn(state, columnId)
    if not col or #state.columns <= 1 then
        return false, "only_column"
    end
    if col.role == "done" and Model.countColumnsWithRole(state, "done") <= 1 then
        return false, "last_done"
    end
    local cards = Model.cardsInColumn(state, columnId)
    if #cards > 0 and not deleteCards then
        return false, "not_empty"
    end
    -- Delete active cards inside this column; keep archived cards detached safely on fallback column
    local fallbackId = (idx > 1) and state.columns[idx - 1].id or state.columns[idx + 1].id
    for i = #state.cards, 1, -1 do
        local c = state.cards[i]
        if c.columnId == columnId then
            if c.archived then
                c.columnId = fallbackId
            else
                table.remove(state.cards, i)
            end
        end
    end
    table.remove(state.columns, idx)
    return true
end

-- Card operations
function Model.addCard(state, columnId, title, tagIds)
    local clean = Model.trim(title)
    if clean == "" then
        return nil
    end
    local col = Model.getColumn(state, columnId) or state.columns[1]
    if not col then
        return nil
    end
    local existing = Model.cardsInColumn(state, col.id)
    local now = Model.nowSec()
    local today = Model.todayKey(now)
    local card = {
        id = Model.newId("card"),
        columnId = col.id,
        order = #existing + 1,
        title = clean,
        notes = "",
        tagIds = {},
        subtasks = {},
        pinnedForDay = nil,
        createdAt = now,
        enteredColumnAt = now,
        completedAt = (col.role == "done") and now or nil,
        completedDay = (col.role == "done") and today or nil,
        archived = false,
    }
    if type(tagIds) == "table" then
        for _, tid in ipairs(tagIds) do
            if Model.getTag(state, tid) then
                card.tagIds[#card.tagIds + 1] = tid
            end
        end
    end
    state.cards[#state.cards + 1] = card
    if col.role == "done" then
        Model.recordActivity(state, today, {
            key = "card:" .. card.id,
            kind = "card",
            title = card.title,
            weight = Model.CARD_WEIGHT,
            at = now,
            cardId = card.id,
        })
    end
    return card
end

function Model.renameCard(state, cardId, title)
    local card = Model.getCard(state, cardId)
    local clean = Model.trim(title)
    if not card or clean == "" then
        return false
    end
    card.title = clean
    if card.completedDay then
        local bucket = state.activity[card.completedDay]
        if bucket and bucket.entries then
            local key = "card:" .. card.id
            for _, e in ipairs(bucket.entries) do
                if e.key == key then
                    e.title = clean
                end
            end
        end
    end
    return true
end

function Model.setCardNotes(state, cardId, notes)
    local card = Model.getCard(state, cardId)
    if not card then
        return false
    end
    card.notes = type(notes) == "string" and notes or ""
    return true
end

function Model.toggleCardTag(state, cardId, tagId)
    local card = Model.getCard(state, cardId)
    if not card or not Model.getTag(state, tagId) then
        return false
    end
    card.tagIds = card.tagIds or {}
    for i, tid in ipairs(card.tagIds) do
        if tid == tagId then
            table.remove(card.tagIds, i)
            return true
        end
    end
    card.tagIds[#card.tagIds + 1] = tagId
    return true
end

function Model.moveCard(state, cardId, targetColId, slotIndex)
    local card = Model.getCard(state, cardId)
    local targetCol = Model.getColumn(state, targetColId)
    if not card or not targetCol then
        return false
    end
    local prevColId = card.columnId
    local prevCol = Model.getColumn(state, prevColId)
    local wasDone = prevCol ~= nil and prevCol.role == "done"
    local isNowDone = targetCol.role == "done"
    local now = Model.nowSec()
    local today = Model.todayKey(now)

    -- Compute ordered sibling list in target column (excluding moving card)
    local siblings = {}
    for _, c in ipairs(Model.cardsInColumn(state, targetColId)) do
        if c.id ~= card.id then
            siblings[#siblings + 1] = c
        end
    end

    local insertPos = #siblings + 1
    if type(slotIndex) == "number" then
        -- slotIndex is 1-based pre-removal position in the visual list
        local rawList = Model.cardsInColumn(state, targetColId)
        local origPos = nil
        for i, c in ipairs(rawList) do
            if c.id == card.id then
                origPos = i
                break
            end
        end
        local adjusted = slotIndex
        if origPos and prevColId == targetColId and slotIndex > origPos then
            adjusted = slotIndex - 1
        end
        insertPos = math.max(1, math.min(#siblings + 1, adjusted))
    end

    card.columnId = targetColId
    card.archived = false
    table.insert(siblings, insertPos, card)
    for i, c in ipairs(siblings) do
        c.order = i
    end

    if prevColId ~= targetColId then
        renumberColumn(state, prevColId)
        card.enteredColumnAt = now
    end

    -- Honest activity log tracking
    if not wasDone and isNowDone then
        card.completedAt = now
        card.completedDay = today
        Model.recordActivity(state, today, {
            key = "card:" .. card.id,
            kind = "card",
            title = card.title,
            weight = Model.CARD_WEIGHT,
            at = now,
            cardId = card.id,
        })
    elseif wasDone and not isNowDone then
        if card.completedDay then
            Model.removeActivity(state, card.completedDay, "card:" .. card.id)
        else
            Model.removeActivity(state, nil, "card:" .. card.id)
        end
        card.completedAt = nil
        card.completedDay = nil
    end

    return true, { prevColId = prevColId, wasDone = wasDone, isNowDone = isNowDone }
end

function Model.shiftCard(state, cardId, delta)
    local card = Model.getCard(state, cardId)
    if not card or card.archived then
        return false
    end
    local list = Model.cardsInColumn(state, card.columnId)
    local idx = nil
    for i, c in ipairs(list) do
        if c.id == cardId then
            idx = i
            break
        end
    end
    if not idx then
        return false
    end
    local target = idx + delta
    if target < 1 or target > #list then
        return false
    end
    list[idx], list[target] = list[target], list[idx]
    for i, c in ipairs(list) do
        c.order = i
    end
    return true
end

function Model.deleteCard(state, cardId)
    local card, idx = Model.getCard(state, cardId)
    if not card then
        return nil
    end
    local colId = card.columnId
    -- Keep past completed history intact if already archived; remove if active and deleted today
    if not card.archived and card.completedDay == Model.todayKey() then
        Model.removeActivity(state, card.completedDay, "card:" .. card.id)
    end
    table.remove(state.cards, idx)
    renumberColumn(state, colId)
    return card
end

-- Subtask operations
function Model.addSubtask(state, cardId, title)
    local card = Model.getCard(state, cardId)
    local clean = Model.trim(title)
    if not card or clean == "" then
        return nil
    end
    card.subtasks = card.subtasks or {}
    local sub = {
        id = Model.newId("sub"),
        title = clean,
        done = false,
        doneDay = nil,
    }
    card.subtasks[#card.subtasks + 1] = sub
    return sub
end

function Model.renameSubtask(state, cardId, subtaskId, title)
    local card = Model.getCard(state, cardId)
    local clean = Model.trim(title)
    if not card or clean == "" then
        return false
    end
    for _, sub in ipairs(card.subtasks or {}) do
        if sub.id == subtaskId then
            sub.title = clean
            if sub.done and sub.doneDay then
                local bucket = state.activity[sub.doneDay]
                local key = "sub:" .. card.id .. ":" .. sub.id
                if bucket and bucket.entries then
                    for _, e in ipairs(bucket.entries) do
                        if e.key == key then
                            e.title = card.title .. " — " .. clean
                        end
                    end
                end
            end
            return true
        end
    end
    return false
end

function Model.setSubtaskDone(state, cardId, subtaskId, done)
    local card = Model.getCard(state, cardId)
    if not card then
        return false
    end
    local now = Model.nowSec()
    local today = Model.todayKey(now)
    for _, sub in ipairs(card.subtasks or {}) do
        if sub.id == subtaskId then
            local nextDone = (done == true)
            if sub.done == nextDone then
                return false
            end
            local sourceKey = "sub:" .. card.id .. ":" .. sub.id
            sub.done = nextDone
            if nextDone then
                sub.doneDay = today
                Model.recordActivity(state, today, {
                    key = sourceKey,
                    kind = "subtask",
                    title = card.title .. " — " .. sub.title,
                    weight = Model.SUBTASK_WEIGHT,
                    at = now,
                    cardId = card.id,
                })
            else
                Model.removeActivity(state, sub.doneDay, sourceKey)
                sub.doneDay = nil
            end
            return true
        end
    end
    return false
end

function Model.deleteSubtask(state, cardId, subtaskId)
    local card = Model.getCard(state, cardId)
    if not card then
        return false
    end
    for i, sub in ipairs(card.subtasks or {}) do
        if sub.id == subtaskId then
            if sub.done and sub.doneDay == Model.todayKey() then
                Model.removeActivity(state, sub.doneDay, "sub:" .. card.id .. ":" .. sub.id)
            end
            table.remove(card.subtasks, i)
            return true
        end
    end
    return false
end

-- Today's Focus pinning (1-3 Kanban cards)
function Model.pinnedFocusCards(state, keepMode)
    local today = Model.todayKey()
    local out = {}
    for _, card in ipairs(state.cards) do
        if card.pinnedForDay ~= nil then
            local match = (keepMode == "keep") or (card.pinnedForDay == today)
            if match and (not card.archived or card.completedDay == today) then
                out[#out + 1] = card
            end
        end
    end
    table.sort(out, function(a, b)
        local aDone = Model.isCardDone(state, a) and 1 or 0
        local bDone = Model.isCardDone(state, b) and 1 or 0
        if aDone ~= bDone then
            return aDone < bDone
        end
        return (a.enteredColumnAt or 0) < (b.enteredColumnAt or 0)
    end)
    return out
end

function Model.isCardPinned(card, keepMode)
    if not card or card.pinnedForDay == nil then
        return false
    end
    if keepMode == "keep" then
        return true
    end
    return card.pinnedForDay == Model.todayKey()
end

function Model.togglePinFocus(state, cardId, keepMode)
    local card = Model.getCard(state, cardId)
    if not card or card.archived then
        return false, "not_found"
    end
    if Model.isCardPinned(card, keepMode) then
        card.pinnedForDay = nil
        return true, "unpinned"
    end
    local pinned = Model.pinnedFocusCards(state, keepMode)
    if #pinned >= Model.MAX_PINNED_FOCUS then
        return false, "limit"
    end
    card.pinnedForDay = Model.todayKey()
    return true, "pinned"
end

-- Archive & Restore DONE cards
function Model.archiveDoneCards(state, maxAgeDays)
    local today = Model.todayKey()
    local archivedCount = 0
    for _, card in ipairs(state.cards) do
        if not card.archived and Model.isCardDone(state, card) then
            local shouldArchive = false
            if maxAgeDays == nil or maxAgeDays <= 0 then
                shouldArchive = true
            else
                local doneDay = card.completedDay or today
                if Model.daysBetween(doneDay, today) >= maxAgeDays then
                    shouldArchive = true
                end
            end
            if shouldArchive then
                card.archived = true
                if card.pinnedForDay ~= today then
                    card.pinnedForDay = nil
                end
                archivedCount += 1
            end
        end
    end
    return archivedCount
end

function Model.restoreCard(state, cardId)
    local card = Model.getCard(state, cardId)
    if not card then
        return false
    end
    local todoCol = Model.findColumnByRole(state, "normal") or state.columns[1]
    if not todoCol then
        return false
    end
    card.archived = false
    return Model.moveCard(state, card.id, todoCol.id, nil)
end

-- Tag operations
function Model.addTag(state, name, color)
    local clean = Model.trim(name)
    if clean == "" then
        return nil
    end
    local existing = Model.findTagByName(state, clean)
    if existing then
        return existing
    end
    local tag = {
        id = Model.newId("tag"),
        name = clean,
        color = Model.normalizeTagColor(color),
    }
    state.tags[#state.tags + 1] = tag
    return tag
end

function Model.cycleTagColor(state, tagId)
    local tag = Model.getTag(state, tagId)
    if not tag then
        return false
    end
    local cur = Model.normalizeTagColor(tag.color)
    for i, tone in ipairs(Model.TAG_TONES) do
        if tone.id == cur then
            local nextTone = Model.TAG_TONES[(i % #Model.TAG_TONES) + 1]
            tag.color = nextTone.id
            return true
        end
    end
    tag.color = "primary"
    return true
end

function Model.deleteTag(state, tagId)
    local _, idx = Model.getTag(state, tagId)
    if not idx then
        return false
    end
    table.remove(state.tags, idx)
    for _, card in ipairs(state.cards) do
        for i = #(card.tagIds or {}), 1, -1 do
            if card.tagIds[i] == tagId then
                table.remove(card.tagIds, i)
            end
        end
    end
    return true
end

-- Daily Habits
function Model.addHabit(state, title, days)
    local clean = Model.trim(title)
    if clean == "" then
        return nil
    end
    local h = {
        id = Model.newId("hab"),
        title = clean,
        order = #state.habits + 1,
        days = Model.normalizeDays(days),
        completedToday = false,
        streak = 0,
        bestStreak = 0,
        lastCompletedDay = nil,
    }
    state.habits[#state.habits + 1] = h
    return h
end

function Model.updateHabit(state, habitId, title, days)
    local h = Model.getHabit(state, habitId)
    local clean = Model.trim(title)
    if not h or clean == "" then
        return false
    end
    h.title = clean
    if type(days) == "table" then
        h.days = Model.normalizeDays(days)
    end
    return true
end

function Model.shiftHabit(state, habitId, delta)
    local _, idx = Model.getHabit(state, habitId)
    if not idx then
        return false
    end
    local target = idx + delta
    if target < 1 or target > #state.habits then
        return false
    end
    state.habits[idx], state.habits[target] = state.habits[target], state.habits[idx]
    for i, h in ipairs(state.habits) do
        h.order = i
    end
    return true
end

function Model.deleteHabit(state, habitId)
    local h, idx = Model.getHabit(state, habitId)
    if not h then
        return false
    end
    if h.completedToday then
        Model.removeActivity(state, Model.todayKey(), "habit:" .. h.id)
    end
    table.remove(state.habits, idx)
    for i, item in ipairs(state.habits) do
        item.order = i
    end
    return true
end

-- Recompute habit streak cleanly from the activity log up to today (skipping scheduled off-days).
function Model.recomputeHabitStreak(state, habit)
    local todayNoon = Model.noonForTimestamp()
    local sourceKey = "habit:" .. habit.id
    local function doneOn(dayKey)
        local bucket = state.activity and state.activity[dayKey]
        if not bucket or type(bucket.entries) ~= "table" then
            return false
        end
        for _, e in ipairs(bucket.entries) do
            if e.key == sourceKey then
                return true
            end
        end
        return false
    end

    local streak = 0
    local todayKey = os.date("%Y-%m-%d", todayNoon)
    local todayDone = doneOn(todayKey)
    if todayDone then
        streak = 1
    end

    -- Walk backward day by day up to 365 days; off-days do not break streak.
    for offset = 1, 365 do
        local ts = todayNoon - (offset * 86400)
        local dk = os.date("%Y-%m-%d", ts)
        local iso = Model.isoWeekday(ts)
        if doneOn(dk) then
            streak += 1
        elseif Model.isHabitActiveOnDay(habit, iso) then
            break
        end
    end

    habit.streak = streak
    if streak > (habit.bestStreak or 0) then
        habit.bestStreak = streak
    end
    return streak
end

function Model.toggleHabit(state, habitId, forceVal)
    local h = Model.getHabit(state, habitId)
    if not h then
        return false
    end
    local nextVal = (forceVal ~= nil) and (forceVal == true) or (not h.completedToday)
    if h.completedToday == nextVal then
        return false
    end
    local now = Model.nowSec()
    local today = Model.todayKey(now)
    local sourceKey = "habit:" .. h.id
    h.completedToday = nextVal
    if nextVal then
        h.lastCompletedDay = today
        Model.recordActivity(state, today, {
            key = sourceKey,
            kind = "habit",
            title = h.title,
            weight = Model.HABIT_WEIGHT,
            at = now,
            habitId = h.id,
        })
    else
        Model.removeActivity(state, today, sourceKey)
    end
    Model.recomputeHabitStreak(state, h)
    return true
end

function Model.findHabitByQuery(state, query)
    local q = string.lower(Model.trim(query))
    if q == "" then
        return nil
    end
    for _, h in ipairs(state.habits) do
        if h.id == query or string.lower(h.title) == q then
            return h
        end
    end
    for _, h in ipairs(state.habits) do
        if string.find(string.lower(h.title), q, 1, true) then
            return h
        end
    end
    return nil
end

function Model.dailyProgress(state)
    local done = 0
    local total = 0
    local todayIso = Model.isoWeekday()
    for _, h in ipairs(state.habits) do
        if Model.isHabitActiveOnDay(h, todayIso) then
            total += 1
            if h.completedToday then
                done += 1
            end
        end
    end
    return done, total
end

function Model.activeDoingCount(state)
    local n = 0
    for _, card in ipairs(state.cards) do
        if not card.archived and Model.isCardDoing(state, card) then
            n += 1
        end
    end
    return n
end

function Model.topPinnedTitle(state, keepMode)
    local pinned = Model.pinnedFocusCards(state, keepMode)
    for _, card in ipairs(pinned) do
        if not Model.isCardDone(state, card) then
            return card.title
        end
    end
    -- Fallback to first card in any DOING column
    for _, col in ipairs(state.columns) do
        if col.role == "doing" then
            local cards = Model.cardsInColumn(state, col.id)
            if #cards > 0 then
                return cards[1].title
            end
        end
    end
    return nil
end

-- Midnight rollover: resets habits, refreshes streaks, auto-archives old DONE cards,
-- and clears/keeps pinned focus cards according to config.
function Model.checkMidnightRollover(state, opts)
    local today = Model.todayKey()
    if state.lastDate == today then
        return false
    end

    opts = opts or {}
    local archiveMode = opts.autoArchive or "midnight"
    local pinnedMode = opts.pinnedMidnight or "clear"

    for _, h in ipairs(state.habits) do
        h.completedToday = false
        Model.recomputeHabitStreak(state, h)
    end

    if archiveMode == "midnight" then
        Model.archiveDoneCards(state, 1)
    elseif archiveMode == "week" then
        Model.archiveDoneCards(state, 7)
    end

    for _, card in ipairs(state.cards) do
        if card.pinnedForDay ~= nil and card.pinnedForDay ~= today then
            if pinnedMode == "clear" or Model.isCardDone(state, card) or card.archived then
                card.pinnedForDay = nil
            end
        end
    end

    state.lastDate = today
    return true
end

return Model
