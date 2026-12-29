# Tidal and Deezer — design

Small change. Approved by Tuna on 2026-12-29.

## Goals

- Tidal and Deezer join the Media group next to Spotify: `apps/tidal` (`cask=tidal`, `app=TIDAL.app`), `apps/deezer` (`cask=deezer`, `app=Deezer.app`), and two options in `apps_media`. The order is Spotify, Tidal, Deezer, VLC.
- Saved answers keep working: no question key changes.
- Both are proven in the VM (the `full` fixture); one that fails there is dropped.

## Non-goals

- YouTube Music. It has no cask that meets the catalog rule.

## Approaches

- **A. Tidal and Deezer only (picked).** Both are plain app casks, so the catalog needs no new code.
- B. Also Homebrew's `ytmdesktop-youtube-music`: disabled on 2026-09-01 because it fails the Gatekeeper check, so it can't be installed.
- C. Also Pear Desktop from its own tap: the cask has no checksum and strips the quarantine flag to get past Gatekeeper, and omamac never weakens a security setting. The catalog would also need tap support for one app.
