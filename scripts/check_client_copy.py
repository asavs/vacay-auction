"""Check the shared English screen labels without building the three native UIs."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
APPLE = ROOT / "apple/Sources/VacayUI"
WEB = ROOT / "web/src"
WIN = ROOT / "windows/VacayAuction.App/Pages"

# Keep checks scoped to the screen. A matching label on another page cannot hide drift.
screens = (
    ("profiles", (APPLE / "RootView.swift", WEB / "views/Picker.tsx", WIN / "LoginPage.xaml"),
     ("Choose your profile", "No profiles available.")),
    ("year setup", (APPLE / "YearHomeView.swift", WEB / "views/YearHome.tsx", WIN / "RoundsPage.xaml.cs"),
     ("Add vacation year", "No vacation years yet", "Bidding hasn’t opened")),
    ("year fields", (APPLE / "RoundSettingsSheet.swift", WEB / "components/RoundSettingsSheet.tsx", WIN / "RoundsPage.xaml.cs"),
     ("Name (optional)", "People off per day")),
    ("manager actions", (APPLE / "RoundDetailView.swift", WEB / "views/RoundView.tsx", WIN / "RoundDetailPage.xaml.cs"),
     ("Open bidding?", "The first person’s turn starts now. Year settings will be locked.",
      "Request changes", "What needs to change?", "Send")),
    ("bidding home", (APPLE / "RoundDetailView.swift", WEB / "views/RoundView.tsx", WIN / "RoundDetailPage.xaml"),
     ("Round rules", "Team calendar", "Bidding order", "No staff in the bidding order.", "Withdraw bid")),
    ("calendar legend", (APPLE / "CalendarViews.swift", WEB / "components/Calendar.tsx", WIN / "TeamCalendar.xaml"),
     ("Partly booked", "Full", "Not available")),
    ("staff form", (APPLE / "StaffAdminView.swift", WEB / "components/AddStaffSheet.tsx", WIN / "StaffPage.xaml"),
     ("Add staff", "Seniority rank", "Vacation days")),
    # Web only so far: people ask to join, and the manager signs in with a passcode.
    ("joining", (WEB / "views/Picker.tsx", WEB / "components/JoinSheet.tsx"),
     ("Add my name",)),
    ("manager sign-in", (WEB / "views/Picker.tsx", WEB / "views/YearHome.tsx"),
     ("Manager passcode",)),
)

errors = []
for screen, paths, labels in screens:
    for path in paths:
        source = path.read_text()
        for label in labels:
            if label not in source:
                errors.append(f"{screen}: {path.relative_to(ROOT)} is missing {label!r}")

for path in screens[0][1]:
    source = path.read_text()
    for retired in ("Your team picks vacation days", "Select your name to enter the demo"):
        if retired in source:
            errors.append(f"{path.relative_to(ROOT)} still displays {retired!r}")

# Compare local defaults, leaving explicit server overrides available on every platform.
server = (ROOT / "backend/src/main.rs").read_text()
port = re.search(r'var\("PORT"\).*?unwrap_or\((\d+)\)', server)
if not port:
    errors.append("Could not identify the Rust server’s default port.")
else:
    url = f"http://localhost:{port[1]}"
    for path in (ROOT / "apple/Sources/VacayKit/APIClient.swift",
                 ROOT / "windows/VacayAuction.Core/Api/ApiClient.cs",
                 ROOT / "web/vite.config.ts"):
        if set(re.findall(r'http://localhost:\d+', path.read_text())) != {url}:
            errors.append(f"{path.relative_to(ROOT)} should default to {url}")

if errors:
    sys.exit("\n".join(errors))
print("Shared screen labels and local server defaults match across all three clients.")
