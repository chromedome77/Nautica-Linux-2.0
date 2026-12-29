# Pawprint

Pawprint is an offline logic game for Pacific Desktop. The native Python app uses PacificKit, PacificUI and a Cairo drawing surface. Every board has a single solution.

## Themes

Click the palette beside Settings or press **T** to preview Cats, Aliens, Abstract or Shapes. Click a card or use the arrow keys. Press Enter or choose **Apply theme** to remember your choice. Cancel or Escape restores the previous look. The puzzle and timer pause during preview. All four themes share your progress.

## Play

Find one cat per row, column and colored region. Cats cannot touch, including at corners. Two cats are already on the first board. Use the smallest regions and the spaces around the cats to rule out squares.

- Click to cross out a square. Click again to clear it. Drag to mark or clear several squares in one move.
- Double-click or right-click to place a cat. A wrong placement costs a heart. After three mistakes, try the puzzle again.
- Undo reverses a mark, a group of marks, or a cat placement. Mistakes stay visible until you restart. Hints reveal one cat.
- Levels offers 64 boards in four sizes from 6 × 6 through 9 × 9. The daily puzzle comes from a separate rotation of 366 boards, advancing at local midnight. Use Back to resume your numbered level.
- The timer starts on your first move. Use Pause to hide the board and stop the timer.
- Settings can mark blocked cells, label color regions with letters, and hide the timer.

| Keyboard | Action |
| --- | --- |
| Arrow keys | Move the selection |
| X or Space | Toggle a mark |
| Return | Place a cat |
| ⌘Z or Ctrl+Z | Undo |
| H | Hint |
| P | Pause or resume |
| Escape | Close a panel or toggle pause |

## Development

From this directory, run `pacific run .` on a Pacific desktop. The toolkit provides `pacific build .`, `pacific preview . --out Previews` and `pacific test .`.

The app stores progress in `~/Library/Application Support/games.pawprint.Pawprint/games.json`. Pacific stores preferences under the same identifier. All puzzles ship in the app bundle. To reproduce the pack, run `python3 Tools/make_levels.py` and then the test suite, which verifies connectivity and uniqueness with a separate solver.

[Light preview](Previews/light.png) · [Dark preview](Previews/dark.png) · [Illustration credit and prompt](Artwork.md)
