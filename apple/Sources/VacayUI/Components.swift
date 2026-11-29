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
    let banner: Banner

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title)
                    .font(.headline)
                if let body = banner.body {
                    Text(body).font(.subheadline)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .foregroundStyle(color)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.12)))
    }

    private var color: Color {
        switch banner.tone {
        case "action": .accentColor
        case "success": .green
        case "warning": .orange
        default: .secondary
        }
    }

    private var icon: String {
        switch banner.kind {
        case "up": "hand.point.right.fill"
        case "pending": "hourglass"
        case "waiting": "person.3.fill"
        case "returned": "arrow.uturn.backward.circle.fill"
        case "approved": "checkmark.seal.fill"
        case "skipped": "forward.fill"
        case "draft": "lock.fill"
        case "closed": "flag.checkered"
        default: "info.circle.fill"
        }
    }
}

struct QueueStateBadge: View {
    let state: QueueState
    let label: String

    var body: some View {
        Text(label)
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

    var body: some View {
        HStack(alignment: .top) {
            Text("\(position).")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.staff.name + (entry.isYou ? " (you)" : ""))
                    .fontWeight(entry.isYou ? .bold : .regular)
                Text(entry.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            QueueStateBadge(state: entry.state, label: entry.stateLabel)
        }
    }
}

enum DateText {
    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func short(_ day: DayDate) -> String {
        "\(shortMonths[day.month - 1]) \(day.day)"
    }

    /// "Monday, January 11"
    static func long(_ day: DayDate) -> String {
        "\(weekdays[day.weekday]), \(MonthGrid.monthNames[day.month - 1]) \(day.day)"
    }

    /// "Dec 24 – Dec 26", or "Dec 25" for one day.
    static func span(_ start: DayDate, _ end: DayDate) -> String {
        start == end ? short(start) : "\(short(start)) – \(short(end))"
    }
}
