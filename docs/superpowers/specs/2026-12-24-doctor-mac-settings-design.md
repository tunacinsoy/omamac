# Mac settings in doctor — design

Small change. Design approved by Tuna on 2026-12-24.

## Why

`omamac doctor` folds the eight macOS settings into "✓ macOS — working", and `--all` lists only the ones answered yes. Someone who wonders whether the Mac sleeps on the charger, or whether the Dock hides, can't see it.

## What

`omamac doctor` (and `--all`) lists all eight settings under "Your Mac settings", after the areas and before the tools and apps:

```
Your Mac settings
    Desktops as workspaces on
    Dock auto-hide off
    Stay awake on charger on
```

In the terminal look it is a sheet of two columns.

- **Live values.** Each row is read from macOS, never from the saved answers. It shows without saved answers too.
- **Four states:** `on`, `off`, `partly on` (some of the setting's switches), `can't read` (macOS refuses, or a value omamac doesn't understand).
- **The health checks and the exit code don't change.** A yes answer that changed is still a ✗; a no answer is never a problem.

## Non-goals

- Mac settings omamac doesn't manage (display sleep, battery sleep).
- Changing a setting from doctor: that is `omamac configure`.

## Approaches

- **A. A list in the default report (picked).** Seen without knowing a flag.
- B. Only in `--all`. Nobody would look there.
- C. The saved answers. Wrong as soon as a setting is changed by hand.

## The builder's calls

- An unset key means macOS's own default. For four keys that default is the value omamac wants (tiled window margins, switching to an app's desktop, Drag Lock off, three-finger drag off): unset counts as on there, and those keys alone never make a setting "partly on".
- Dock cleanup is `off` until omamac has cleaned the Dock (its record exists); after that, Recents back on makes it `partly on`.
- The settings are read once per run, for the checks and the list together.
