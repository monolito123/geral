//! Generates the message types from proto/circle.proto. `protox` is a compiler in Rust, so no protoc is needed.
fn main() {
    let dir = "../../proto";
    println!("cargo:rerun-if-changed={dir}/circle.proto");
    let files = protox::compile(["circle.proto"], [dir]).expect("circle.proto");
    prost_build::Config::new().compile_fds(files).expect("generate messages");
}
