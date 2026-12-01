# Design system

[English](DESIGN.md) · [Русский](DESIGN.ru.md)

Direction: **dark minimalism**. The galaxy is the content, the interface stays out of its way: near-black surfaces, hairline borders, one silver accent, no shadows, no ripples. Everything lives in `lib/ui/theme.dart`.

## Colors

| Token | Value | Use |
| --- | --- | --- |
| `space` | `#0B0C0F` | map background, scaffold |
| `surface` | `#141619` | sheets, inputs, dialogs |
| `surfaceHi` | `#1D2025` | menus, snack bars |
| `line` | `#272A31` | hairline borders (0.8 px) |
| `text` | `#E9EBEF` | main text |
| `textDim` | `#9096A2` | secondary text, icons |
| `textFaint` | `#60666F` | hints, counters |
| `accent` | `#E9EDF5` | the only accent: primary button, add button |

The map itself is colourful, like the reference: every class gets its own hue (golden-angle steps, saturation 0.62, lightness 0.74), its notes share it. The interface around the map stays neutral.

## Type

- **Manrope**: interface text (Cyrillic and Latin Extended, so Russian and Polish work).
- **JetBrains Mono**: technical text: galaxy labels, counters, section captions, in capitals with wide tracking.

Fonts load through `google_fonts` at first run. For a fully offline build, bundle the font files and declare them in `pubspec.yaml`.

## Shapes and buttons

- Pill (stadium) shapes everywhere; sheets have a 26 px top radius; inputs 24 px.
- `AppButton` has three styles: `filled` (silver, dark text, the main action), `tonal` (glass with a hairline, secondary), `ghost` (text only).
- `AppIconButton`: 42 px glass circle. `AppChip`: small pill for classes and search results.
- Hover brightens the fill, press shrinks to 95 % and springs back (`Pressable`).

## Motion

| Token | Value | Use |
| --- | --- | --- |
| `Motion.fast` | 140 ms | hover, press |
| `Motion.base` | 260 ms | content swaps, controls sliding |
| `Motion.slow` | 420 ms | sheets, reveals, empty state |
| `Motion.out` | easeOutCubic | default for anything that appears |
| `Motion.emphasized` | easeInOutCubicEmphasized | bottom sheet |

Rules: nothing appears or disappears without a transition; lists and chips reveal one after another (`Reveal`, 30 to 40 ms apart); the sheet keeps its content while sliding out; pages fade and rise 3.5 %.

## Galaxy motion

When notes are added, old stars drift to their new places (about 1.5 s), new ones fade in, dust rescales, the camera does not jump. The opening view never zooms out further than a readable level, far zoom-out turns class clouds into soft glow.
