---
name: Humsafar Commute
colors:
  surface: '#faf8ff'
  surface-dim: '#d2d9f4'
  surface-bright: '#faf8ff'
  surface-container-lowest: '#ffffff'
  surface-container-low: '#f2f3ff'
  surface-container: '#eaedff'
  surface-container-high: '#e2e7ff'
  surface-container-highest: '#dae2fd'
  on-surface: '#131b2e'
  on-surface-variant: '#3f4945'
  inverse-surface: '#283044'
  inverse-on-surface: '#eef0ff'
  outline: '#6f7975'
  outline-variant: '#bfc9c4'
  surface-tint: '#21695a'
  primary: '#004337'
  on-primary: '#ffffff'
  primary-container: '#0d5c4d'
  on-primary-container: '#8dd2bf'
  inverse-primary: '#8fd4c1'
  secondary: '#006b58'
  on-secondary: '#ffffff'
  secondary-container: '#92f1d7'
  on-secondary-container: '#00705c'
  tertiary: '#5e2d00'
  on-tertiary: '#ffffff'
  tertiary-container: '#804000'
  on-tertiary-container: '#ffb47e'
  error: '#ba1a1a'
  on-error: '#ffffff'
  error-container: '#ffdad6'
  on-error-container: '#93000a'
  primary-fixed: '#aaf0dc'
  primary-fixed-dim: '#8fd4c1'
  on-primary-fixed: '#00201a'
  on-primary-fixed-variant: '#005143'
  secondary-fixed: '#95f4d9'
  secondary-fixed-dim: '#78d8be'
  on-secondary-fixed: '#002019'
  on-secondary-fixed-variant: '#005142'
  tertiary-fixed: '#ffdcc5'
  tertiary-fixed-dim: '#ffb783'
  on-tertiary-fixed: '#301400'
  on-tertiary-fixed-variant: '#713700'
  background: '#faf8ff'
  on-background: '#131b2e'
  surface-variant: '#dae2fd'
typography:
  display-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 36px
    fontWeight: '800'
    lineHeight: 44px
    letterSpacing: -0.02em
  headline-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 30px
    fontWeight: '700'
    lineHeight: 38px
    letterSpacing: -0.01em
  headline-lg-mobile:
    fontFamily: Plus Jakarta Sans
    fontSize: 24px
    fontWeight: '700'
    lineHeight: 32px
  headline-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 20px
    fontWeight: '600'
    lineHeight: 28px
  headline-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 18px
    fontWeight: '600'
    lineHeight: 24px
  body-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 16px
    fontWeight: '400'
    lineHeight: 24px
  body-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '400'
    lineHeight: 20px
  body-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 12px
    fontWeight: '400'
    lineHeight: 16px
  label-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '600'
    lineHeight: 20px
    letterSpacing: 0.01em
  label-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 12px
    fontWeight: '600'
    lineHeight: 16px
    letterSpacing: 0.02em
  label-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 11px
    fontWeight: '700'
    lineHeight: 14px
    letterSpacing: 0.04em
rounded:
  sm: 0.25rem
  DEFAULT: 0.5rem
  md: 0.75rem
  lg: 1rem
  xl: 1.5rem
  full: 9999px
spacing:
  gutter: 1rem
  gutter-sm: 0.75rem
  margin: 1rem
  margin-md: 1.5rem
  space-xs: 0.25rem
  space-sm: 0.5rem
  space-md: 1rem
  space-lg: 1.5rem
  space-xl: 2rem
---

## Brand & Style

This design system embodies safe, civic, and reliable mobility for daily commuters in Pakistan. The design narrative balances urban dynamism with reassuring communal trust. It targets daily office workers, university students, and independent commuters seeking verified, economical rides.

The aesthetic fuses **Modern Corporate** clarity with **Humanist Warmth**. Interfaces rely on crisp informational density, high-contrast legibility in intense outdoor sunlight, and distinct verification iconography that calms user anxiety around ride-sharing. The emotional tone is dependable, respectful, and forward-moving.

## Colors

The color palette centers on trust and civil reassurance:
- **Primary (`#0D5C4D`)**: Deep forest emerald utilized for high-confidence primary actions, top navigation app bars, and confirmed ride statuses.
- **Secondary (`#12826C`)**: Active teal for interactive states, route lines, toggle highlights, and positive driver metrics.
- **Tertiary (`#E67E22`)**: Warm amber for real-time alerts, star ratings, departure countdowns, and active booking tags.
- **Neutral (`#0F172A`)**: Deep slate for high-legibility typography against neutral backgrounds (`#FFFFFF` cards, `#F8FAFC` base scaffold).

### Contextual & Semantic Accents
- **CNIC Verified Badge**: Deep Forest Green (`#0D5C4D`) on soft mint tint (`#E6F4F1`).
- **Women-Only Commute Badge**: Subtle rose-plum (`#8E244D`) on an airy blush tint (`#FDF2F4`) for immediate, respectful differentiation.
- **Caution / Seats Remaining**: Vivid Amber (`#D97706`).

## Typography

Plus Jakarta Sans delivers structural balance and geometric legibility across crowded transit dashboards, map callouts, and multi-stop itineraries. 

- Use **display-lg** and **headline-lg** for home onboarding, balance summaries, and ride confirmations.
- Keep **label-md** and **label-sm** in uppercase or strong semi-bold weights for badges (e.g., "CNIC VERIFIED", "LADIES ONLY", "2 SEATS LEFT").
- Maintain strict numeric tabular alignment when displaying route departure times, PKR fares, and driver star ratings.

## Layout & Spacing

The layout uses a mobile-first fluid grid based on a 4px/8px incremental rhythm:
- **Mobile (default, up to 599px)**: 4-column layout, `1rem` (16px) outer margin, `0.75rem` (12px) gutter. Bottom-anchored action bars and drawer-based bottom sheets.
- **Tablet / Large Handhelds (600px - 1023px)**: 8-column layout, `1.5rem` (24px) margins, `1rem` (16px) gutters. Splits screen between itinerary feed and live map viewport.
- **Content density**: High density for search listings and route matches, but retaining `space-md` separation between interactive ride cards to avoid tap errors while walking or traveling.

## Elevation & Depth

Visual hierarchy relies on crisp surface layering with subtle, warm-tinted ambient shadows rather than harsh drop shadows.

- **Level 0 (Base Canvas)**: Flat `#F8FAFC` background.
- **Level 1 (Cards, Search Panels)**: Pure `#FFFFFF` with a 1px solid border in `#E2E8F0` and an ambient shadow: `0 2px 8px -2px rgba(15, 23, 42, 0.06)`.
- **Level 2 (Active Trip Cards, Floating Booking Bar)**: `#FFFFFF` elevated with `0 8px 24px -4px rgba(13, 92, 77, 0.12)`. The slight emerald cast grounds primary action containers.
- **Level 3 (Modals, Route Drawers, Sheets)**: Backed by `rgba(15, 23, 42, 0.4)` backdrop blur (4px) with bottom sheets elevated via `0 -8px 30px rgba(15, 23, 42, 0.16)`.

## Shapes

The design uses standard rounded geometry (`roundedness: 2`, 8px base radius) to evoke safety, approachability, and structural precision:
- Primary ride cards and input clusters use `0.75rem` to `1rem` (`rounded-lg`).
- Verification badges, status indicators, and modal drag handles utilize fully rounded pill contours for quick tactile recognition.
- Text inputs and interactive buttons share uniform 8px corner radii to maintain consistent horizontal lines in stacked trip forms.

## Components

### Buttons
- **Primary**: Solid emerald `#0D5C4D` text `#FFFFFF`, height 48px, radius 8px, semi-bold typography. Tap feedback via `#094439`.
- **Secondary**: Outlined 1.5px `#12826C` with `#12826C` text; surface turns into a 6% `#12826C` tint on press.
- **Urgent / Cancel**: Flat transparent ground with neutral-slate or subdued red text, reserved for low-prominence destructive actions.

### Badges & Chips
- **CNIC Verified**: Pill-shaped container (`rounded-full`), `#E6F4F1` background, `#0D5C4D` foreground with a shield/checkmark icon.
- **Women-Only Commute**: Pill-shaped container, `#FDF2F4` background, `#8E244D` foreground text and icon.
- **Filter Chips**: 36px height, rounded-full, bordered `#CBD5E1`. When selected, fills with `#0D5C4D` text `#FFFFFF`.

### Route & Ride Cards
- Structured three-tier stack:
  1. Header with driver thumbnail, rating (amber `#E67E22`), and CNIC/safety tag.
  2. Vertical timeline representing pickup, intermediate drop, and terminus nodes joined by a 2px `#12826C` stroke.
  3. Footer with seat count pill and aggregate price in PKR bolded at `headline-sm`.

### Form Fields & Inputs
- Height 48px, background `#FFFFFF`, border 1px solid `#CBD5E1`.
- Focused state features a 2px `#12826C` ring without layout shift.
- Floating origin/destination inputs incorporate color-coded pin nodes (Emerald for pickup, Slate for drop-off).