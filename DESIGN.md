# Design System & Interface Guidelines

This document is the single source of truth for design tokens, typography, responsive layouts, components, and touch ergonomics across **FreeSign PDF — פשוט לחתום** (Flutter Mobile/Tablet App, Chrome Extension, and PWA).

## 1. Visual Identity — Executive Ink & Paper

The aesthetic reflects official contracts, fountain-pen ink, and clean paper: calm, crisp, flat `1px` borders, no purple/indigo AI gradients, no rainbow icon boxes, and no sparkle glyphs.

### Light Theme (Paper & Ink — Flutter `AppColors.light` / CSS `.theme-light`)
- **Canvas Background (`--bg-dark`):** `#F7F8FA` (Soft neutral paper)
- **Surface / Card (`--bg-panel`):** `#FFFFFF` (Pure white)
- **Subtle Surface (`--bg-input`):** `#F1F3F5`
- **Primary Text (`--text-primary`):** `#111827`
- **Secondary Text (`--text-secondary`):** `#5B6472` (WCAG AA contrast > 5.5:1)
- **Border (`--border-color`):** `#E2E6EC` (`1px`)
- **Brand Primary (`--accent-color`):** `#1B3B6F` (Deep executive ink navy)
- **Brand Primary Hover (`--accent-hover`):** `#142C54`
- **Brand Primary Subtle:** `#EBF1FA`
- **Success (`--success-color`):** `#0F766E` / Subtle `#ECFDF5`
- **Danger (`--error-color`):** `#DC2626` / Subtle `#FEF2F2`
- **PRO Badge (muted amber, hidden when Pro):** Text `#92400E` / Background `#FEF3C7`

### Dark Theme (Midnight Slate — Flutter `AppColors.dark` / CSS `.theme-dark`)
- **Canvas Background (`--bg-dark`):** `#0B1120`
- **Surface / Card (`--bg-panel`):** `#131C2E`
- **Subtle Surface (`--bg-input`):** `#1C2840`
- **Primary Text (`--text-primary`):** `#E5E7EB` (Off-white, glare-free)
- **Secondary Text (`--text-secondary`):** `#94A3B8`
- **Border (`--border-color`):** `#26344D` (`1px`)
- **Brand Primary (`--accent-color`):** `#60A5FA`
- **Brand Primary Hover (`--accent-hover`):** `#3B82F6`
- **Brand Primary Subtle:** `#1E2F4D`
- **Success (`--success-color`):** `#34D399` / Subtle `#064E3B`
- **Danger (`--error-color`):** `#F87171` / Subtle `#450A0A`
- **PRO Badge (hidden when Pro):** Text `#FCD34D` / Background `#422006`

> Dark Mode is **free for all users** with a quick toggle in the AppBar and Drawer.

### Legacy Web-Only Themes
- **Warm Theme (`.theme-warm`)** and **Chalkboard Theme (`.theme-chalkboard`)** remain available in the Chrome Extension and PWA.

---

## 2. Typography & Spacing Scale

- **Primary Font Family:** `'Assistant'` — **bundled offline** in `assets/fonts/` (`400`, `500`, `600`, `700`). Zero network dependency or FOUT.
- **Scale:**
  - `headlineSmall`: `22px` / Bold (`700`) / tracking `-0.3px`
  - `titleLarge`: `18px` / Bold (`700`)
  - `titleMedium`: `16px` / SemiBold (`600`)
  - `bodyLarge`: `16px` / Regular (`400`)
  - `bodyMedium`: `14px` / Regular (`400`)
  - `bodySmall`: `12px` / Medium (`500`)
- **Tabular Numbers:** Always apply `FontFeature.tabularFigures()` on page indicators, dates, file sizes, percentages, and number pickers.
- **Spacing Grid (4px base):** `4 / 8 / 12 / 16 / 20 / 24 / 32`.

---

## 3. Radius Hierarchy (No Uniform Bubbles)

- **Chips & Badges (`AppRadius.chip`):** `8px`
- **Buttons & Inputs (`AppRadius.control`):** `12px`
- **Cards (`AppRadius.card`):** `16px`
- **Bottom Sheets (`AppRadius.sheet`):** `24px` (top corners only)

Shadows are reserved **strictly for floating overlays** (editor floating toolbar, contextual signature toolbar). Static cards use flat `1px` borders.

---

## 4. Flutter Design System Implementation

- **Tokens:** `lib/app_theme.dart` (`AppSpacing`, `AppRadius`, `AppColors` `ThemeExtension`, `AppTheme.lightTheme`, `AppTheme.darkTheme`).
- **Shared Components:** `lib/ui_components.dart` (`ProBadge`, `AppBottomSheetShell`, `AppEmptyState`, `AppLoadingOverlay`, `AppDocumentCard`, `AppSectionHeader`, `AppToolTile`, `AppSkeletonCard`, `friendlyErrorMessage`).

---

## 5. Responsive Breakpoints & Navigation Architecture

### Flutter App (3-Tab Adaptive Shell)
| Viewport | Navigation Chrome | Content Width | Signatures / Tools Grid |
| :--- | :--- | :--- | :--- |
| **Mobile (`< 600px`)** | Bottom `NavigationBar` (Home · PDF Tools · Signatures) | Full width with `20px` padding | 2 columns (Tools: 1-col list) |
| **Tablet (`600px–899px`)** | Side `NavigationRail` (compact labels) | Centered `maxWidth: 680px` | 3 columns (Tools: 2-col grid) |
| **Wide (`>= 900px`)** | Extended `NavigationRail` | Centered `maxWidth: 680px` | 4 columns (Tools: 2-col grid) |

- **Bottom Sheets & Paywall:** Centered with `maxWidth: 520px`, scrollable body, sticky primary CTA footer.
- **Home Tab:** Single hero CTA ("Choose Document to Sign"), secondary Scan button, privacy trust note, and top **5** recent documents above the fold.
- **Editor (`EditorScreen`):** Filename in AppBar, single PDF Tools entry in floating bottom bar, primary `"Done"` pill opening a single-archive-save export sheet (Share / Save to Downloads), `PopScope` unsaved guard, and auto-bake on tool switch (single Undo step; dragging/scaling/rotating adds zero Undo steps).

### Chrome Extension & PWA
| Device Viewport | Sidebar | Navigation Toolbar | Bottom Drawer |
| :--- | :--- | :--- | :--- |
| **Desktop / Tablet (`>= 768px`)** | Visible | Top Bar Navigation | Embedded |
| **Mobile (`< 768px`)** | Hidden | 56px Bottom Navigation Bar | Slide-Up Drawer |

---

## 6. Touch Ergonomics, RTL & Accessibility

- **Minimum Touch Targets:** `44×44px` on all interactive controls, including the editor signature resize handle (transparent `44×44px` hit box wrapping a crisp `16×16px` visual circle), delete buttons, toolbar buttons, and `BatchSignDialog` +/- pickers.
- **Full RTL Support:** Use `isRtl(lang)` (`he`, `ar`, `fa`, `ur`, `yi`), `EdgeInsetsDirectional`, and `PositionedDirectional` across all screens.
- **No Raw Exceptions in UI:** Surface translated messages via `friendlyErrorMessage()`; log technical details with `debugPrint`.
- **Signature/Stamp Canvas:** Always pure white inside signature cards, draw pad, and stamp preview so dark ink remains 100% legible in Dark Mode.
