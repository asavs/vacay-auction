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

## Auth (prototype)

Send `X-Staff-Id: <id>` on every request except `GET /api/staff`.
Missing or unknown id: 401. Manager-only endpoint as non-manager: 403.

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
