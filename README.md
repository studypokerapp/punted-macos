# Punted for Mac

A native, offline replayer for GGPoker hand histories: Hold'em and Pot Limit Omaha.

- Your hands live in a SQLite database on your Mac. No account, no server, no tracking.
  The app has no network entitlement, so it cannot send anything anywhere.
- Import `.txt`, `.zip` or folders (drag and drop).
- Filter by game, position in the hand's story (pot type, flop texture, made hands, draws), pot and stack size, cards, tags and notes.
- Share a hand as an image, text, a `.punted` file or a single web page that works offline.
  Opponents appear by position only; hand IDs, table, tournament and date are left out.

## Games

| Game | Status |
|---|---|
| Hold'em, PLO4 (cash and tournament) | Checked against real exports |
| PLO5, PLO6, Hi/Lo | **Not yet checked against a real GGPoker export.** Evaluation is tested; the header text is a guess. If a file is rejected, please open an issue with the first line of one hand. |

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). No Apple developer account.

    make run     # build build/Punted.app and open it
    make test    # swift test

There are no third-party code dependencies.

A copy you build yourself opens normally. A downloaded release is not notarised, so macOS blocks its first launch;
allow it in System Settings → Privacy & Security → Open Anyway.

## Contributing

Never commit or attach real hand histories: they identify the people you play with. Use made-up fixtures.

`node tools/compare.mjs <web-app-repo> <export>` checks this port's parser and analyser against the original web app.

## Licence

MIT. Not affiliated with GGPoker.
