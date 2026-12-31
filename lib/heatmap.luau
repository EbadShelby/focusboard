--!nonstrict
-- GitHub-style consistency heatmap data builder and streak metrics.

local Model = require("./model.luau")

local Heatmap = {}

function Heatmap.dayEntries(state, dateKey)
    local bucket = state.activity and state.activity[dateKey]
    if not bucket or type(bucket.entries) ~= "table" then
        return {}, 0
    end
    local out = {}
    local score = 0
    for _, e in ipairs(bucket.entries) do
        out[#out + 1] = e
        score += (tonumber(e.weight) or 1)
    end
    table.sort(out, function(a, b)
        return (a.at or 0) > (b.at or 0)
    end)
    return out, score
end

function Heatmap.scoreToLevel(score, target)
    if score <= 0 then
        return 0
    end
    local cap = math.max(8, tonumber(target) or 8)
    local ratio = score / cap
    if ratio <= 0.25 then
        return 1
    elseif ratio <= 0.55 then
        return 2
    elseif ratio <= 0.90 then
        return 3
    else
        return 4
    end
end

-- Native Noctalia semantic ramp (level 0..4)
Heatmap.LEVEL_FILLS = {
    "on_surface/0.07",
    "primary/0.28",
    "primary/0.48",
    "primary/0.72",
    "primary",
}

-- Fast O(streak) current streak calculation using pure-Lua calendar stepping (zero os.date in loop).
function Heatmap.currentStreak(state)
    local act = state and state.activity
    if type(act) ~= "table" then
        return 0
    end
    local t = os.date("*t")
    local y, m, d = t.year, t.month, t.day
    local streak = 0
    for offset = 0, 364 do
        local key = Model.formatDateKey(y, m, d)
        local bucket = act[key]
        local active = type(bucket) == "table" and type(bucket.entries) == "table" and #bucket.entries > 0
        if active then
            streak += 1
        elseif offset > 0 then
            break
        end
        y, m, d = Model.prevCalendarDay(y, m, d)
    end
    return streak
end

function Heatmap.build(state, numWeeks)
    local weeksCount = numWeeks or 30
    local act = (state and type(state.activity) == "table") and state.activity or {}
    local nowT = os.date("*t")
    local ty, tm, td = nowT.year, nowT.month, nowT.day
    local todayKey = Model.formatDateKey(ty, tm, td)
    local monOffset = (nowT.wday + 5) % 7 -- Mon=0 .. Sun=6
    local totalBackToStart = monOffset + ((weeksCount - 1) * 7)

    -- Precompute scheduled daily habit items per ISO weekday (1=Mon..7=Sun) for adaptive heatmap intensity
    local scheduledByDay = { 0, 0, 0, 0, 0, 0, 0 }
    for _, h in ipairs((state and state.habits) or {}) do
        local itemCount = (type(h.steps) == "table" and #h.steps > 0) and #h.steps or 1
        local days = h.days
        if type(days) == "table" and #days > 0 then
            for i = 1, #days do
                local iso = days[i]
                if iso >= 1 and iso <= 7 then
                    scheduledByDay[iso] += itemCount
                end
            end
        else
            for iso = 1, 7 do
                scheduledByDay[iso] += itemCount
            end
        end
    end

    -- Walk backward to the Monday of the first visible week using pure integer math
    local sy, sm, sd = ty, tm, td
    for _ = 1, totalBackToStart do
        sy, sm, sd = Model.prevCalendarDay(sy, sm, sd)
    end

    local weeks = {}
    local activeDays = 0
    local weekActions = 0
    local totalActions = 0
    local prevMonth = nil
    local shortMonths = Model.SHORT_MONTHS
    local shortDays = Model.SHORT_DAYS
    local cy, cm, cd = sy, sm, sd
    local dayIdx = 0

    for w = 0, weeksCount - 1 do
        local colDays = {}
        local monthLabel = ""
        for d = 0, 6 do
            local key = Model.formatDateKey(cy, cm, cd)
            local isFuture = dayIdx > totalBackToStart
            local isToday = dayIdx == totalBackToStart
            local count = 0
            local score = 0
            local level = -1
            if not isFuture then
                local bucket = act[key]
                local entries = (type(bucket) == "table" and type(bucket.entries) == "table") and bucket.entries or nil
                if entries and #entries > 0 then
                    count = #entries
                    for i = 1, count do
                        score += (tonumber(entries[i].weight) or 1)
                    end
                    activeDays += 1
                    totalActions += count
                    if dayIdx >= (totalBackToStart - 6) then
                        weekActions += count
                    end
                end
                local dayTarget = math.max(8, (scheduledByDay[d + 1] or 0) + 4)
                level = Heatmap.scoreToLevel(score, dayTarget)
            end

            local monStr = shortMonths[cm] or ""
            if d == 0 then
                if monStr ~= prevMonth then
                    monthLabel = monStr
                    prevMonth = monStr
                end
            end

            local tooltip
            if isFuture then
                tooltip = string.format("%s %02d, %d", monStr, cd, cy)
            elseif count == 0 then
                tooltip = string.format("%s, %s %02d · No activity", shortDays[d + 1] or "", monStr, cd)
            else
                local word = (count == 1) and "action" or "actions"
                tooltip = string.format("%s, %s %02d · %d %s", shortDays[d + 1] or "", monStr, cd, count, word)
            end

            colDays[#colDays + 1] = {
                dateKey = key,
                isFuture = isFuture,
                isToday = isToday,
                count = count,
                score = score,
                level = level,
                tooltip = tooltip,
            }
            cy, cm, cd = Model.nextCalendarDay(cy, cm, cd)
            dayIdx += 1
        end
        weeks[#weeks + 1] = {
            monthLabel = monthLabel,
            days = colDays,
        }
    end

    -- Compute current streak (stops at first gap) and best streak over actual active days (O(activeDays))
    local currentStreak = Heatmap.currentStreak(state)
    local bestStreak = currentStreak
    if next(act) ~= nil then
        local activeKeys = {}
        for k, bucket in pairs(act) do
            if type(k) == "string" and type(bucket) == "table" and type(bucket.entries) == "table" and #bucket.entries > 0 then
                activeKeys[#activeKeys + 1] = k
            end
        end
        if #activeKeys > bestStreak then
            table.sort(activeKeys)
            local run = 1
            local prevY, prevM, prevD = nil, nil, nil
            for i = 1, #activeKeys do
                local ys, ms, ds = string.match(activeKeys[i], "^(%d%d%d%d)-(%d%d)-(%d%d)$")
                local y, m, d = tonumber(ys), tonumber(ms), tonumber(ds)
                if y and m and d then
                    if prevY then
                        local ny, nm, nd = Model.nextCalendarDay(prevY, prevM, prevD)
                        if ny == y and nm == m and nd == d then
                            run += 1
                        else
                            run = 1
                        end
                    else
                        run = 1
                    end
                    if run > bestStreak then
                        bestStreak = run
                    end
                    prevY, prevM, prevD = y, m, d
                end
            end
        end
    end

    return {
        weeks = weeks,
        activeDays = activeDays,
        weekActions = weekActions,
        totalActions = totalActions,
        currentStreak = currentStreak,
        bestStreak = bestStreak,
        todayKey = todayKey,
    }
end

return Heatmap
