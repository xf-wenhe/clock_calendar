# Mini Clock Layout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the 260×260 mini clock legible, with one time, one date, grouped controls, and transparent rounded corners.

**Architecture:** Keep `ClockWidget` responsible for drawing and ticking the analog clock. Add optional flags to hide its existing chips in mini mode. Make `_MiniView` own the compact toolbar and date, and arrange all three regions vertically.

**Tech Stack:** Flutter, Dart, `window_manager`.

---

### Task 1: Make clock chips optional

**Files:**
- Modify: `lib/widgets/clock_widget.dart`

- [x] Add `showTimeChip` and `showDateChip` constructor arguments, both defaulting to `true`.
- [x] Render the existing top and bottom `Positioned` chips only when their respective flag is true.
- [x] Keep the default full-window appearance unchanged.

### Task 2: Rebuild the mini window layout

**Files:**
- Modify: `lib/main.dart`

- [x] Convert `_MiniView` to stateful and update one shared `DateTime` every second.
- [x] Use a vertical layout: compact top row with digital time and grouped close/expand buttons, expanded analog clock with both internal chips hidden, and one bottom date pill.
- [x] Pass the shared date into `_MiniDateChip` so its text stays current.
- [x] Remove the translucent white border from the mini background while retaining `ClipRRect` and the transparent window.
- [x] Keep the 260×260 size and existing drag, close, expand, and window behavior.

### Task 3: Check the result

**Files:**
- Review: `lib/main.dart`
- Review: `lib/widgets/clock_widget.dart`

- [x] Confirm by source review that full-window mode retains its default time/date chips.
- [x] Confirm the mini layout visually after restarting the application: one analog dial, one digital time, and one date remain visible.
- [x] Confirm the mini background keeps rounded transparent corners; the native window region clips the corners over a high contrast test surface.
- [x] Do not run automated tests unless requested.

Runtime visual verification passed in the Windows Release build on 2026-12-13.
