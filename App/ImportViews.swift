import PuntedStore
import SwiftUI

/// The first screen, before there are any hands: one big place to drop them.
struct WelcomeView: View {
    let targeted: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 76, height: 76)
                .background(Theme.accent.opacity(0.14), in: Circle())
            Text("Import your hands").font(.title.bold())
            Text("Drop GGPoker exports anywhere in this window.").foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                ForEach([".zip", ".txt", "folder"], id: \.self) { kind in
                    Text(kind).font(.caption.monospaced())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.raised, in: Capsule())
                }
            }
            Button(action: choose) { Text("Choose Files…").fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 14) }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .padding(.top, 6)
            Label("Your hands stay on this Mac.", systemImage: "lock.fill")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(targeted ? Theme.accent.opacity(0.08) : Theme.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(targeted ? Theme.accent : Theme.line, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
        .padding(24)
    }
}

/// A card over the window while importing, then with the outcome.
struct ImportCard: View {
    let progress: Double?
    let report: ImportReport?
    let done: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 14) {
                if let progress { running(progress) } else if let report { finished(report) }
            }
            .foregroundStyle(Theme.text)
            .padding(24)
            .frame(width: 360)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line))
            .shadow(radius: 30, y: 12)
        }
    }

    @ViewBuilder private func running(_ progress: Double) -> some View {
        Text("Importing hands…").font(.title3.bold())
        ProgressView(value: progress).tint(Theme.accent)
        Text(progress > 0 ? "\(Int(progress * 100))%" : "Reading files…").monospacedDigit().foregroundStyle(Theme.muted)
    }

    @ViewBuilder private func finished(_ report: ImportReport) -> some View {
        let problem = report.added == 0 && report.duplicates == 0
        Image(systemName: problem ? "exclamationmark.triangle.fill" : "checkmark")
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(problem ? Theme.loss : Theme.win)
            .frame(width: 56, height: 56)
            .background((problem ? Theme.loss : Theme.win).opacity(0.14), in: Circle())

        if report.added > 0 {
            VStack(spacing: 0) {
                Text(report.added.formatted()).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                Text(report.added == 1 ? "hand added" : "hands added").foregroundStyle(Theme.muted)
            }
        } else {
            Text(problem ? "No hands imported" : "Nothing new to add").font(.title3.bold())
        }

        if report.tagged > 0 { Text("Tagged \(report.tagged.formatted()) with \(report.tags.joined(separator: ", "))").foregroundStyle(Theme.accent) }

        if report.duplicates > 0 || !report.unrecognized.isEmpty || !report.failures.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if report.duplicates > 0 { row("Already in your library", report.duplicates) }
                if !report.unrecognized.isEmpty {
                    row("Couldn't be read", report.unrecognized.count)
                    Text(report.unrecognized[0]).font(.caption.monospaced()).foregroundStyle(Theme.muted)
                        .lineLimit(2).textSelection(.enabled)
                }
                ForEach(report.failures.prefix(3), id: \.self) { Text($0).font(.caption).foregroundStyle(Theme.loss) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10))
        }

        Button(action: done) {
            Text(report.added > 0 ? "View Hands" : "Close").fontWeight(.semibold).foregroundStyle(.black).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }

    private func row(_ title: String, _ count: Int) -> some View {
        HStack { Text(title); Spacer(); Text(count.formatted()).monospacedDigit().foregroundStyle(Theme.muted) }
    }
}
