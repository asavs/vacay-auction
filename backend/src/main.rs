mod api;
mod bidding;
mod db;
mod feed;
mod models;
mod view;

use axum::{http::header, routing::get, Router};
use tower_http::{cors::CorsLayer, services::ServeDir};

#[tokio::main]
async fn main() {
    let port: u16 = std::env::var("PORT").ok().and_then(|p| p.parse().ok()).unwrap_or(18427);
    let db_path = std::env::var("DATABASE_PATH").unwrap_or_else(|_| "./vacay.db".into());
    let web_dir = std::env::var("WEB_DIR").unwrap_or_else(|_| "../web/dist".into());

    let conn = db::open(&db_path).unwrap_or_else(|e| panic!("failed to open database {db_path}: {e}"));
    if db::seed_demo_requested() {
        db::seed_demo(&conn).unwrap_or_else(|e| panic!("failed to seed demo data: {e}"));
    }
    let state = api::AppState::new(conn);

    // Turn deadlines: skip anyone whose clock ran out. Requests also check
    // first, so this only matters for rounds nobody is looking at.
    let ticker = state.clone();
    tokio::spawn(async move {
        let mut every = tokio::time::interval(std::time::Duration::from_secs(30));
        loop {
            every.tick().await;
            ticker.expire_turns();
        }
    });

    let app = Router::new()
        .route("/art/lake.jpg", get(|| async {
            (
                [(header::CONTENT_TYPE, "image/jpeg"), (header::CACHE_CONTROL, "public, max-age=86400")],
                include_bytes!("../assets/lake.jpg").as_slice(),
            )
        }))
        .nest("/api", api::router(state.clone()))
        .nest("/feeds", api::feed_router(state))
        .fallback_service(ServeDir::new(&web_dir))
        .layer(CorsLayer::permissive());

    let addr = format!("0.0.0.0:{port}");
    let listener = tokio::net::TcpListener::bind(&addr)
        .await
        .unwrap_or_else(|e| panic!("failed to bind {addr}: {e}"));
    println!("vacay backend listening on http://{addr} (db: {db_path}, web: {web_dir})");
    axum::serve(listener, app)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await
        .expect("server error");
}
