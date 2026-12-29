use circle_gateway::{Config, Gateway};

#[tokio::main]
async fn main() {
    let cfg = Config::from_env().unwrap_or_else(|e| { eprintln!("{e}"); std::process::exit(2) });
    let addr = std::env::var("LISTEN").unwrap_or("0.0.0.0:8080".into());
    let l = tokio::net::TcpListener::bind(&addr).await.unwrap_or_else(|e| { eprintln!("cannot listen on {addr}: {e}"); std::process::exit(1) });
    println!("listening on {addr}");
    let stop = async { let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()).expect("signals"); tokio::select! { _ = term.recv() => {}, _ = tokio::signal::ctrl_c() => {} } };
    axum::serve(l, Gateway::new(cfg).router()).with_graceful_shutdown(stop).await.expect("server");
}
