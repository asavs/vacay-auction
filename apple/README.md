# Vacay Auction: Apple client (prototype)

SwiftUI client for the vacation-bidding prototype. The Swift package is the source of
truth. The iOS app project is a thin host that is generated from `project.yml`.

```
apple/
  Package.swift                 iOS 17 / macOS 14, Swift 6
  Sources/VacayKit/             Models, DayDate, APIClient, view models (Foundation + Observation only)
  Sources/VacayUI/              SwiftUI views shared by iOS and macOS (RootView is the entry)
  Sources/VacayMac/             Minimal macOS app: `swift run VacayMac`
  Tests/VacayKitTests/          Decoding, request building (stubbed URLProtocol), view-model rules
  App/                          iOS app entry (VacayAuctionApp.swift) + Info.plist (ATS local networking)
  project.yml                   XcodeGen spec -> VacayAuction.xcodeproj (generated, gitignored)
```

## Build, test, run (command line)

```sh
cd apple
swift build
swift test
swift run VacayMac          # opens a macOS window
```

The backend is expected at `http://localhost:18427`. You can change the server URL on the
profile picker; it is saved in UserDefaults along with the chosen staff member.

## iOS app

```sh
brew install xcodegen       # once
cd apple
xcodegen generate           # writes VacayAuction.xcodeproj (gitignored; regenerate after editing project.yml)
open VacayAuction.xcodeproj # or build from the command line:
xcodebuild -project VacayAuction.xcodeproj -scheme VacayAuction \
  -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
```

- Target `VacayAuction` (iOS 17, bundle id `com.example.vacayauction`, no signing team)
  depends on the local package's `VacayUI` product, and `App/VacayAuctionApp.swift` just
  shows `RootView()`.
- The Info.plist is generated (`GENERATE_INFOPLIST_FILE`) and merged with `App/Info.plist`,
  which adds `NSAppTransportSecurity > NSAllowsLocalNetworking` so plain `http://localhost` works.
  The simulator reaches the Mac's localhost directly. A physical device needs the Mac's LAN IP
  entered as the server URL.
- To run on a device, set a team under Signing & Capabilities (or add `DEVELOPMENT_TEAM` to
  `project.yml`).

The `.xcodeproj` is not checked in. It is fully derived from `project.yml`, and generated
pbxproj files make noisy diffs.

## Calendar

The day picker and the Team calendar sheet both use
`MonthCalendar` in `Sources/VacayUI/MonthCalendar.swift`: one month at a time for the round's
year, with a previous/next chevron and a month menu above it. On iOS the month is Airbnb's
[HorizonCalendar](https://github.com/airbnb/HorizonCalendar) (pinned to 2.0.0, paged
horizontally, so a swipe moves a month). HorizonCalendar is UIKit-only, so `Package.swift` links
it for iOS only and the macOS build uses a SwiftUI grid behind the same header. Both draw each
day with `DayCell` in `CalendarViews.swift`.

## Notes on the API mapping

- JSON is snake_case and is mapped with `convertFromSnakeCase` / `convertToSnakeCase`.
- Dates are `DayDate` ("YYYY-MM-DD", integer calendar math, no `Date`/time zones).
  `submitted_at` / `decided_at` are kept as opaque strings.
- Every call except `GET /api/staff` sends `X-Staff-Id`.
- A non-2xx `{ "error": "..." }` message is shown in the UI as is.
- The round detail polls every 10 s while visible. Pull down to refresh in place. The rules sheet opens when a staff member can first bid that year. Dismissing it is remembered across clients.
