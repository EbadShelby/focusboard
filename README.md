# FocusBoard

A minimal, zero-dependency productivity hub for Noctalia Shell v5 combining a **TODO / DOING / DONE Kanban board**, **recurring daily habits**, and a **30-week GitHub-style consistency heatmap**.

## Plugin

| Field | Value |
| --- | --- |
| ID | `ebadshelby/focusboard` |
| Entries | Bar widget: `bar`; panel: `panel`; service: `engine` |
| Dependencies | None (100% pure Luau, native Noctalia colors & PipeWire sound) |

## Features

- **Minimal Kanban Boards (`Board` tab):** Clean 3-column `TODO`, `DOING`, and `DONE` workflow with multi-board switching (`+` in header or `⚙` Settings), while sharing your tags, daily habits, and consistency heatmap across all boards.
  - Drag-and-drop tasks within and across columns, quiet ghost `+ Add task` button, soft WIP counter on `DOING`.
  - Inline checkable subtasks directly on the board (toggled on by default in `⚙`), plus full Markdown notes and checklists in Task Detail.
  - Theme-native category tags (defaulting to your active theme's `primary`, with optional soft color accents managed in `⚙`).
  - Countdown timers with local 12-hour date/time picker, `11:59 PM` presets, relative time remaining (`18h`, `3d`), one-shot desktop notification on expiry, and automatic clearing when dragged to `DONE`.
  - `DONE` keeps your top 5 latest completions visible (`Show N more` fold), plays a subtle completion chime, and archives finished tasks into Heatmap history (auto-archive at midnight, after 7 days, or manually).
- **Daily Habits & Consistency Heatmap (`Daily & Activity` tab):**
  - Recurring daily habits scheduled by weekday (`Every day`, `Weekdays`, `Weekends`, or custom `M–S`) with drag-to-reorder, midnight auto-reset, and off-day-aware streaks.
  - Compact 30-week clickable GitHub-style activity heatmap with `STREAK` and `BEST` stats.
  - Click any day to inspect completed tasks, subtasks, and habits (12-hour timestamps) and restore archived tasks back to `TODO` in one click.
- **Settings (`⚙`):** Custom header motto, toggles for **Show subtasks on board**, **Show task count in bar**, and **Completion sound**, Category Tags manager, local Export/Import backup (saves `state.pre_import.json` before overwriting), and **Reset All Data**.
- **Smart Bar Widget (`bar`):** Shows live `doing · daily` counts, your top active `DOING` task, or icon-only, with a rich hover tooltip including **Next Due** countdown. Left-click opens `Board`; right-click jumps straight to `Daily & Activity`.

## Noctalia Plugin Settings

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `wip_limit` | `int` | `3` | Default soft WIP limit on `DOING` (`0` disables). |
| `auto_archive_done` | `select` | `midnight` | Auto-archive `DONE` tasks `midnight`, `week` (7 days), or `manual`. |
| `confirm_delete` | `bool` | `true` | Require confirmation before deleting tasks, habits, or tags. |
| `bar_display` *(widget)* | `select` | `counts` | Bar capsule style: `counts`, `doing`, or `icon`. |

## Panel & IPC Commands

Bind to compositor shortcuts or run from a terminal:

```sh
# Toggle FocusBoard panel
noctalia msg panel-toggle ebadshelby/focusboard:panel

# Jump straight to the Daily & Activity tab
noctalia msg plugin ebadshelby/focusboard:engine all toggle-daily

# Quick-add a task to TODO (or specify "Title | column | tag")
noctalia msg plugin ebadshelby/focusboard:engine all add "Fix weak humidifier"
noctalia msg plugin ebadshelby/focusboard:engine all add "Turn website live | doing | WORK"

# Mark an active task done by title substring
noctalia msg plugin ebadshelby/focusboard:engine all done "humidifier"

# Toggle a daily habit by title substring
noctalia msg plugin ebadshelby/focusboard:engine all habit "Deep Coding"

# Archive all DONE tasks to Heatmap history now
noctalia msg plugin ebadshelby/focusboard:engine all archive-done

# Force a midnight rollover check
noctalia msg plugin ebadshelby/focusboard:engine all reset-daily
```

## Notes

- **Network access:** None. All state is stored locally in `noctalia.pluginDataDir()/state.json`.
- **Heatmap weighting:** Daily habit = `1`, Subtask = `1`, Completed task = `2`. Undoing any action rolls back its exact activity entry.
