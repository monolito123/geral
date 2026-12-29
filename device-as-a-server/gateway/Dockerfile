# docker build -f gateway/Dockerfile -t circle-gateway .      (from the folder device-as-a-server)
FROM rust:1-slim-bookworm AS build
RUN apt-get update && apt-get install -y --no-install-recommends cmake make gcc g++ perl
WORKDIR /src
COPY . .
RUN cargo build --release --locked -p circle-gateway

# No shell, no package manager, nothing to write to.
FROM gcr.io/distroless/cc-debian12:nonroot
COPY --from=build /src/target/release/circle-gateway /circle-gateway
EXPOSE 8080
ENTRYPOINT ["/circle-gateway"]
