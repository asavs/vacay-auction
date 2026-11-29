import SwiftUI
import VacayKit

struct ErrorText: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .font(.callout)
    }
}

struct BannerView: View {
    let banner: StatusBanner

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
            Text(banner.text)
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding()
        .foregroundStyle(color)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.12)))
    }

    private var color: Color {
        switch banner.tone {
        case .action: .accentColor
        case .success: .green
        case .warning: .orange
        case .info: .secondary
        }
    }

    private var icon: String {
        switch banner {
        case .youreUp: "hand.point.right.fill"
        case .waitingOnManager: "hourglass"
        case .peopleAhead: "person.3.fill"
        case .returned: "arrow.uturn.backward.circle.fill"
        case .approved: "checkmark.seal.fill"
        case .skipped: "forward.fill"
        case .notOpenYet: "lock.fill"
        case .closed: "flag.checkered"
        case .notInQueue: "person.fill.questionmark"
        }
    }
}

struct QueueStateBadge: View {
    let state: QueueState

    var body: some View {
        Text(state.label)
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    private var color: Color {
        switch state {
        case .waiting: .secondary
        case .current: .accentColor
        case .pendingApproval: .purple
        case .returned: .orange
        case .approved: .green
        case .skipped: .gray
        }
    }
}

struct QueueRow: View {
    let position: Int
    let entry: QueueEntry
    let isMe: Bool

    var body: some View {
        HStack(alignment: .top) {
            Text("\(position).")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.staff.name + (isMe ? " (you)" : ""))
                    .fontWeight(isMe ? .bold : .regular)
                if let bid = entry.bid, !bid.dates.isEmpty,
                   entry.state == .approved || entry.state == .pendingApproval {
                    Text(DateText.summary(bid.dates))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            QueueStateBadge(state: entry.state)
        }
    }
}

enum DateText {
    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func short(_ day: DayDate) -> String {
        "\(shortMonths[day.month - 1]) \(day.day)"
    }

    static func summary(_ days: [DayDate]) -> String {
        let sorted = days.sorted()
        let shown = sorted.prefix(6).map(short).joined(separator: ", ")
        return sorted.count > 6 ? "\(shown) +\(sorted.count - 6) more" : shown
    }
}
