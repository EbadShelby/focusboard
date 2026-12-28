# FocusBoard

A clean, zero-dependency productivity hub for Noctalia Shell v5 combining a customizable **Kanban board**, **Today's Focus + recurring daily habits**, and a **20-week GitHub-style consistency heatmap**.

## Plugin

| Field | Value |
| --- | --- |
| ID | `ebadshelby/focusboard` |
| Entries | Bar widget: `bar`; panel: `panel`; service: `engine` |
| Dependencies | None (100% pure Luau, native Noctalia colors) |

## Features

- **Customizable Kanban Board (`Board` tab):** Starts with `TODO`, `DOING`, and `DONE`, and lets you add, rename, reorder, or remove columns (`Prep`, `Review`, etc.) with semantic roles (`Normal`, `Doing`, `Done`).
  - Drag-and-drop cards within and across columns.
  - Soft WIP nudge counter on `Doing` columns (`2/3`, highlights when exceeded without blocking).
  - Automatic time-in-column aging badges (`⌛ 19h`, `⌛ 3d`).
  - Color category tags, subtask checklists (`1/3`), Markdown notes, quick search & tag filtering.
  - `DONE` cards roll cleanly into Heatmap history (auto-archive at midnight, after 7 days, or manually) so the board never becomes a graveyard.
- **Today's Focus & Daily Habits (`Daily & Activity` tab):**
  - Pin up to 3 Kanban cards (`★`) into Today's Focus and check them off directly.
  - Recurring daily habits scheduled by weekday (`Every day`, `Weekdays`, `Weekends`, or custom `M–S`) with midnight auto-reset and off-day-aware streaks.
- **GitHub Consistency Heatmap (`Daily & Activity` tab):**
  - 20-week clickable activity grid with `All` / `Tasks` / `Dailies` filter pills and streak KPIs.
  - Honest rollback: unchecking a habit/subtask or moving a card back out of `DONE` removes that completion cleanly.
  - Click any day to inspect every completed card, subtask, and habit—and restore archived cards back to the board with one click.
- **Smart Bar Widget (`bar`):** Shows live `doing · daily` counts, your top pinned focus task, or a minimal icon. Left-click opens `Board`; right-click jumps straight to `Daily & Activity`.
- **Pure-Luau JSON Backup:** Export and validate/import backups directly from the `⚙` Manage view (saves `state.pre_import.json` before overwriting).

## Settings

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `wip_limit` | `int` | `3` | Default soft WIP limit for `Doing` columns (`0` disables). |
| `auto_archive_done` | `select` | `midnight` | Auto-archive `DONE` cards `midnight`, `week` (7 days), or `manual`. |
| `pinned_midnight` | `select` | `clear` | Whether unfinished Today's Focus pins `clear` at midnight or `keep`. |
| `confirm_delete` | `bool` | `true` | Require confirmation before deleting non-empty columns, cards, habits, or tags. |
| `bar_display` *(widget)* | `select` | `counts` | Bar widget style: `counts`, `pinned`, or `icon`. |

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
