# Remote access with Tailscale — design

Small change. Issue #80. Shape agreed with Tuna on 2026-12-12.

## Why

The agents keep running in herdr on the Mac. Tuna wants to keep working with them from a phone (Termius over Tailscale), without carrying the laptop.

## What

- A one-app catalog group, **Remote access**, after Productivity: `apps_remote_access` (multi, like Screen recording) with `Tailscale:tailscale`.
- `apps/tailscale`: `cask=tailscale-app`, `app=Tailscale.app`, `password=yes` (the cask is a pkg), and one `allow=` line naming the manual steps: sign in, allow the VPN configuration, turn on Remote Login.
- `docs/remote-access.md`: the user's steps (Tailscale sign-in, Remote Login, keeping the Mac awake, the phone's Tailscale and SSH client), then connecting and running `herdr`, which attaches to the running session.

## Decided

- A catalog group, not a yes/no question: Tuna asked for "one of those lists", and a group needs no special-casing (Wispr Flow's yes/no needs it in apps, add and doctor).
- Remote Login stays manual. `systemsetup -setremotelogin on` needs sudo and Full Disk Access for the terminal; omamac doesn't ask for either just for this.
- Tailscale SSH isn't used: the Tailscale app for macOS can't serve it. macOS's own OpenSSH (Remote Login) does the SSH.
- Staying awake is pointed to, not set: #76 adds its own setting; whichever merges second links the two in the docs.
- Termius and Blink Shell are named as examples.

## Non-goals

- No change to `~/.ssh`, `/etc/ssh` or SSH auth settings (both are on omamac's never-touch list).
- No doctor check for Remote Login in this change.
- No auto-attach to herdr on SSH login; the user runs `herdr`.

## Tests

- bats: catalog tables, question order, fixtures.
- VM: the `full` fixture installs and uninstalls Tailscale with every other app; its step password limit (9, 6 used) leaves room.
