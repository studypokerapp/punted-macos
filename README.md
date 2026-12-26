# Punted for Mac

A native replayer for GGPoker hand histories: Hold'em and Pot Limit Omaha.

- Your hands live in a SQLite database on your Mac. No account, no server, no tracking.
  The only network use is updating: a released copy fetches the version list from GitHub and downloads new versions.
  Nothing about your hands is sent. You can turn the automatic check off in Settings.
- Import `.txt`, `.zip` or folders from the Import window, or drag and drop.
- Keep the numbers for the filtered hands above the list (Settings, or ⌘⇧S), with the position that loses the most outlined.
- Settings (⌘,): always show statistics, hands per page, which games are in the sidebar, and replay amounts.
- Filter for hands with extra money in the pot: cash drops, bomb pots, straddles or extra blinds.
- Keep separate profiles, each with its own database: your hands, hands you review for someone else, test data.
- Replay in its own window over the hand list, so the list stays put.
- One game at a time, reopening on the one you looked at last.
- Filter by your actions on each street (including calling or folding to a check-raise), in or out of position, seat, preflop only or postflop only, pot type, flop texture, made hands, draws, pot and stack size, cards and tags.
- Typing a hand in yourself is in progress, and turned off for now.
- **Ask AI** copies a hand as a question to paste into any AI chat.
- Edit tags and notes straight from the list.
- Tick hands, or select every filtered one, to favorite, tag or delete them together. Add tags to hands as you import them.
- Choose which columns the hand list shows. The list is split into pages of 25 to 200 (⌘[ and ⌘]); sorting and counts cover every page.
- Manage tags from the Tags menu.
- Statistics for the filtered hands or all hands: results, VPIP, PFR, 3-bet, c-bet, showdown, by position and over time.
- Sharing is in progress and switched off for now: a hand as an image, text, a `.punted` file or a single web page that works offline.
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

The one third-party dependency is [Sparkle](https://sparkle-project.org), which installs updates.

A copy you build yourself never checks for updates; get new versions with `git pull && make run`.

## Releasing

Releases are GitHub Releases on `PUNTED_REPO` (set in `project.yml`, and built into every copy). The repository
must be public. Set up once:

1. In Xcode, Settings → Accounts → Manage Certificates → + → **Developer ID Application**.
2. `xcrun notarytool store-credentials punted --apple-id <you@example.com> --team-id <TEAMID>`
   (it asks for an app-specific password from account.apple.com).
3. `make update-key`, then commit `project.yml`. **Back up the private key** (`generate_keys -x <file>`):
   without it, installed copies cannot be updated.

Then, for each version:

    make release VERSION=0.2.0

It builds, signs, notarises and zips into `dist/0.2.0`, writes `appcast.xml`, and prints the `gh release create`
command that publishes it. Nothing is published until you run that.

## Contributing

Never commit or attach real hand histories: they identify the people you play with. Use made-up fixtures.

`node tools/compare.mjs <web-app-repo> <export>` checks this port's parser and analyser against the original web app.

## Licence

MIT. Not affiliated with GGPoker.
