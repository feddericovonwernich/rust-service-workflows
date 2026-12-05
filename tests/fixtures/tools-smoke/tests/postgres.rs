use testcontainers::{core::WaitFor, runners::AsyncRunner, GenericImage, ImageExt};

#[tokio::test]
async fn postgres_is_reachable() {
    let postgres = GenericImage::new("postgres", "17.2-alpine")
        .with_wait_for(WaitFor::message_on_stderr("database system is ready to accept connections"))
        .with_env_var("POSTGRES_PASSWORD", "postgres")
        .start()
        .await
        .expect("PostgreSQL container starts");
    let port = postgres.get_host_port_ipv4(5432).await.expect("mapped port");
    tokio::net::TcpStream::connect(("127.0.0.1", port))
        .await
        .expect("PostgreSQL is reachable");
}
