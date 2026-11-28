# VANTYX LINUX 45 -- Design System

| | |
|---|---|
| System | VANTYX LINUX 47 (Solus Edition) |
| Status | Engineering documentation |
| Last updated | 47.2026.1 |

The canonical VANTYX "Liquid Glass x Nothing" design language. Every
surface, color, typeface and motion value in the distribution traces back
to this document. If a component and this document disagree, this document
wins and the component is a bug.

---

## 1. Brand principles

1. **Performance.** The interface must feel instant. No animation may
   delay a click, and no visual effect may run unbounded work on the GPU
   (all glass effects degrade, never block).
2. **Security and privacy by default.** The design never trades user data
   or system integrity for engagement: no dark patterns, no attention
   hooks, no notification begging, no telemetry.
3. **Beautiful design.** VANTYX looks like a precision instrument: dark,
   calm, typographically strict. Beauty is a function of restraint.
4. **Absolute control.** Every state the machine can be in is visible and
   reversible. The design exposes knobs, never hides them.
5. **Reliability.** Nothing ships that we cannot support for a full
   release cycle. A feature that cannot be made reliable is not made
   beautiful instead; it is cut.

---

## 2. Color tokens

### Palette

| Token | Hex | Usage |
|---|---|---|
| Obsidian | `#090a0d` | Deepest background: boot screen, GRUB background, terminal true-black accents |
| Graphite | `#14161b` | Primary window and page background |
| Carbon | `#1c1f26` | Raised surfaces: cards, list rows, inputs |
| Titanium | `#b9bec8` | Secondary text, icons, dividers on dark surfaces |
| Frost | `#f4f5f7` | Primary text on dark surfaces, light theme background |
| Electric | `#77a9ff` | The accent: focus rings, selection, links, active states, the single dot-matrix accent |
| Ember | `#ffb454` | Warnings, pending states, "review needed" markers |
| Mint | `#6fe3a5` | Success, verified states, pass markers |
| Rose | `#ff7a90` | Errors, destructive actions, fail markers |

Accent discipline: **Electric is the only interactive accent.** Ember,
Mint and Rose are status colors and never appear as buttons or focus
rings. Rose and Electric must never co-occur on one interactive element.

### Contrast (computed, not estimated)

All ratios below were computed with the WCAG 2.x relative-luminance
formula, rounded to one decimal. The formula:

1. Linearize each sRGB channel `c` (0-255): if `c/255 <= 0.04045` then
   `c' = (c/255)/12.92`, else `c' = ((c/255 + 0.055)/1.055)^2.4`.
2. `L = 0.2126*R' + 0.7152*G' + 0.0722*B'`
3. `CR = (L1 + 0.05)/(L2 + 0.05)` with L1 the lighter of the two.

Worked example, Frost on Graphite:

* Frost `#f4f5f7`: `R'=0.904661, G'=0.913099, B'=0.930111` ->
  `L = 0.912533`
* Graphite `#14161b`: `R'=0.006995, G'=0.008023, B'=0.010960` ->
  `L = 0.008017`
* `CR = (0.912533 + 0.05)/(0.008017 + 0.05) = 16.6`

The full computed matrix used by this release:

| Foreground | on Obsidian | on Graphite | on Carbon | on Frost |
|---|---|---|---|---|
| Frost | 18.1:1 | 16.6:1 | 15.1:1 | -- |
| Titanium | 10.6:1 | 9.7:1 | 8.8:1 | **1.7:1 forbidden** |
| Electric | 8.4:1 | 7.7:1 | 7.0:1 | **2.2:1 forbidden** |
| Ember | 11.2:1 | 10.3:1 | 9.4:1 | 1.6:1 forbidden |
| Mint | 12.4:1 | 11.4:1 | 10.4:1 | 1.5:1 forbidden |
| Rose | 8.0:1 | 7.3:1 | 6.6:1 | 2.3:1 forbidden |
| Graphite (text) | -- | -- | -- | 16.6:1 (light theme body) |
| Obsidian (text) | -- | -- | -- | 18.1:1 (light theme headings) |

Consequences that are binding rules:

* Every text-on-dark pair in the table meets WCAG AAA (7:1) for normal
  text. The weakest allowed pair, Rose on Carbon at 6.6:1, still meets
  AA (4.5:1) with wide margin; Rose is error text only, which additionally
  carries an icon and a label, never color alone.
* **Titanium and the four status colors are forbidden on Frost and every
  light surface.** Light-theme text is Graphite/Obsidian only.
* Glass surfaces sit between Obsidian and Carbon in luminance; the Carbon
  column is the conservative (worst-case) reference for text on glass.
  Any new surface must not exceed Carbon's luminance without recomputing
  the column above.
* These numbers apply to opaque layers. Behind real blur, the effective
  background varies; therefore all text sits on a scrim of at least
  Graphite at 60% opacity under the blur (see surfaces), which keeps the
  effective background near or below Carbon luminance in practice. If a
  wallpaper can be proven to break that guarantee, the wallpaper is at
  fault and is rejected.

---

## 3. Typography

| Typeface | Role | Notes |
|---|---|---|
| Space Grotesk | UI text: window titles, labels, menus, buttons, headings | Weights 400/500/600 only; 600 reserved for headings and active items |
| JetBrains Mono | Code, the `vantyx` CLI, Konsole, version strings, technical readouts | Weight 400/700; used for every numeric/technical value in UI (clocks excluded, see Silkscreen) |
| Silkscreen | Dot-matrix display face: boot progress, SDDM clock, big numerals | Decorative only. Never body text, never below 16 px, never for interactive labels |

Rules:

* Body text: 10.5 pt minimum (14 px), line height 1.4, Frost on
  Graphite/Carbon.
* Monospace numerals in prose contexts (disk sizes, counts, versions) use
  JetBrains Mono at the same optical size as surrounding text.
* Silkscreen appears only on top of Obsidian or Graphite, in Frost or
  Electric, one line at a time.
* No font other than these three ships as part of the system look. Fonts
  arrive via `vantyx-fonts` (Space Grotesk, JetBrains Mono) and
  `vantyx-plasma-look-and-feel` and `vantyx-identity` (Silkscreen usage in themes).

---

## 4. Surfaces (liquid glass)

Glass = a translucent fill, a real blur behind it, a hairline border and a
soft shadow. All four properties per class:

| Surface class | Blur radius | Fill | Border | Radius | Shadow |
|---|---|---|---|---|---|
| Panel (top bar) | 24 px | Obsidian 62% | 1 px Titanium 12% | 12 px (bottom corners only) | none |
| Dock | 28 px | Obsidian 66% | 1 px Titanium 14% | 16 px | 0 8 24 Obsidian 40% |
| Dialogs | 20 px | Graphite 78% | 1 px Titanium 16% | 12 px | 0 16 48 Obsidian 55% |
| Cards | 12 px | Carbon 55% | 1 px Titanium 10% | 10 px | none |
| Windows (decorated) | none (opaque) | Graphite 100% | 1 px Titanium 10% | 10 px top | 0 24 64 Obsidian 60% |
| Tooltips | 8 px | Carbon 85% | 1 px Titanium 20% | 8 px | 0 4 12 Obsidian 50% |

Rules:

* Windows themselves are opaque Graphite; glass belongs to overlay
  surfaces (panel, dock, dialogs, tooltips) and cards. Glass on glass is
  forbidden.
* Blur always degrades: when the compositor cannot blur (software
  rendering, remote sessions), surfaces fall back to the same fill at
  94% opacity. The look changes, the contrast table above does not.
* A scrim (Obsidian 60%) is part of every glass surface under text; see
  the contrast section for why.
* Border 1 px is a real line, not an outer glow. Shadows are Obsidian,
  never black, never Electric.

---

## 5. Dot-matrix system

The Nothing-inspired dot matrix is VANTYX's signature texture, built on:

* **Grid:** 22 px cell, dots on the intersections.
* **Dot:** radius 1.1 px at 1x scale (2.2 px at 2x); fully round.
* **Color:** monochrome dots in Titanium at 22% opacity over Obsidian or
  Graphite; the single permitted accent is Electric at 80% opacity, used
  to mark active state, and never more than 5% of visible dots.
* **Where it is used:** boot progress screen, SDDM clock backdrop, the
  settings sidebar header, system monitor header, wallpapers (as a
  texture layer), folder/places icon family.
* **Where it is NOT used:** body text backgrounds (kills readability),
  buttons and other interactive fills (noise on affordances), video and
  image surfaces, drag-and-drop targets, anywhere it moves (static only;
  animated dots are decoration, and decoration that moves is noise).

---

## 6. Motion

| Class | Duration | Used for |
|---|---|---|
| Micro | 120 ms | Hover, focus rings, presses, checkbox toggles |
| Standard | 200-240 ms | Dialog open/close, panel slide, dock magnification |
| Emphasized | 320 ms | First-run reveals, view transitions, boot-to-desktop fade |

* Easing: `cubic-bezier(0.2, 0, 0, 1)` for everything that enters or
  moves; exits use the same curve, never ease-in-back.
* Nothing interactive may be delayed by motion: a click during an
  animation acts on the final state.
* **Reduced motion is a first-class mode.** When the accessibility setting
  "animations" is off, all durations become 0 ms and glass blur is
  replaced by the opaque fallback. This is a requirement for every
  animated component, not an enhancement.
* No spring physics, no parallax, no motion longer than 320 ms anywhere
  in the shell.

---

## 7. Light theme rules

The light theme is a designed variant, not an inversion:

* Surfaces become Frost (98% opacity) over Obsidian scrim where glass is
  used; window background is Frost 100%.
* Text is Graphite (body) and Obsidian (headings) -- see the contrast
  matrix; the dark-theme status colors and Titanium are forbidden on
  Frost.
* Electric remains the accent; on Frost it is used with an Obsidian
  outline or on Carbon chips, because Electric-on-Frost fails contrast
  (2.2:1) and is never used as text.
* Dot matrix inverts to Titanium 30% on Frost; the Electric accent dots
  remain permitted under the same 5% rule.
* Light theme shares all typography, layout, radii and motion values with
  the dark theme.

---

## 8. Implementation map

| Token/element | Implemented by | File/path |
|---|---|---|
| Dock, panel frost, window surfaces (GNOME line) | the `gnome` engine module | dconf defaults (`/etc/dconf/db/local.d/00-vantyx`) + Blur My Shell / Dash to Dock presets (stock GNOME Shell, values only) |
| Dock, panel, window surfaces (Xfce flavor) | the `desktop` + `assets` engine modules | xfconf channels + `Vantyx-Glass` GTK3/4 + xfwm4 pixmap matrix |
| Color tokens | `Vantyx-Glass` GTK CSS + the terminal palette | `overlay/usr/share/themes/Vantyx-Glass/`, `VantyxAbyss.theme` |
| Typography (GNOME line) | dconf defaults | `font-name='Noto Sans 10'`, `monospace-font-name='Hack 10'` |
| Dot-matrix assets (boot, logo, icons, wallpaper layers) | the deterministic generators | `assets/generate.py` + `assets/generate-theme.py` (GRUB theme, Plymouth theme, Vantyx-Pointer, wallpapers, hicolor icons) |
| CLI colors (ANSI mapping of the palette) | `vantyx-system` | welcome script + engine logging (see below) |
| Motion values | stock compositor settings | compositing on (Xfce channels); GNOME Shell animation defaults stay stock |
| This document | source of truth | `documentation/DESIGN-SYSTEM.md` |

CLI ANSI mapping (the `vantyx` CLI uses basic ANSI for maximum terminal
compatibility; this is the sanctioned approximation of the palette):

| Brand token | ANSI | CLI meaning |
|---|---|---|
| Mint | green (`\033[32m`) | `[OK]` pass markers |
| Ember | yellow (`\033[33m`) | `[!!]` warning markers |
| Rose | red (`\033[31m`) | errors |
| Electric | cyan (`\033[36m`) | `[--]` informational markers |
| Titanium/Frost | bold/dim (`\033[1m`, `\033[2m`) | section headers, secondary text |

Colors are disabled automatically when stdout is not a terminal, when
`TERM=dumb`, or when `NO_COLOR` is set.
