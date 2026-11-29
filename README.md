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
| `GET /api/rounds` | signed in | Rounds |
| `POST /api/rounds` | manager | Create a draft round |
| `GET /api/rounds/{id}` | signed in | Round, queue and calendar |
| `POST /api/rounds/{id}/open` | manager | Open a draft; most senior person is up |
| `POST /api/rounds/{id}/bids` | person who is up | Submit days |
| `POST /api/bids/{id}/approve` | manager | Approve and advance the queue |
| `POST /api/bids/{id}/return` | manager | Send back with a note |
| `POST /api/rounds/{id}/skip` | manager | Skip the current person |

The bidding rules live in `backend/src/bidding.rs`.

## Not built yet

- Real sign-in, notifications (text or email), turn timeouts
- Letting a skipped person bid later
- Blackout dates, multiple passes, export
