---
name: "Creative Scan — Design System"
description: "Privacy-first mobile document scanner design system for Flutter (Android & iOS) supporting Light, Dark, and True-Black AMOLED modes."
---

## Overview

**Creative Scan** is an offline-first, privacy-respecting mobile document scanner for Android and iOS. Its visual identity balances **clinical precision** with **calm trustworthiness**: crisp white and deep cobalt-blue surfaces in Light mode, slate-navy layers in Dark mode, and zero-emission `#000000` surfaces in True-Black AMOLED mode.

- **Brand Personality:** Trustworthy, fast, uncluttered, and quietly capable.
- **Target Audience:** Students, professionals, and privacy-conscious mobile users scanning passports, receipts, invoices, and multi-page notes on the go.
- **Design Style:** **Modern Minimalism + Subtle Glassmorphism** — generous breathing room, crisp typographic hierarchy, rounded geometric cards, and translucent frosted-glass navigation/overlay surfaces that keep the focus on the scanned documents themselves.
- **Accessibility & Touch Targets:** Every interactive control (buttons, chips, icon toggles, bottom navigation tabs, and list rows) enforces a minimum **48×48dp** hit target, paired with WCAG AA contrast (>= 4.5:1 for body text, >= 3:1 for large text and UI indicators).

## Colors

The palette anchors on **Cobalt Blue** (`#003FB1` / `#1A56DB`) to communicate reliability and focus without visual noise. Status hues are strictly semantic: Emerald Green for local/offline privacy verification, Amber for pending sync or warnings, and Crimson for destructive actions like Recycle Bin purge or errors.

- **Light Mode:** Airy cool-tinted off-white canvas (`#FAF8FF`) with pure white (`#FFFFFF`) elevated document cards and subtle `#E2E1ED` / `#C3C5D7` hairlines.
- **Dark Mode:** Deep slate-navy canvas (`#11131B`) with stepped neutral containers (`#191B23`, `#1D1F27`, `#282A32`) so light text never halates.
- **True-Black AMOLED Mode (Flutter Handoff):** Dedicated `amoled-*` tokens provide pure `#000000` canvas, `#0A0C12` low containers, `#12151E` cards, and `1px` `#242938` hairline borders for OLED power savings and crisp separation.

```yaml
colors:
  brand-cobalt: "#1A56DB"
  brand-cobalt-glow: "#3B6EF2"
  success: "#0F766E"
  on-success: "#FFFFFF"
  success-container: "#CCFBF1"
  on-success-container: "#115E59"
  warning: "#B45309"
  on-warning: "#FFFFFF"
  warning-container: "#FEF3C7"
  on-warning-container: "#78350F"
  amoled-surface: "#000000"
  amoled-surface-low: "#0A0C12"
  amoled-surface-card: "#12151E"
  amoled-outline: "#242938"
  light:
    primary: "#003FB1"
    on-primary: "#FFFFFF"
    primary-container: "#1A56DB"
    on-primary-container: "#FFFFFF"
    secondary: "#4B5C92"
    on-secondary: "#FFFFFF"
    secondary-container: "#DBE1FF"
    on-secondary-container: "#1B2D61"
    tertiary: "#852B00"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#FFDBCF"
    on-tertiary-container: "#5B1B00"
    error: "#BA1A1A"
    on-error: "#FFFFFF"
    error-container: "#FFDAD6"
    on-error-container: "#93000A"
    background: "#FAF8FF"
    on-background: "#191B23"
    surface: "#FAF8FF"
    surface-dim: "#D9D9E4"
    surface-bright: "#FFFFFF"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#F3F3FE"
    surface-container: "#EDEDF8"
    surface-container-high: "#E7E7F3"
    surface-container-highest: "#E2E1ED"
    on-surface: "#191B23"
    surface-variant: "#DFE1F3"
    on-surface-variant: "#434654"
    outline: "#737686"
    outline-variant: "#C3C5D7"
    inverse-surface: "#2E3039"
    inverse-on-surface: "#F0F0FB"
    inverse-primary: "#B5C4FF"
  dark:
    primary: "#B5C4FF"
    on-primary: "#00297A"
    primary-container: "#1A56DB"
    on-primary-container: "#FFFFFF"
    secondary: "#B5C4FF"
    on-secondary: "#1B2D61"
    secondary-container: "#334479"
    on-secondary-container: "#DBE1FF"
    tertiary: "#FFB59A"
    on-tertiary: "#5B1B00"
    tertiary-container: "#802A00"
    on-tertiary-container: "#FFDBCF"
    error: "#FFB4AB"
    on-error: "#690005"
    error-container: "#93000A"
    on-error-container: "#FFDAD6"
    background: "#11131B"
    on-background: "#E2E1ED"
    surface: "#11131B"
    surface-dim: "#0C0E15"
    surface-bright: "#373941"
    surface-container-lowest: "#0C0E15"
    surface-container-low: "#191B23"
    surface-container: "#1D1F27"
    surface-container-high: "#282A32"
    surface-container-highest: "#33343D"
    on-surface: "#E2E1ED"
    surface-variant: "#434654"
    on-surface-variant: "#C3C5D7"
    outline: "#8D90A0"
    outline-variant: "#434654"
    inverse-surface: "#E2E1ED"
    inverse-on-surface: "#2E3039"
    inverse-primary: "#1353D8"
```

## Typography

Creative Scan pairs **Wix Madefor Display** for geometric, confident headings with **Instrument Sans** for clean, highly legible UI labels and body copy, and **Spline Sans Mono** for tabular metadata (file sizes, page counts, timestamps, and OCR language codes).

- Use `tabular-nums` on all file sizes, page counts, storage metrics, and dates.
- On mobile (`390px` viewport), always use `-mobile` variants for levels larger than `32px`.

```yaml
typography:
  display-lg:
    fontFamily: "Wix Madefor Display"
    fontSize: 40px
    fontWeight: 700
    lineHeight: 46px
    letterSpacing: -0.75px
  display-lg-mobile:
    fontFamily: "Wix Madefor Display"
    fontSize: 30px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.5px
  headline-lg:
    fontFamily: "Wix Madefor Display"
    fontSize: 34px
    fontWeight: 700
    lineHeight: 40px
    letterSpacing: -0.5px
  headline-lg-mobile:
    fontFamily: "Wix Madefor Display"
    fontSize: 24px
    fontWeight: 700
    lineHeight: 30px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Wix Madefor Display"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 26px
    letterSpacing: -0.2px
  headline-sm:
    fontFamily: "Wix Madefor Display"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.1px
  title-lg:
    fontFamily: "Instrument Sans"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  title-md:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  title-sm:
    fontFamily: "Instrument Sans"
    fontSize: 13px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  body-lg:
    fontFamily: "Instrument Sans"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0.1px
  body-sm:
    fontFamily: "Instrument Sans"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0.2px
  label-lg:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Instrument Sans"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.3px
  label-sm:
    fontFamily: "Instrument Sans"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.4px
  mono-sm:
    fontFamily: "Spline Sans Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0px
```

## Layout & Spacing

Mobile screens target a **`390×844` logical viewport** using a fluid single-column or 2-column grid with `16px` horizontal page margins and a strict `4px` / `8px` spacing scale.

- **Touch Targets:** All tappable controls (buttons, filter chips, icon buttons, bottom nav items) must be at least `48px` (`48dp` in Flutter) in height or hit-area.
- **Bottom Navigation Clearance:** Main scrollable content includes `96px` bottom clearance above the fixed 5-item bottom navigation bar and its elevated central Scan button.
- **Card Grid:** Document grids use 2 equal columns (`grid-cols-2`) with `12px` (`gutter-sm` + `gutter-xs`) gaps on `390px` screens.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 16px
  gutter-lg: 24px
  gutter-xl: 32px
  section: 24px
  page-margin: 16px
  touch-min: 48px
```

## Elevation & Depth

Hierarchy relies on **tonal surface stepping** paired with **subtle glass-inspired translucency** on navigation bars and floating controls:

- **Light Mode Cards:** Pure `#FFFFFF` (`surface-container-lowest`) over `#FAF8FF` (`surface`), with a `1px` `#E2E1ED` hairline border and soft ambient blue-tinted shadow (`0 4px 16px -4px rgba(0, 41, 122, 0.06)`).
- **Dark Mode Cards:** Stepped `#191B23` (`surface-container-low`) and `#1D1F27` (`surface-container`) with `1px` `rgba(255, 255, 255, 0.07)` inner highlight border.
- **True-Black AMOLED Cards:** `#12151E` (`amoled-surface-card`) over `#000000` (`amoled-surface`) with crisp `1px` `#242938` (`amoled-outline`) borders and zero drop shadows.
- **Glass Bottom Navigation & Floating Scan Button:** Semi-transparent surface (`85%` opacity) with `backdrop-blur-md` (`12px` blur) and a top hairline border. The central **Scan** button rises above the dock with a cobalt-blue glow (`0 8px 20px -4px rgba(26, 86, 219, 0.45)`).

## Shapes

Rounded, approachable geometry across all containers, nested with concentric inner radii (`inner = outer - padding`):

- **Document Cards & Status Panels:** `16px` (`rounded-lg`), with `12px` (`rounded-md`) inner thumbnail frames.
- **Buttons & Search Inputs:** `12px` (`rounded-md`) for action tiles and inputs; `9999px` (`rounded-full`) for primary pills, status badges, filter chips, and the central circular Scan button.

```yaml
rounded:
  sm: 6px
  DEFAULT: 10px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Motion is crisp, tactile, and understated—reinforcing speed without distracting from document work.

- **Interactive Feedback:** Buttons, chips, and document cards respond within `100ms` with subtle scale (`0.98`) or opacity shifts.
- **Sheet & Modal Transitions:** Bottom sheets and camera viewfinders decelerate smoothly over `240ms`.
- **Restraint:** Honor `prefers-reduced-motion`; never loop decorative animations on document lists.

```yaml
motion:
  state-change:
    duration: 100ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Tone of Voice:** Clear, reassuring, and direct. Never use marketing hype ("Reimagine", "Revolutionary"). State privacy facts plainly ("Stored only on this device", "Backup Off — Local only").
- **Capitalisation:** Sentence case for headlines, descriptions, and privacy notices; Title Case for short navigation labels and document categories.
- **Terminology:** Always say **Scan** (not "Capture" or "Snap"), **Documents** (not "Files"), **Local only** (not "Unsynced"), and **Recycle Bin** (not "Trash").
- **Numbers & Metadata:** Use concise tabular formats: `3 pages · 1.8 MB · Today, 10:42 AM` or `24.6 MB used on device`.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Searchbar** → `@components/searchbar.html` — `searchbar-standard`, `searchbar-with-suggestions`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
