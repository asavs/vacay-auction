# Vacay Auction

Prototype for seniority-ordered vacation bidding: the most senior person picks days, the manager approves or returns the bid, and the next person is up. See `Vacation Bidding App Proposal.md` for the background.

One Rust backend, three clients that all speak the same JSON API.

| Folder | What | Status |
| --- | --- | --- |
| `backend/` | Rust (axum + SQLite) API; also serves the built web app | Builds, tests pass |
| `web/` | Vite + React + TypeScript, run with Bun | Builds; tested against the backend |
| `apple/` | Swift package (VacayKit, VacayUI, macOS launcher) + xcodegen iOS project | Builds; iOS app runs in the simulator |
| `windows/` | WinUI 3 / .NET 8 | Core builds on macOS. Native UI requires Windows |

Each folder has its own README with details.

## Run it

```bash
cd web && bun install && bun run build
```

```bash
cd backend && DATABASE_PATH=./preview.db cargo run
```

Open [Vacay](http://localhost:18427/). Rust serves both the website and the API. The local preview uses `backend/preview.db`. Rebuild the web bundle to update the running preview. Restart Rust on the same port and database after a backend change. A new preview database starts with a manager, six staff and a draft 2027 vacation year.

For a demo that already looks alive, add `SEED_DEMO=1` to the backend command on
a fresh database: the 2027 round opens with two approved bids and one waiting on
the manager. Delete the database file and restart to get back to the start.

On a phone, open the site in the browser and choose **Add to Home Screen** (iOS)
or **Install app** (Android): it runs full-screen with its own icon.

The iPhone simulator and a Windows client on the server host use the same URL. On a separate Windows PC or a physical phone, enter the server host’s LAN address and port 18427 under **Server connection**. A previously saved server address takes precedence over the default.

Other clients:

- For web development with hot reload, the optional Vite dev server proxies to the same Rust server on port 18427.
- macOS: `cd apple && swift run VacayMac`
- iOS: `cd apple && xcodegen generate`, then open `VacayAuction.xcodeproj` and run on a simulator
- Windows: see `windows/README.md`

## API

Base path `/api`, JSON, snake_case. Every call except `GET /api/staff` and `POST /api/join` needs an `X-Staff-Id` header. When the manager has set a passcode, manager calls also need `X-Staff-Passcode`. Errors come back as `{ "error": "message" }`.

## Signing in

There are no passwords for staff: you pick your profile on the sign-in screen. Two
informal layers narrow that down:

- **Joining** — "Add my name" on the sign-in screen asks the manager to add you.
  You only appear (and can sign in) after the manager approves you in the staff
  directory, where requests show under "Waiting for you".
- **Manager passcode** — the manager can set a passcode in Settings. Once set,
  signing in as the manager asks for it, and the server rejects every manager
  call without it.

## Activity log

Every change — joins, approvals, round settings, bids, staff edits and removals —
is written to an activity log in plain words ("Approved Avery Chen’s days.").
The manager finds it under **Settings → Activity**. The log keeps a person's name
even after they are removed from the list.

| Method and path | Who | Does |
| --- | --- | --- |
| `GET /api/staff` | anyone | Staff list, by seniority |
| `POST /api/staff` | manager | Add a person |
| `GET /api/me` | signed in | Current person |
| `GET /api/me/feed` | signed in | Path of your calendar feed |
| `GET /api/rounds` | signed in | Rounds |
| `POST /api/rounds` | manager | Create a draft round, optionally with its settings |
| `PUT /api/rounds/{id}` | manager | Change a draft round's settings (409 once open) |
| `GET /api/rounds/{id}` | signed in | Round, queue and calendar |
| `POST /api/rounds/{id}/open` | manager | Open a draft; most senior person is up |
| `POST /api/rounds/{id}/bids` | person who is up, or anyone skipped | Submit days (a skipped person's bid is late and never moves the queue) |
| `POST /api/bids/{id}/approve` | manager | Approve; an on-turn bid advances the queue, a late one does not |
| `POST /api/bids/{id}/return` | manager | Send back with a note (restarts the person's turn clock) |
| `POST /api/bids/{id}/withdraw` | the bid's owner | Take back a bid that is awaiting approval |
| `POST /api/rounds/{id}/skip` | manager | Skip the current person |

Round settings, chosen at creation and editable while the round is a draft: `approval` ("manager" or "auto"), `show_names` (bool), `turn_hours` (number or null for no limit) and `exceptions` (`[{ start_date, end_date, max_off, label }]`, days with a different daily limit; `max_off` 0 blocks them; ranges may not overlap). `PUT` takes any of these plus `name`, `year`, `max_off_per_day`; omitted fields stay as they are, and `exceptions` replaces the whole list.

The bidding rules live in `backend/src/bidding.rs`.

## What the backend decides

The clients are meant to be thin. `GET /api/rounds/{id}` (and every action that returns a round) is tailored to whoever is asking, by `backend/src/view.rs`:

- `viewer`: the status banner (kind, tone, title, body), whether you can bid (including a late bid after being skipped, flagged by `late_bid`), your allotment, days to preselect on a returned bid, your approved days. While a turn clock runs, the banner says how long is left ("1 day 3 hours left").
- `manager` (managers only): the message to show, whether the round can be opened, the bids to review (`reviews`, the on-turn bid first then late ones; `review` is the first of them), who can be skipped.
- Each queue entry carries `state_label`, a `detail` line and `is_you`; bids carry `date_ranges` ("Mon Jul 5 – Wed Jul 7") and `late`; rounds carry `status_label`, `rules` (short sentences to list as they are) and `turn_deadline_at`.
- Each calendar day carries its `count`, `limit`, `blocked` (nobody may be off) and `full`. Days with a non-default limit are listed even when nobody is off.
- Staff get other people's day counts, not their dates or return notes. If the round has `show_names`, staff also get other people's dates and who is off each day (`names`); return notes stay private. Managers see everything.

The backend also runs the turn clock: every 30 seconds, and before serving or changing a round, it skips anyone whose time ran out. The clock starts when someone is up, starts again when their bid is returned, and stops while their bid waits on the manager. A skipped person can still bid late, in an open or closed round, from whatever is left.

Web, Apple and Windows use the Rust round view for status messages, bidding order, manager reviews, available actions and date ranges. Edit `backend/src/view.rs` to change those decisions across clients. The signed-in home opens the active bidding year, then the latest closed year. Managers can also select drafts and add a vacation year in Settings or during first-year setup. The year picker appears when multiple years are visible.

The clients handle navigation, native controls and in-progress date selection. The profile picker uses the same illustration on all three platforms, served by Rust at `/art/lake.jpg`.

## Screen baseline

| Screen or state | What the user sees |
| --- | --- |
| Profile picker | Lake artwork, **Choose your profile**, names, rank or manager role. |
| Year home | The active year or latest closed year. Managers without a year see **Add vacation year**. Staff see **Bidding hasn’t opened**. |
| Waiting and bidding | Rust supplies the queue position, whose turn it is, the deadline when one applies, and the submit action. The selection counter reads **0 of 20 selected** for a 20-day allowance. |
| Pending and approved | Pending shows the requested dates and **Withdraw bid**. Approval names the date or range. Separate ranges appear under **Your days off**, beside the team calendar button. |
| Returned or late bid | A returned bid shows the manager’s note and lets the bidder revise their dates. A skipped bidder sees **You can bid late**. Time remaining is shown while a turn clock is running. |
| Rules and team calendar | **Round rules** opens at the start of a bidder’s turn. The calendar marks **Your days** or **Requested** and shows the visible month’s weeks. Names follow the year’s privacy setting. |
| Manager review | **Approve** or **Request changes**. The latter shows the person, dates and **What needs to change?** The action is **Send**. |
| Manager setup | **Add vacation year**, **Name (optional)**, **Year**, **People off per day**. **Open bidding** explains that the first turn starts and year settings lock. |
| Draft settings and date limits | **Edit settings** and **Add vacation year** use the same field names. A date-specific limit has a start date, end date, number of people off and optional label. |
| Staff directory | **Add staff** uses **Name**, **Email**, **Seniority rank** and **Vacation days**. |

Run `python3 scripts/check_client_copy.py` to check shared screen labels and local server defaults. The Rust view tests cover the wording for bidding states.

Web and Apple also support editing draft settings, approval mode, turn limits, calendar privacy and date-specific limits. Windows currently offers the basic creation form. On web, **Settings → Add to your calendar** offers **Subscribe** and **Copy link** for a private feed. These are feature differences across clients.

## Calendar feed

`GET /feeds/<token>.ics` is a standard calendar subscription feed, so approved days show up in Apple Calendar, Google Calendar or Outlook. Staff get their own days; a manager's feed shows everyone's. It needs no header: the token in the link is the credential, so treat the link as private. The web app has an "Add to your calendar" card; the Apple and Windows apps do not link to it yet. Calendar apps on other devices need the backend at an address they can reach, not `localhost`.

## Not built yet

- Real sign-in, notifications (text or email), including a warning before a turn runs out
- Multiple passes
- A way to reset a leaked calendar feed link
