# ADR 005 — Quick-settings popouts vs full Settings window boundary

Date: 2026-12-09
Status: accepted

## Context

The Control Center window (`modules/controlcenter/PaneRegistry.qml`) has grown
to 32 registered panes across seven categories (`connections`, `look`, `desktop`,
`sound-alerts`, `devices`, `apps`, `system`), alongside bar popouts
(`modules/bar/popouts/`), quick-toggle drawers (`modules/dashboard/`), and
standalone overlays (`modules/layoutpicker/`, `modules/keybinds/`). Without an
explicit placement rule (`docs/EXPERIENCE_BASELINE.md` §3 lesson 1), daily
state toggles risk drifting into deep settings pages while complex setup forms
risk crowding compact popouts (`HorneroOS/shell#227`).

## Options

1. **Everything in Control Center.** Turns routine per-session actions (Wi-Fi
   selection, Bluetooth toggle, volume/brightness adjustment, media transport)
   into multi-click window navigation.
2. **Duplicate controls across popouts and Control Center.** Creates split
   sources of truth and inconsistent defaults.
3. **Three-tier placement rule (popout/drawer vs Dashboard vs Control Center
   window).** Assign every control a single canonical home by task frequency,
   interaction depth, mutation risk, and whether it changes live session state
   or persisted configuration (`shell.json` / system state).

## Decision

Option 3. Every shell control is placed using four criteria:

| Tier | Surface | Placement rule | Allowed actions |
|---|---|---|---|
| **Quick-settings popout / bar drawer** | `modules/bar/popouts/`, `modules/session/` | High-frequency, single-glance or 1–2 tap session actions (`<= 6` controls, no forms/wizards, low destructive risk) | Read live state, toggle active device/connection/mute/brightness, pick active workspace/layout preset, deep-link to Control Center (`controlCenter open <pane>`) |
| **Live session drawer** | `modules/dashboard/` (`ADR 004`) | Multi-item live session state and in-place operation; zero persisted configuration (`shell.json`) | Media transport, workspace switching/renaming, calendar view, live performance/weather inspection, one-shot session toggles (night/game/record) |
| **Full Settings window** | `modules/controlcenter/` (`PaneRegistry.qml`) | Infrequent setup, multi-step configuration, persisted preferences (`Config`), multi-monitor/input layout, system/privilege mutations (`horneroctl` / `pkexec`), diagnostics, or safety-critical flows | Hardware topology, persisted tuning, theme/palette/personality authoring, privilege-escalated kernel/package/recovery actions, extension trust/install |

### Classification of the 32 registered Control Center panes

- **Connections (`connections`)**: `network` (saved profiles, passwords, adapter details; bar popout handles quick connect/toggle), `bluetooth` (pairing, trust, device details; bar popout handles quick connect/toggle), `vpn` (tunnel configuration and management).
- **Look & feel (`look`)**: `appearance` (themes, palette editor, Chromatic, fonts, transparency, look, atmosphere), `nightlight` (schedule, temperature targets), `accessibility` (cursor size, high contrast, motion reduction, text scale — `HorneroOS/shell#221`), `customisation` (persisted overrides overview and reset), `experience` (per-mode profile tuning and desktop deck composition), `profiles` (workspace snapshots, studio audio, backups).
- **Desktop (`desktop`)**: `taskbar` (bar style, workspace faces, geometry), `layout` (preset documentation + launcher; quick switching lives in `modules/layoutpicker/` per `ADR 003`), `dashboard` (dashboard composition and widget settings), `launcher` (providers, search sizing, file search tuning), `windows` (gaps, borders, compositor focus/rules), `lockscreen` (privacy, fingerprint, idle timeout).
- **Sound & alerts (`sound-alerts`)**: `audio` (device routing, mixer, per-app streams; bar popout handles quick volume/mute), `notifications` (history, DND policy, event sounds, sizing), `osd` (OSD timeout and sizing).
- **Devices (`devices`)**: `displays` (multi-output arrangement, scale, refresh, per-output enable with apply/revert — `HorneroOS/shell#220`), `input` (keyboard layouts, pointer/touchpad, input defaults restore), `keybinds` (searchable binding catalogue and rebinding), `power` (performance profiles, `sched-ext`, battery policy, keep-awake defaults), `capture` (screenshot/recording defaults and backend settings).
- **Apps & assistants (`apps`)**: `companion` (Javi skins, habitat, voice, bindings), `agents` (Agent Center, coding agents, Hermes gateway config), `studio` (creative audio/video workloads), `gaming` (EAC readiness, gaming profiles, launchers), `terminal` (default terminal selection), `extensions` (plugin install, trust/signing consent, rollback, updates).
- **System (`system`)**: `system` (language, system info, diagnostics), `updates` (package upgrades, Kernel Manager, recovery snapshots), `session` (power-menu layout and session keybinds).

### Admission rule for new panes and controls

Any PR proposing a new Control Center pane, bar popout, or settings section
must cite this ADR (`docs/adr/005-quick-settings-vs-settings-window.md`) and
justify its tier:

1. If it edits persisted config, mutates hardware/system policy, or requires
   confirmation/revert (such as `Displays` `#220`, `Accessibility` `#221`, and
   `Input`), it belongs in `PaneRegistry.qml` (never inside a bar popout).
2. If it toggles or switches live session state in 1–2 taps without persisted
   setup, expose it in a bar popout (or Dashboard per `ADR 004`) and link to the
   owning Settings pane for deep configuration.

## Consequences

- `PaneRegistry.qml` remains the single canonical destination registry for
  durable configuration; bar popouts stay fast, compact, and free of setup
  forms.
- `Displays` (`#220`), `Accessibility` (`#221`), and `Input` satisfy this
  placement boundary cleanly: durable hardware/a11y/input settings live in
  Control Center while quick brightness/volume/network/layout switching stays in
  popouts and `layoutpicker`.
- Future Control Center or popout additions are reviewed against the four-axis
  table above rather than ad-hoc placement.
