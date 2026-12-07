import SwiftUI
import VacayKit

/// Manager: everything that has happened, newest first.
struct ActivityView: View {
    let client: APIClient
    @State private var events: [ActivityEvent] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Section { ErrorText(message: errorMessage) }
            } else if events.isEmpty && !isLoading {
                Text("Nothing has happened yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.summary)
                    Text(Self.timestamp(event.at))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Activity")
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            events = try await client.send(API.events())
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// RFC 3339 from the server, shown in the device's own time zone.
    static func timestamp(_ iso: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: iso) ?? {
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            return plain.date(from: iso)
        }()
        guard let date else { return iso }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
