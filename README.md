# FocusBoard

A clean, zero-dependency productivity hub for Noctalia Shell v5 combining a minimal **TODO / DOING / DONE Kanban board**, **recurring daily habits**, and a **30-week GitHub-style consistency heatmap**.

## Plugin

| Field | Value |
| --- | --- |
| ID | `ebadshelby/focusboard` |
| Entries | Bar widget: `bar`; panel: `panel`; service: `engine` |
| Dependencies | None (100% pure Luau, native Noctalia colors) |

## Features

- **Minimal Kanban Board (`Board` tab):** Clean 3-column `TODO`, `DOING`, and `DONE` workflow.
  - Drag-and-drop cards within and across columns.
  - Soft WIP nudge counter on `DOING` (`2/3`, highlights when exceeded without blocking).
  - Optional task countdown timers (target date & 12-hour time picker with quick presets and relative time remaining like `18h` or `3d`; automatically cleared when dragged to `DONE`).
  - Theme-native category tags (defaulting to your current theme's `primary`, with optional soft color accents), subtask checklists (`1/3`), and Markdown notes.
  - `DONE` cards roll cleanly into Heatmap history (auto-archive at midnight, after 7 days, or manually) so the board never becomes a graveyard.
- **Daily Habits (`Daily & Activity` tab):**
  - Recurring daily habits scheduled by weekday (`Every day`, `Weekdays`, `Weekends`, or custom `M–S`) with midnight auto-reset and off-day-aware streaks.
- **GitHub Consistency Heatmap (`Daily & Activity` tab):**
  - Compact 30-week clickable activity grid with streak KPIs.
  - Honest rollback: unchecking a habit/subtask or moving a card back out of `DONE` removes that completion cleanly.
  - Click any day to inspect every completed card, subtask, and habit—and restore archived cards back to the board with one click.
- **Smart Bar Widget (`bar`):** Shows live `doing · daily` counts, your top active `DOING` task, or a minimal icon. Left-click opens `Board`; right-click jumps straight to `Daily & Activity`.
- **Pure-Luau JSON Backup:** Export and validate/import backups directly from the `⚙` Manage view (saves `state.pre_import.json` before overwriting).

## Settings

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `wip_limit` | `int` | `3` | Default soft WIP limit for `Doing` columns (`0` disables). |
| `auto_archive_done` | `select` | `midnight` | Auto-archive `DONE` cards `midnight`, `week` (7 days), or `manual`. |
| `confirm_delete` | `bool` | `true` | Require confirmation before deleting tasks, habits, or tags. |
| `completion_sound` | `bool` | `true` | Play a subtle completion chime when moving a task to `DONE` or checking off a daily habit. |
| `bar_display` *(widget)* | `select` | `counts` | Bar widget style: `counts`, `doing`, or `icon`. |

## Panel & IPC Commands

Bind to compositor shortcuts or use from the terminal:

```sh
# Toggle FocusBoard panel
noctalia msg panel-toggle ebadshelby/focusboard:panel

# Jump straight to the Daily & Heatmap tab
noctalia msg plugin ebadshelby/focusboard:engine all toggle-daily

# Quick-add a card to TODO (or specify "Title | column | tag")
noctalia msg plugin ebadshelby/focusboard:engine all add "Fix weak humidifier"
noctalia msg plugin ebadshelby/focusboard:engine all add "Turn website live | doing | WORK"

# Mark an active card done by title substring
noctalia msg plugin ebadshelby/focusboard:engine all done "humidifier"

# Toggle a daily habit by title substring
noctalia msg plugin ebadshelby/focusboard:engine all habit "Deep Coding"

# Archive all DONE cards to Heatmap history now
noctalia msg plugin ebadshelby/focusboard:engine all archive-done

# Force a midnight rollover check
noctalia msg plugin ebadshelby/focusboard:engine all reset-daily
```

## Notes

- **Network access:** None. All state is stored locally in `noctalia.pluginDataDir()/state.json`.
- **Heatmap weighting (`All` view):** Daily habit = `1`, Subtask = `1`, Completed Kanban card = `2`.
