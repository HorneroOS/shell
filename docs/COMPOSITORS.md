# Compositor integration

Hornero Shell owns one desktop experience. A compositor backend supplies the
session capabilities that the Shell can use; it does not define Hornero's
visual identity. Backends must report limitations explicitly. A feature that
does not map cleanly stays unavailable until the Shell has a deliberate
interaction for it.

## Current state

The shipped Shell is integrated with Hyprland through Quickshell's native
`Quickshell.Hyprland` module and `services/Hypr.qml`. `services/Compositor.qml`
is the capability-aware boundary for shared UI. Niri currently supplies live
workspace/window events, focus/close/floating/fullscreen actions, workspace
navigation, monitor power, keyboard layout state/switching, and focused-output
routing. It also tracks Niri's native screencast session events and shows a
generic status indicator while a capture session is open; the Shell does not
display the captured target or consuming application. The bar workspace view
and Dashboard window list use these native models. Layer-shell surfaces can
take explicit keyboard focus without using Hyprland's focus-grab object.

The indicator distinguishes an open stream from one currently sending frames.
It is status-only and does not disclose the captured window, output, or
consumer. It does not provide the capture path itself: portal capture still
depends on a running Niri session, PipeWire, and the GNOME ScreenCast portal,
as described in [Niri's screencasting guide](https://niri-wm.github.io/niri/Screencasting.html).

The Niri integration has a passing single-output graphical baseline in the
disposable Hornero QA guest, while keeping backend capability differences
explicit rather than emulating unsupported Hyprland-only features. Several
functions still rely on Hyprland-specific APIs, including output metadata and
brightness targeting, area picking, native window thumbnails, game mode,
lock-state indicators, session startup, and some layout actions. Niri does
not currently report fullscreen state through its event stream, so the Shell
offers the fullscreen action but does not claim fullscreen-state parity.
Multi-output, HiDPI, live OBS capture, notifications, and recovery matrix
coverage remain tracked alongside those capability boundaries.

## Niri session adapter

`services/Niri.qml` uses `niri msg --json event-stream`. Niri sends a complete
initial snapshot and then state changes over one long-lived IPC stream, so the
adapter does not poll. It retains native workspace and window identities and
uses Niri actions for focus, close, fullscreen, and workspace movement.
Commands are passed as argument arrays; user-provided text is never evaluated
by a shell.

The adapter exposes workspace/window state and a deliberately limited
capability map. It does not claim live output metadata, workspace creation or
renaming, Hyprland special workspaces, Hyprland layout controls, native window
thumbnails, fullscreen state, or Quickshell global shortcuts. Niri's
workspaces are dynamic and its columns are not Hyprland's `dwindle`/`master`
layouts; the Layout Picker must offer Niri-appropriate behavior rather than
translating these concepts silently.

## Current graphical evidence

A disposable QEMU guest running Niri v26.04 at 1280×800 passed a repeatable
graphical QA journey with real keyboard and pointer input. It verifies Niri
output and focused-workspace state, the live workspace rail, switching
between workspaces 1 and 2 after a window exists, Kitty as the active native
window, Launcher, Hornero Light, the packaged wallpaper catalogue, Appearance,
Layout Picker, lock/unlock, the ScreenCast portal interface, and a completed
Niri screenshot action. This is single-output baseline acceptance. It does
not certify multiple outputs, HiDPI, actual OBS capture, notification
delivery, session recovery, or every Shell surface. The host Hyprland session
was not changed.

## Backend contract

Before a Shell surface uses a compositor feature, it should query or receive
that capability from the active adapter. The integration boundary is expected
to cover:

| Domain | State/actions | Notes |
| --- | --- | --- |
| Identity | backend ID and capabilities | Never infer support from a package being installed. |
| Workspaces | list, active/focused state, focus, move | Preserve native IDs and activation semantics. |
| Windows | active/list state, focus, close, fullscreen | Thumbnail capture is optional. |
| Outputs | enumerate, focused output, screen mapping | Hotplug and scaling behavior must be stated. |
| Session | launch, lock, idle, screenshot, screencast | Niri alone reports open screencast sessions to the bar; never claim capture-state support for an adapter that does not expose it. |

## Modular facade (M7.2)

`services/Compositor.qml` is a facade delegating to
`services/compositor/{HyprBackend,NiriBackend,MangoBackend,I3Backend,LabwcBackend}.qml`
with canonical `backendId`
(`hyprland|niri|mango|sway|scroll|miracle|labwc|unknown`) and a canonical
`supports(cap)` map (`workspaces`, `tags`, `specialWorkspaces`, `scratchpad`,
`overview`, `windowGeometry`, `focusedWindowRect`, `keyboardLayoutRead`,
`keyboardLayoutSwitch`, `dpms`, `gamma`, `outputManagement`, `windowRules`,
`compositorTuning`, `extWorkspace`). Detection reads `/proc/net/unix` once at
startup (socket hint, never overriding a live Niri/Hyprland session) and then
falls back to liveness-verified env vars (`test -S` / `ps` comm, one-shot, no
polling). Hyprland and Niri keep full parity through their existing services.
Mango, Sway, Scroll, Miracle and labwc currently report structured
`unavailable(cap)` states and fabricate no workspaces or windows until their
IPC streams are wired. Follow-ups: wire Mango dwl-ipc and Quickshell.I3
streams, then gate `DisplaysPane`/`KeybindsPane`/`GameMode`/`AreaPicker` on
the new canonical caps.

Labwc is a future backend candidate. Its `wlr-layer-shell` and
`wlr-foreign-toplevel-management` integration is distinct from Niri's IPC; it
must be implemented and tested against Labwc rather than treated as another
Niri or Hyprland mode.

## Validation gate

A backend is not supported because its config parses or its adapter can read
one IPC response. It must boot as a real session and demonstrate Shell startup,
workspace/window interaction, outputs, portals, screenshots, lock/session
behavior, notifications, settings, and recovery in graphical QA. The product
website and edition metadata must use the same maturity label as that evidence.

## Upstream references

- [Niri IPC and event stream](https://niri-wm.github.io/niri/IPC.html), including
  the [screencast events](https://niri-wm.github.io/niri/niri_ipc/enum.Event.html)
- [Niri workspaces](https://niri-wm.github.io/niri/Workspaces.html)
- [Niri screencasting](https://niri-wm.github.io/niri/Screencasting.html)
- [Labwc integration](https://labwc.github.io/integration.html)

## Streams wired (M7.5 follow-up)

`Quickshell.I3` supplies workspace/monitor models for Sway, Scroll and
MiracleWM through `I3Backend`; it exposes no window list, so window summaries
stay empty rather than fabricated. MangoWC streams run through
`mmsg watch all-clients`/`all-monitors` in `MangoBackend`, started only after
the facade's one-shot socket liveness probe (`live`), with JSON lines
normalised by `services/compositor/streams.js`; unrecognised lines are dropped
and capabilities stay false until a real snapshot arrives, so idle cost is
zero on every other compositor. labwc remains honestly unavailable:
Quickshell 0.3.2 has no `ext-workspace-v1` module, so `LabwcBackend` reports
`ext-workspace-unsupported-by-quickshell` and empty lists while the generic
Wayland toplevel list still supplies window titles. `DisplaysPane`,
`KeybindsPane`, `GameMode`, `AreaPicker` and `IdleMonitors` gate their
compositor-specific paths on the canonical `Compositor.supports(cap)` map.
