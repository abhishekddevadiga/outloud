import OutloudCore
import SwiftUI

struct StatsView: View {
    @ObservedObject var history: HistoryStore
    @State private var period = Period.week

    private enum Period: String, CaseIterable, Identifiable {
        case today = "Today", week = "Last 7 days", all = "All time"
        var id: Self { self }

        var start: Date {
            let today = Calendar.current.startOfDay(for: Date())
            switch self {
            case .today: return today
            case .week: return Calendar.current.date(byAdding: .day, value: -6, to: today) ?? today
            case .all: return .distantPast
            }
        }
    }

    var body: some View {
        let start = period.start
        let stats = DictationStats(history.entries.filter { $0.date >= start })
        VStack(alignment: .leading, spacing: 16) {
            Picker("Period", selection: $period) {
                ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tile("Average wait", seconds(stats.averageWait),
                     "Speech \(seconds(stats.averageSpeech)), cleanup \(seconds(stats.averageCleanup))")
                tile("Longest wait", seconds(stats.longestWait), "From letting go to having the text")
                tile("Words spoken", stats.words.formatted(), "In \(stats.dictations.formatted()) dictations")
                tile("Time saved", "About \(minutes(stats.secondsSaved))", "Compared with typing 40 words a minute")
            }

            Text(stats.cleanupFailures == 0
                ? "Cleanup worked every time."
                : "Cleanup failed \(stats.cleanupFailures.formatted()) of \(stats.dictations.formatted()) times, so the raw text was pasted. History shows why.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Based on the dictations in History. Deleting those removes them here too.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 480)
    }

    private func tile(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .semibold)).monospacedDigit()
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
        .accessibilityElement(children: .combine)
    }

    private func seconds(_ value: Double?) -> String {
        value.map { String(format: "%.1f s", $0) } ?? "–"
    }

    private func minutes(_ value: Double) -> String {
        let minutes = Int((value / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
