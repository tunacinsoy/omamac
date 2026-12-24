# Mac settings in doctor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** `omamac doctor` lists the live state of the eight macOS settings.

**Architecture:** `settings_check` already reads every key of a setting; it also sets the state. Doctor keeps one row per setting and draws them before the tools and apps.

**Tech Stack:** bash 5, gum, bats.

**Spec:** docs/superpowers/specs/2026-12-24-doctor-mac-settings-design.md

## Global Constraints

- States, verbatim: `on`, `off`, `partly on`, `can't read`. Heading: `Your Mac settings`.
- The checks' lines and the exit code stay as they are.

## Review Focus

- A key never set on a fresh Mac: macOS's default decides, not "off".
- Drag Lock off with tap to drag off: `off`, not `partly on`.
- Saved answers missing: the list still shows.
- Reduce motion unreadable: `can't read`, exit code unchanged.
- A setting turned on by hand after a no answer: `on`, no ✗.

### Task 1: The state of a setting

**Files:** Modify `lib/settings.sh` (`settings_check`); Test `test/settings.bats`

**Produces:** `SETTINGS_STATE`, set by `settings_check <answer-key>`; `SETTINGS_MACOS_DEFAULT`, the keys whose wanted value is macOS's default.

- [x] Failing tests: all keys on, none, some, defaults only, refused
- [x] Set `SETTINGS_STATE`; tests pass

### Task 2: The list in doctor

**Files:** Modify `lib/doctor.sh`, `docs/updating.md`, `docs/commands.md`, `README.md`, `PRODUCT.md`; Test `test/doctor.bats`

**Consumes:** `SETTINGS_STATE`. **Produces:** `DOCTOR_SETTINGS` ("name<TAB>state" rows), `doctor_settings_plain`, `doctor_settings_draw`.

- [x] Failing tests: the plain list, the sheet, by-hand change, no saved answers, Dock record
- [x] `doctor_check_settings` checks all eight, reports only the yes answers; draw the rows
- [x] Docs; shellcheck; `test/settings.bats` and `test/doctor.bats`; VM fixtures `bare` and `desktop`
