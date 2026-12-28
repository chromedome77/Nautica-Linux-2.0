# Nautica artwork

![Nautica header](Nautica-Header.svg)

Each SVG stands alone. The symbol and the seven letters are separate groups of editable paths. No fonts or linked images are needed.

| Artwork | Size | Use |
| --- | --- | --- |
| [Header](Nautica-Header.svg) | 1000 × 192 | Navy banner with a wave at the right edge |
| [Panel](Nautica-Panel.svg) | 654 × 152 | Top of a translucent navy panel with a divider. The logo ends at x = 383, leaving room for a label from x = 414 to 598. |
| [Logo](Nautica-Logo.svg) | 560 × 96 | Mint and white on a transparent background for dark surfaces |
| [Logo on light](Nautica-Logo-On-Light.svg) | 560 × 96 | Teal and navy on a transparent background for light surfaces |
| [Mark](Nautica-Mark.svg) | 128 × 96 | Standalone N on dark surfaces |
| [Flat mark](Nautica-Mark-Flat.svg) | 128 × 96 | Small icons or renderers without gradient support |

Keep the proportions when resizing. For a 2× PNG on a machine with librsvg, run the following command in this folder.

```sh
rsvg-convert -z 2 Nautica-Header.svg -o Nautica-Header@2x.png
```
