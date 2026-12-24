import Foundation

/// A single web page that replays a hand in any browser, with no network access.
public enum HTMLExport {
    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func cards(_ list: [String]) -> String {
        list.compactMap(Card.init).map { c in
            let rank = c.rank == 10 ? "10" : String(Card.rankChar(c.rank))
            return "<span class=\"card s\(c.suit)\">\(rank)\(["♠", "♥", "♦", "♣"][c.suit])</span>"
        }.joined()
    }

    public static func page(_ shared: SharedHand) throws -> String {
        let replay = Replay(try shared.hand())
        let hand = replay.hand
        let amounts = Amounts(hand, inBB: true)

        // Every step is in the markup, so it reads even where scripts don't run.
        var steps = ""
        for (i, step) in replay.steps.enumerated() {
            let state = replay.state(at: i)
            let seats = hand.players.map { p in
                let held = p.isHero ? (hand.heroCards ?? []) : (state.shown[p.name] ?? [])
                return "<li class=\"\(state.folded.contains(p.name) ? "folded" : "")\(state.actor == p.name ? " actor" : "")\">"
                    + "<b>\(escape(p.name))</b> <span>\(amounts.text(max(0, state.stacks[p.name] ?? 0)))</span> \(cards(held))"
                    + "\(state.bets[p.name].map { " <em>bet \(amounts.text($0))</em>" } ?? "")</li>"
            }.joined()
            let runs = state.runouts.map { run in
                "<div class=\"board\"><small>\(escape(run.label))</small> \(cards(Array(state.board.prefix(max(0, 5 - run.cards.count))) + run.cards))</div>"
            }.joined()
            steps += "<section><h2>\(escape(replay.describe(step, amounts)))</h2>"
                + "<div class=\"board\">\(cards(state.board))</div>\(runs)"
                + "<p>\(replay.isRake(at: i, state) ? "Rake" : "Pot") \(amounts.text(state.pot))</p><ul>\(seats)</ul></section>"
        }
        let note = shared.note.map { "<p class=\"note\">\(escape($0))</p>" } ?? ""

        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
        <title>\(hand.gameType.label) hand</title>
        <style>
        body{margin:0 auto;max-width:560px;padding:16px;background:#161b26;color:#eef1f7;font:15px/1.5 system-ui,sans-serif}
        section{background:#1e2533;border:1px solid #36415a;border-radius:10px;padding:14px;margin-bottom:12px}
        h1{font-size:18px}h2{font-size:15px;margin:0 0 10px;color:#f2b84b}
        ul{list-style:none;padding:0;margin:0}li{padding:4px 8px;border-radius:6px}li span,em,small{color:#a3adc2}em{font-style:normal}
        li.folded{opacity:.4}li.actor{background:#283144}
        .board{min-height:30px;margin:4px 0}.note{white-space:pre-wrap;color:#a3adc2}
        .card{display:inline-block;min-width:1.9em;margin-right:3px;padding:1px 4px;border-radius:4px;background:#1b2130;text-align:center;font-weight:700;color:#fff}
        .card{border:1px solid #ffffff40}.s1{background:#d3302f}.s2{background:#1f62d0}.s3{background:#15803d}
        nav{position:sticky;bottom:0;display:none;gap:8px;padding:10px 0;background:#161b26}
        button{flex:1;font:inherit;padding:10px;border-radius:6px;border:1px solid #36415a;background:#283144;color:#eef1f7}
        </style></head><body>
        <h1>\(hand.gameType.label) · \(hand.format == "cash" ? "cash game" : "tournament") · \(hand.players.count) players</h1>\(note)
        \(steps)
        <nav><button id="prev">Back</button><button id="next">Next</button></nav>
        <p><small>Shared from Punted. Opponents are shown by position.</small></p>
        <script>
        const s=[...document.querySelectorAll('section')],n=document.querySelector('nav');let i=0;
        const go=t=>{i=Math.max(0,Math.min(s.length-1,t));s.forEach((e,k)=>e.hidden=k!==i)};
        n.style.display='flex';document.getElementById('prev').onclick=()=>go(i-1);document.getElementById('next').onclick=()=>go(i+1);
        addEventListener('keydown',e=>{if(e.key==='ArrowRight')go(i+1);if(e.key==='ArrowLeft')go(i-1)});go(0);
        </script></body></html>
        """
    }
}
