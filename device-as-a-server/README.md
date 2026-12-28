# Device-as-a-server family safety and remote support app

[`architecture.md`](architecture.md) is the technical blueprint: seven sections, from network diagrams to store review. The other folders hold the parts of it that a computer can check, with the programs that check them.

Nothing here has run on a phone yet. The Kotlin and Swift code for the core's interface is generated, not compiled into an app. Phase 0 of the roadmap covers both.

| Folder | What it holds | How to check it | Result on December 28, 2026 |
| --- | --- | --- | --- |
| `sql/` | Database schema (section 4) and its tests | `python sql/test_schema.py` | 50 checks pass on SQLCipher 4.12.0 |
| `token/` | Permission token definition and a reference in Python (section 3.6) | `python token/token_ref.py` | 20 checks pass |
| `proto/` | All message definitions (section 3) and sample messages | See below | Compiles; sizes as in section 1.6 |
| `message-size/` | Measures each message as it would sit on a relay | `cargo run --release -- ../proto/payloads.json` | Largest event 14,171 bytes |
| `sim/` | Location filter and place alerts, simulated (section 2.5) | `python sim/track.py` and `python sim/geofence.py 250` | No false and no missed alert in 250 days per row |
| `stack/` | All chosen Rust libraries in one program (section 5.3) | `cargo test` | 2 tests pass on SQLCipher 4.21.0 |
| `boundary/` | Interface between the core and the phone apps (section 5.2) | See below | 10 checks pass |
| `diagrams/` | Mermaid sources and the roadmap drawing | `npm install`, `npx playwright install chromium`, then `npm test` | All 10 draw without errors |

## Setup

The results above come from Python 3.13, Rust 1.100 and Node.js 22 on Linux.

```bash
python -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
```

The first `cargo test` in `stack/` builds SQLCipher and OpenSSL from source, so it needs a C compiler, `make` and Perl.

## Sample messages

`payloads.json` is already there. To build it again after a change to `circle.proto`:

```bash
cd proto
python -m grpc_tools.protoc -I. --python_out=. circle.proto
python payloads.py
```

`sdp.js` recreates the three connection offers in `sdp_*.bin` with Chromium. It needs Playwright, which `diagrams/` installs.

## Interface between core and phones

```bash
cd boundary
cargo build
cargo run --bin uniffi-bindgen generate --library target/debug/libcircle_api.so \
  --language python --out-dir out/python --no-format
cp target/debug/libcircle_api.so out/python/
python test_boundary.py
```

On a Mac the library ends in `.dylib`. Use `--language kotlin` or `--language swift` for the phone code.
