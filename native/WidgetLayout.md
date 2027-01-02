# Widget alignment in Nautica Native

Center the visible label vertically inside the painted control. With an odd number of spare pixels, the two margins may differ by one **device pixel**. Keep the same geometry on hover, focus, press and disable.

| Widget | Placement |
| --- | --- |
| Button, dialog action | Use `smallButton` or `action`. Fit the final string, including any ellipsis, before measuring. The label belongs in the face even if the click target is larger. |
| Menu button | Use `menu:.down` or `.up`. Reserve space before fitting. Center the label and chevron together horizontally. Center each vertically on the button. Use Pacific artwork. |
| Title bar pill, badge, keycap | Use `gpu.controlLabel` with the painted box, actual size and weight. An enlarged hit area leaves the text in place. |
| Segment, tab | Center in the individual painted cell. Keep its bounds the same when selected. Keep separators and the target outside the label calculation. |
| Switch, checkbox, icon and label | Share a row center. Use the leading x position for the text and reserve room for the indicator. |
| Card with two lines | Give each line a row shared by its text, status and trailing control. Center the stack and the leading icon on the card. |
| Text field, editor, table, paragraph | Use a stable font baseline for aligned or changing text. Center the line box or the full text block. Preserve the caret and selection as the text changes. |

[Controls](Swift/Drawing/Controls.swift) and [segments](Swift/Drawing/Segments.swift) use [cached glyph bounds](Swift/Drawing/Renderer.swift) and [pixel alignment](Kit/Style/InterfaceFont.swift). For a custom single-line control use the same path. Avoid per-word offsets and font-specific corrections. Fit with the same typeface that draws the text.

Check odd and even heights at 1× and 2×, light and dark, in a narrow layout. Compare **Refresh**, **Add User…**, **Check Again**, **NauticaOS** and a fitted menu choice. Check that each control still opens, cancels and returns to its original position. [Behavior](tests/Behavior.swift) covers the pixel arithmetic. A screenshot catches changes in the artwork or glyph metrics.
