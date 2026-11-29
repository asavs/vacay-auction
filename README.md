# Vacay Auction

Prototype for seniority-ordered vacation bidding: the most senior person picks days, the manager approves or returns the bid, and the next person is up. See `Vacation Bidding App Proposal.md` for the background.

One Rust backend, three clients that all speak the same JSON API.

| Folder | What | Status |
| --- | --- | --- |
| `backend/` | Rust (axum + SQLite) API; also serves the built web app | Builds, tests pass |
| `web/` | Vite + React + TypeScript, run with Bun | Builds; tested against the backend |
| `apple/` | Swift package (VacayKit, VacayUI, macOS launcher) + xcodegen iOS project | Builds; iOS app runs in the simulator |
| `windows/` | WinUI 3 / .NET 8 | Written on a Mac, never compiled |

Each folder has its own README with details.

## Run it

```bash
cd web && bun install && bun run build
```

```bash
cd backend && cargo run
```

Then open http://localhost:8080. The first run seeds a manager, six staff and a draft 2027 round. Sign-in is a name picker; there are no passwords in the prototype.

If port 8080 is taken, run the backend with `PORT=8090 cargo run` and use that port instead. The Apple and Windows apps have a Server field on the sign-in screen; `bun run dev` proxies to 8080 (change `vite.config.ts`).

Other clients:

- Web with hot reload: `cd web && bun run dev`
- macOS: `cd apple && swift run VacayMac`
- iOS: `cd apple && xcodegen generate`, then open `VacayAuction.xcodeproj` and run on a simulator
- Windows: see `windows/README.md`

## API

Base path `/api`, JSON, snake_case. Every call except `GET /api/staff` needs an `X-Staff-Id` header. Errors come back as `{ "error": "message" }`.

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

Clients keep only what is local to the screen: the days being picked, layout, icons and colours. To change wording or who may do what, edit `view.rs`, not the clients. The web and Apple apps work this way; the Windows app still computes its own and ignores the new fields.

Both apps use the Apple system palette (blue for action, green approved, orange returned or partly taken, purple awaiting approval, grey for waiting and full). The web values are at the top of `web/src/styles.css`.

## Calendar feed

`GET /feeds/<token>.ics` is a standard calendar subscription feed, so approved days show up in Apple Calendar, Google Calendar or Outlook. Staff get their own days; a manager's feed shows everyone's. It needs no header: the token in the link is the credential, so treat the link as private. The web app has an "Add to your calendar" card; the Apple and Windows apps do not link to it yet. Calendar apps on other devices need the backend at an address they can reach, not `localhost`.

## Not built yet

- Real sign-in, notifications (text or email), including a warning before a turn runs out
- Multiple passes
- A way to reset a leaked calendar feed link
