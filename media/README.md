# Media

The app icon and the menu bar glyph. The owner chose this direction on 30 November 2026 from two
proposals: a package with an arrow leaving it upwards, an update that is ready.

| File | Use |
| --- | --- |
| `app-icon.svg` | The app icon. `swift scripts/render-app-icon.swift` renders it into the icon set under `App/Resources`. |
| `glyph.svg` | Menu bar glyph, normal state. |
| `glyph-attention.svg` | A security update or failed CI is in the list: the glyph with a dot. |
| `glyph-error.svg` | The last refresh failed: the package with an exclamation mark. |
| `glyph-refreshing.svg` | A refresh is running: the package with three dots. |

All are original drawings made for this project. The glyphs are one colour and used as template images at
18 points, so they follow the light and the dark menu bar. A state is always a different shape, never a
colour. The copies in `App/Resources/Assets.xcassets` must match these files.

Not checked: how the icon looks next to Sandbox Watcher's. The specification asks for a related but
clearly distinct look, and that comparison is the owner's.
