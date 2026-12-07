//! HTTP layer: routing, X-Staff-Id auth, JSON (de)serialisation and error mapping.

use std::sync::{Arc, Mutex};

use axum::{
    extract::{rejection::JsonRejection, rejection::PathRejection, FromRequestParts, Path, State},
    http::{request::Parts, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use chrono::Utc;
use rusqlite::Connection;
use serde_json::json;

use crate::bidding::{self, Error};
use crate::feed;
use crate::models::*;
use crate::view;

#[derive(Clone)]
pub struct AppState {
    pub db: Arc<Mutex<Connection>>,
}

impl AppState {
    pub fn new(conn: Connection) -> Self {
        Self { db: Arc::new(Mutex::new(conn)) }
    }

    fn with_db<T>(&self, f: impl FnOnce(&Connection) -> bidding::Result<T>) -> Result<T, ApiError> {
        let conn = self.db.lock().unwrap_or_else(|p| p.into_inner());
        f(&conn).map_err(ApiError::from)
    }

    /// Like `with_db`, but first skips anyone whose turn ran out, so a round is
    /// never served or changed with a stale clock between timer ticks.
    fn with_fresh_db<T>(&self, f: impl FnOnce(&Connection) -> bidding::Result<T>) -> Result<T, ApiError> {
        self.with_db(|c| {
            bidding::expire_turns(c, Utc::now())?;
            f(c)
        })
    }

    /// Skip anyone whose turn ran out. Called on a timer from `main`.
    pub fn expire_turns(&self) {
        if let Err(e) = self.with_db(|c| bidding::expire_turns(c, Utc::now())) {
            eprintln!("turn deadline check failed: {}", e.message);
        }
    }
}

// ---------------------------------------------------------------- errors

#[derive(Debug)]
pub struct ApiError {
    status: StatusCode,
    message: String,
}

impl ApiError {
    fn new(status: StatusCode, message: impl Into<String>) -> Self {
        Self { status, message: message.into() }
    }
}

impl From<Error> for ApiError {
    fn from(e: Error) -> Self {
        let status = match &e {
            Error::NotFound(_) => StatusCode::NOT_FOUND,
            Error::BadRequest(_) => StatusCode::BAD_REQUEST,
            Error::Forbidden(_) => StatusCode::FORBIDDEN,
            Error::Unauthorized(_) => StatusCode::UNAUTHORIZED,
            Error::Conflict(_) => StatusCode::CONFLICT,
            Error::Db(err) => {
                eprintln!("database error: {err}");
                StatusCode::INTERNAL_SERVER_ERROR
            }
        };
        ApiError::new(status, e.to_string())
    }
}

impl From<JsonRejection> for ApiError {
    fn from(r: JsonRejection) -> Self {
        ApiError::new(StatusCode::BAD_REQUEST, r.body_text())
    }
}

impl From<PathRejection> for ApiError {
    fn from(r: PathRejection) -> Self {
        ApiError::new(StatusCode::BAD_REQUEST, r.body_text())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.status, Json(json!({ "error": self.message }))).into_response()
    }
}

type ApiResult<T> = Result<T, ApiError>;

// ---------------------------------------------------------------- auth

/// The caller, identified by the `X-Staff-Id` header. Missing/unknown → 401.
/// A manager whose passcode is set must also send it in `X-Staff-Passcode`.
pub struct Caller(pub Staff);

impl Caller {
    fn require_manager(&self) -> ApiResult<()> {
        if self.0.is_manager() {
            Ok(())
        } else {
            Err(ApiError::new(StatusCode::FORBIDDEN, "manager access required"))
        }
    }
}

impl FromRequestParts<AppState> for Caller {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        let unauthorized = |m: &str| ApiError::new(StatusCode::UNAUTHORIZED, m);
        let raw = parts
            .headers
            .get("x-staff-id")
            .ok_or_else(|| unauthorized("missing X-Staff-Id header"))?;
        let id: i64 = raw
            .to_str()
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .ok_or_else(|| unauthorized("X-Staff-Id must be an integer staff id"))?;
        let passcode = parts.headers.get("x-staff-passcode").and_then(|v| v.to_str().ok());
        let staff = state.with_db(|c| bidding::authenticate(c, id, passcode))?;
        Ok(Caller(staff))
    }
}

// ---------------------------------------------------------------- routes

pub fn router(state: AppState) -> Router {
    Router::new()
        .route("/staff", get(list_staff).post(create_staff))
        .route("/join", post(join))
        .route("/join-requests", get(list_join_requests))
        .route("/join-requests/{id}/approve", post(approve_join))
        .route("/join-requests/{id}/reject", post(reject_join))
        .route("/me", get(me))
        .route("/me/passcode", axum::routing::put(set_passcode))
        .route("/me/feed", get(my_feed))
        .route("/years", get(year_home))
        .route("/rounds", get(list_rounds).post(create_round))
        .route("/rounds/{id}", get(get_round).put(update_round))
        .route("/rounds/{id}/rules-seen", axum::routing::put(mark_rules_seen))
        .route("/rounds/{id}/open", post(open_round))
        .route("/rounds/{id}/bids", post(submit_bid))
        .route("/rounds/{id}/skip", post(skip))
        .route("/bids/{id}/approve", post(approve_bid))
        .route("/bids/{id}/return", post(return_bid))
        .route("/bids/{id}/withdraw", post(withdraw_bid))
        .fallback(|| async { ApiError::new(StatusCode::NOT_FOUND, "no such API endpoint") })
        .with_state(state)
}

async fn list_staff(State(st): State<AppState>) -> ApiResult<Json<Vec<Staff>>> {
    st.with_db(bidding::list_staff).map(Json)
}

async fn create_staff(
    State(st): State<AppState>,
    caller: Caller,
    body: Result<Json<NewStaff>, JsonRejection>,
) -> ApiResult<(StatusCode, Json<Staff>)> {
    caller.require_manager()?;
    let Json(body) = body?;
    let staff = st.with_db(|c| bidding::create_staff(c, body))?;
    Ok((StatusCode::CREATED, Json(staff)))
}

async fn me(caller: Caller) -> Json<Staff> {
    Json(caller.0)
}

/// Ask to be added to the list. Open to anyone; the manager approves it.
async fn join(
    State(st): State<AppState>,
    body: Result<Json<NewJoin>, JsonRejection>,
) -> ApiResult<(StatusCode, Json<JoinRequest>)> {
    let Json(body) = body?;
    let request = st.with_db(|c| bidding::request_to_join(c, body))?;
    Ok((StatusCode::CREATED, Json(request)))
}

async fn list_join_requests(
    State(st): State<AppState>,
    caller: Caller,
) -> ApiResult<Json<Vec<JoinRequest>>> {
    caller.require_manager()?;
    st.with_db(bidding::list_join_requests).map(Json)
}

async fn approve_join(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<Staff>> {
    caller.require_manager()?;
    let Path(id) = id?;
    st.with_db(|c| bidding::approve_join(c, id)).map(Json)
}

async fn reject_join(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<bool>> {
    caller.require_manager()?;
    let Path(id) = id?;
    st.with_db(|c| bidding::reject_join(c, id))?;
    Ok(Json(true))
}

/// Set or clear this manager's sign-in passcode.
async fn set_passcode(
    State(st): State<AppState>,
    caller: Caller,
    body: Result<Json<PasscodeRequest>, JsonRejection>,
) -> ApiResult<Json<bool>> {
    caller.require_manager()?;
    let Json(body) = body?;
    st.with_db(|c| bidding::set_manager_passcode(c, caller.0.id, body.passcode.as_deref()))?;
    Ok(Json(true))
}

/// Where the caller's calendar feed lives. Managers get the unit-wide feed.
async fn my_feed(State(st): State<AppState>, caller: Caller) -> ApiResult<Json<serde_json::Value>> {
    let path = st.with_db(|c| feed::path_for(c, &caller.0))?;
    let scope = if caller.0.is_manager() { "unit" } else { "personal" };
    Ok(Json(json!({ "path": path, "scope": scope })))
}

/// Public calendar feeds: `/feeds/<token>.ics`. The token is the credential.
pub fn feed_router(state: AppState) -> Router {
    Router::new().route("/{file}", get(serve_feed)).with_state(state)
}

async fn serve_feed(State(st): State<AppState>, Path(file): Path<String>) -> Response {
    let token = file.strip_suffix(".ics").unwrap_or(&file);
    match st.with_db(|c| feed::calendar_for_token(c, token)) {
        Ok(Some(ics)) => ([(axum::http::header::CONTENT_TYPE, "text/calendar; charset=utf-8")], ics).into_response(),
        Ok(None) => ApiError::new(StatusCode::NOT_FOUND, "no such calendar feed").into_response(),
        Err(e) => e.into_response(),
    }
}

async fn year_home(State(st): State<AppState>, caller: Caller) -> ApiResult<Json<YearHome>> {
    st.with_fresh_db(|conn| bidding::year_home(conn, caller.0.is_manager())).map(Json)
}

async fn list_rounds(State(st): State<AppState>, caller: Caller) -> ApiResult<Json<Vec<Round>>> {
    let mut rounds = st.with_fresh_db(bidding::list_rounds)?;
    if !caller.0.is_manager() {
        rounds.retain(|round| round.status != "draft");
    }
    Ok(Json(rounds))
}

async fn create_round(
    State(st): State<AppState>,
    caller: Caller,
    body: Result<Json<NewRound>, JsonRejection>,
) -> ApiResult<(StatusCode, Json<Round>)> {
    caller.require_manager()?;
    let Json(body) = body?;
    let round = st.with_db(|c| bidding::create_round(c, body))?;
    Ok((StatusCode::CREATED, Json(round)))
}

async fn get_round(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<RoundDetail>> {
    let Path(id) = id?;
    st.with_fresh_db(|c| bidding::round_detail(c, id)).map(|d| Json(view::decorate(d, &caller.0)))
}

async fn mark_rules_seen(State(st): State<AppState>, caller: Caller, Path(id): Path<i64>) -> ApiResult<Json<bool>> {
    st.with_db(|c| bidding::mark_rules_seen(c, id, caller.0.id))?;
    Ok(Json(true))
}

/// Change a draft round's settings (partial: omitted fields stay as they are).
async fn update_round(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
    body: Result<Json<RoundUpdate>, JsonRejection>,
) -> ApiResult<Json<Round>> {
    caller.require_manager()?;
    let Path(id) = id?;
    let Json(body) = body?;
    st.with_db(|c| bidding::update_round(c, id, body)).map(Json)
}

async fn open_round(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<RoundDetail>> {
    caller.require_manager()?;
    let Path(id) = id?;
    st.with_db(|c| bidding::open_round(c, id)).map(|d| Json(view::decorate(d, &caller.0)))
}

async fn submit_bid(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
    body: Result<Json<BidRequest>, JsonRejection>,
) -> ApiResult<(StatusCode, Json<Bid>)> {
    let Path(id) = id?;
    let Json(body) = body?;
    let bid = st.with_fresh_db(|c| bidding::submit_bid(c, id, &caller.0, body.dates))?;
    Ok((StatusCode::CREATED, Json(bid)))
}

async fn skip(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<RoundDetail>> {
    caller.require_manager()?;
    let Path(id) = id?;
    st.with_fresh_db(|c| bidding::skip_current(c, id)).map(|d| Json(view::decorate(d, &caller.0)))
}

async fn approve_bid(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<RoundDetail>> {
    caller.require_manager()?;
    let Path(id) = id?;
    st.with_fresh_db(|c| bidding::approve_bid(c, id)).map(|d| Json(view::decorate(d, &caller.0)))
}

async fn withdraw_bid(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
) -> ApiResult<Json<RoundDetail>> {
    let Path(id) = id?;
    st.with_fresh_db(|c| bidding::withdraw_bid(c, id, &caller.0)).map(|d| Json(view::decorate(d, &caller.0)))
}

async fn return_bid(
    State(st): State<AppState>,
    caller: Caller,
    id: Result<Path<i64>, PathRejection>,
    body: axum::body::Bytes,
) -> ApiResult<Json<RoundDetail>> {
    caller.require_manager()?;
    let Path(id) = id?;
    // Body is optional here: an empty body means "no note".
    let req: ReturnRequest = if body.iter().all(u8::is_ascii_whitespace) {
        ReturnRequest::default()
    } else {
        serde_json::from_slice(&body)
            .map_err(|e| ApiError::new(StatusCode::BAD_REQUEST, format!("invalid JSON body: {e}")))?
    };
    st.with_fresh_db(|c| bidding::return_bid(c, id, req.note)).map(|d| Json(view::decorate(d, &caller.0)))
}
