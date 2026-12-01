use sqlx::PgPool;
use std::net::TcpListener;
use zero2prod::{configuration::get_config, startup::run};

#[tokio::main]
async fn main() -> std::io::Result<()> {
    let cfg = get_config().expect("Failed to read configuration.");
    let conn = PgPool::connect(&cfg.database.connection_string())
        .await
        .expect("Failed to connect to Postgres");
    let addr = format!("127.0.0.1:{}", cfg.application_port);
    let listener = TcpListener::bind(addr)?;
    run(listener, conn)?.await
}
