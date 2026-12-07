# vacay-auction backend

Rust (axum + tokio + rusqlite/SQLite) API for the vacation bidding prototype.

## Run

```sh
cd backend
DATABASE_PATH=./preview.db cargo run  # listens on http://0.0.0.0:18427
cargo test           # bidding rule tests (in-memory SQLite)
```

On first run against an empty database it seeds a manager (Morgan Reyes, id 1),
six staff (ids 2-7, seniority ranks 1-6, allotments 20/18/16/14/12/10) and a
draft round "2027 Vacation Bid" (max 2 off per day).

To start over, stop the server and delete the database file.

## Environment

| Variable        | Default      | Meaning                                         |
|-----------------|--------------|-------------------------------------------------|
| `PORT`          | `18427`       | Listen port (bound on 0.0.0.0)                  |
| `DATABASE_PATH` | `./vacay.db` | SQLite file (created if missing)                |
| `WEB_DIR`       | `../web/dist`| Static files served at `/` for non-`/api` paths |
| `SEED_DEMO`     | unset        | `1` fills a fresh seeded draft round with two approved bids and one waiting on the manager, for demos |

## Auth (prototype)

Send `X-Staff-Id: <id>` on every request except `GET /api/staff` and `POST /api/join`.
Missing or unknown id: 401. Manager-only endpoint as non-manager: 403.

Two informal layers sit on top of that:

- **Join requests.** `POST /api/join` takes `{ "name", "email" }` from anyone and
  stores a *pending* profile. Pending profiles do not appear in `GET /api/staff`
  and cannot sign in (401). The manager lists them with `GET /api/join-requests`
  and settles each with `POST /api/join-requests/{id}/approve` or `.../reject`.
  Approved people start at the most junior rank + 1 with 20 vacation days.
- **Manager passcode.** `PUT /api/me/passcode` with `{ "passcode": "..." }`
  (manager only) sets it; `null` or an empty string clears it. Once set, every
  request from the manager must also send `X-Staff-Passcode: <passcode>`, and a
  missing or wrong one is 401 `"manager passcode required"`. It is stored as a
  SHA-256 hash. There is still no per-person credential for staff: they sign in
  by picking their name, so treat this as friction, not authentication.

## Endpoints added for joining

| Call | Who | What |
| --- | --- | --- |
| `POST /api/join` | anyone | ask to be added (201 with the request) |
| `GET /api/join-requests` | manager | pending requests, oldest first |
| `POST /api/join-requests/{id}/approve` | manager | make the person active |
| `POST /api/join-requests/{id}/reject` | manager | delete the request |
| `PUT /api/me/passcode` | manager | set or clear the passcode |
| `PUT /api/staff/{id}` | manager | partial update: name, email, seniority_rank, allotment_days, role |
| `DELETE /api/staff/{id}` | manager | remove a person (refused while they have bids or the current turn) |
| `GET /api/events` | manager | the activity log, newest first (200 entries) |

Every successful change writes one line to `events` in plain words: who did it,
what they did, and when. The actor's name is copied into the row, so the log
still reads correctly after a person is removed. A seniority change is refused
while any round is open because it would reshuffle a queue in progress.


## Status codes

- `200` reads and actions that return a `RoundDetail`
- `201` creates: `POST /api/staff`, `POST /api/rounds`, `POST /api/rounds/{id}/bids`
- `400` validation errors (bad dates, over allotment, day full, malformed JSON)
- `401` / `403` auth, including "not your turn to bid" (403)
- `404` unknown round/bid or API route
- `409` wrong state (round not open/draft, bid not pending, already have a pending bid)

Every error body is `{ "error": "message" }`.

## Layout

- `src/bidding.rs` bidding rules (validation, queue advancement) and their tests
- `src/api.rs` HTTP handlers, auth extractor, error mapping
- `src/db.rs` schema and seed data
- `src/models.rs` JSON types
