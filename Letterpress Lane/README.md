# Letterpress Lane

An offline, single-player word game for Pacific Desktop. Python handles the game rules, PacificUI and PacificKit provide the native window and controls, and Cairo draws the board and tiles. The opponent searches the bundled dictionary with Python’s bisect and functools libraries. Both sides play by the same rules.

## First move

The first match opens on RIVER with TALPONS on your rack. Click the square below the first R, press Space to turn the arrow down, then type A and T. The preview shows RAT for four points. Press Return or click **Play word**. The next game deals a new hand and randomly selects a starter.

![Rowan the android beside the opening board with RAT formed across RIVER for four points](../docs/showcase/letterpress-lane.png)

## Controls and rules

- Drag a tile to the board or select it and click an empty square. Click a placed tile to retrieve it. Drag between rack positions to reorder.
- Click an empty cell and type, skipping existing letters. Use arrow keys to move, Space to change direction, Backspace or Ctrl+Z to undo, and Escape to recall the draft.
- Form a continuous row or column connected to the existing board. Every new word, including each crossing, must be in the [ENABLE dictionary](Letterpress%20Lane.app/Contents/Resources/Dictionary.md).
- Blue bonus cells multiply letters and red cells multiply words. Only new tiles activate bonuses. Using all seven letters adds 35 points.
- **Pass** and **Swap** both cost a turn. Four consecutive scoreless turns end the game. Emptying a rack when the bag is empty also ends it. Final scores deduct unplayed tiles. A player going out receives the value of the other rack.
- **View all** shows the match history.

## Opponents

Click the level under the score to change it while keeping the board. The initial setting is High School Medium. Rowan, the android, plays the High School levels and favors familiar words. Olive plays the College levels and uses the full vocabulary. Low, Medium, and High use progressively longer words and aim for progressively higher scoring plays. College High selects a highest-scoring available move. The school names describe relative game difficulty.

## Local progress

The app automatically saves one match per desktop account in `~/Library/Application Support/games.pawprint.LetterpressLane/match.json`. This includes the board, scores, both racks, the remaining bag in order, unplayed letters on the board, move history, opponent level, and whose turn comes next. The computer resumes its move on reopening if needed. Starting a new game replaces this match after you select **Start game**. No account, network connection or API key is required.

## Project

From this folder, use `pacific build .` to validate it, `pacific test .` for rules and interface tests, and `pacific preview . --out /tmp/lane-preview` for light and dark previews. [Artwork](Artwork.md) documents the original illustrations.
