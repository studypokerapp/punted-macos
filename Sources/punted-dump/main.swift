import Foundation
import PuntedCore
import PuntedStore

// Prints one JSON line per hand in the given .txt, .zip or folder, for comparing
// against the web app (tools/compare.mjs). With --html, prints the shareable page
// for the first hand instead.
struct Line: Encodable { let hand: Hand; let derived: Analysis }

var arguments = Array(CommandLine.arguments.dropFirst())
let html = arguments.first == "--html"
if html { arguments.removeFirst() }
guard let input = arguments.first else {
    FileHandle.standardError.write(Data("usage: punted-dump <file|zip|folder>\n".utf8))
    exit(2)
}
let encoder = JSONEncoder()
var unrecognized = 0
for file in try HandFiles.read(URL(fileURLWithPath: input)) {
    let parsed = Parser.parse(file.text)
    unrecognized += parsed.unrecognized.count
    if html, let first = parsed.hands.first {
        print(try HTMLExport.page(SharedHand(first.hand)))
        exit(0)
    }
    for (hand, _) in parsed.hands {
        FileHandle.standardOutput.write(try encoder.encode(Line(hand: hand, derived: Analyzer.analyze(hand))) + Data("\n".utf8))
    }
}
FileHandle.standardError.write(Data("unrecognized: \(unrecognized)\n".utf8))
