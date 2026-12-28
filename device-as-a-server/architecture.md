# Device-as-a-server family safety and remote support app: architecture blueprint

Snapshot of December 28, 2026. The files beside this one hold the parts that a machine can check: see [README.md](README.md).

## Decisions up front: where the brief collides with iOS and Android

The app can ship with no central database, but not with zero server code. One small stateless gateway is unavoidable, because Apple and Google only accept pushes signed with the developer’s own keys. Everything else runs on the phones, on Nostr relays, or on STUN/TURN.

Sixteen points of the brief have to change, because the operating systems forbid them as written. Section 7 adds what the two stores refuse, and what ships instead.

| # | The brief asks for | What the platform allows | What this design does |
| --- | --- | --- | --- |
| 1 | No developer server at all | Push credentials are [app-level secrets](https://github.com/marmot-protocol/marmot/blob/master/features/push-notifications.md) that cannot ship inside an app. TURN logins need a secret too. | A stateless gateway holds the push keys and one TURN secret. It has no accounts, no database, and never sees content. |
| 2 | Ed25519 / X25519 keys inside Secure Enclave and Keystore | [Secure Enclave](https://developer.apple.com/documentation/cryptokit/secureenclave) supports P-256, ML-KEM and ML-DSA only. | Curve25519 keys are software keys, encrypted at rest by a hardware key. A separate hardware P-256 key co-signs risky grants after biometrics. |
| 3 | iOS mirroring through ReplayKit | iOS 27 moved capture to [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit); the [ReplayKit broadcast handler](https://developer.apple.com/documentation/replaykit/rpbroadcastsamplehandler) ends there. | ScreenCaptureKit on iOS 27 and later. The broadcast extension stays only for iOS 26 and older. |
| 4 | Remote camera and surround audio on demand | Android [refuses camera and microphone services started from the background](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start). iOS [prohibits background camera use](https://developer.apple.com/documentation/avfoundation/avcapturesession/interruptionreason/videodevicenotavailableinbackground). | The person holding the phone taps to start, every time. A spare phone can be armed in person as a monitor. A lost phone rings; it never listens. |
| 5 | Pre-authorised Android screen access | [MediaProjection](https://developer.android.com/media/grow/media-projection) asks for consent every session and stops when the screen locks. | Trusted helpers skip the PIN, never the system dialog. The app never taps that dialog for the user. |
| 6 | Overlays and assisted control on both platforms | iOS has no public API to inject touches, draw over other apps, read SMS, or toggle Wi-Fi and Bluetooth. Other apps’ notifications go [only to accessories, and only in the EU](https://developer.apple.com/documentation/accessorynotifications). | An iPhone can control an Android phone, but can itself only be viewed. Annotations reach it as marked-up stills. |
| 7 | Remote wipe | [`wipeData()` throws](https://developer.android.com/reference/android/app/admin/DevicePolicyManager) for the main user on apps targeting Android 14+. iOS wipe needs MDM. | Remote wipe erases this app’s vault only. Full wipe hands off to Find Hub or Find My. |
| 8 | NIP-44 as the end-to-end layer | [NIP-44](https://github.com/nostr-protocol/nips/blob/master/44.md) states it has no forward secrecy and no post-compromise security. | Every message is Double Ratchet ciphertext first. Nostr gift wraps are only the envelope. |
| 9 | Automatic LAN discovery | Apps targeting Android 17 need the runtime permission [`ACCESS_LOCAL_NETWORK`](https://developer.android.com/privacy-and-security/local-network-permission), which also gates local WebRTC candidates. iOS [asks too](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). | The app asks when the user first opens a LAN feature. If refused, traffic uses internet paths. |
| 10 | Maximum-volume ring through `STREAM_ALARM` | Android 17 [silently drops background audio](https://developer.android.com/about/versions/17/changes/bg-audio) without the right service and exact-alarm access. iOS needs the [Critical Alerts entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts). | Android rings from a foreground service with alarm audio. iOS uses a critical push, or [AlarmKit](https://developer.apple.com/documentation/alarmkit) as fallback. |
| 11 | Telegram webhooks on the phone | A webhook needs a public HTTPS address, which a phone does not have. | One elected phone polls the Bot API. Telegram can read bot messages, so the app says so before linking. |
| 12 | Phones answer history queries on demand | iOS [advises two or three background pushes an hour at most](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) and guarantees none. | Each phone copies its own encrypted history to authorised peers as it is written. Live queries only fill gaps. |
| 13 | Clipboard auto-sync | Android 10+ [limits clipboard reads](https://developer.android.com/about/versions/10/privacy/changes) to the app in focus. iOS 16+ [prompts](https://developer.apple.com/documentation/uikit/uipastecontrol) unless the user taps Paste. | Auto-sync works while the app is on screen. A tile, the share sheet and a notification button cover the rest. |
| 14 | `READ_SMS` / `SEND_SMS` | Google Play [limits both to default handlers and named exceptions](https://developer.android.com/guide/topics/permissions/default-handlers). Android 17 [withholds one-time codes for three hours](https://developer.android.com/about/versions/17/behavior-changes-17). | The Play build mirrors message notifications and replies through their own reply button. Full SMS needs a granted exception or the direct build. |
| 15 | The complete Life360 feature set | Dispatch centres, roadside help and identity protection are staffed services, not software. | Out of scope. SOS alerts the user’s own contacts and opens the emergency dialer. |
| 16 | A session notification that cannot be dismissed | Android 14 and later lets people swipe away ongoing notifications, except calls. | Sessions with voice use the call notification. Any other returns at once if dismissed, beside the system’s own indicators (section 3.11). |

### Five rules the whole design follows

1. The phone that owns the data decides. Every command is checked there against its own grants; a helper’s claims carry no weight.
2. No camera, microphone or screen stream starts without a tap on the phone being viewed.
3. Every live session names the connected person and offers one tap to end everything. Nothing runs hidden.
4. Sharing is mutual and visible. Each member sees who can see them, and a pause shows to the circle.
5. Features degrade instead of failing: LAN, then peer-to-peer, then relays, then Telegram or SMS.

### Four decisions are yours

| Decision | Recommended default | What changes if you choose otherwise |
| --- | --- | --- |
| Do children’s phones come first? | Launch for adults and teens who each install and accept. Add a child mode later. | Child monitoring brings Google Play’s monitoring-tool flag and Families rules, plus parental-consent law, from day one. |
| Is there an Android build outside Google Play? | Yes, from Phase 3, signed by a [verified developer](https://developer.android.com/developer-verification). | Without it, SMS inbox access and full file access depend on Google’s exceptions. |
| Who runs the push gateway? | You do, with the code public and the build reproducible. | Only Android can avoid it, through UnifiedPush. iOS cannot. |
| Oldest systems supported? | Android 10 and iOS 17, with newer features switched on by version. | A floor of iOS 18 and Android 12 removes older code for location sessions and Bluetooth permissions, and leaves older phones out. |

The spec uses the placeholder name `circle/1` for every protocol identifier. Numbers marked *target* must be measured on devices; numbers marked *simulated* come from scripts, not phones.

## 1. Hybrid serverless architecture and network diagrams

Each phone is its own server: it stores its data, decides who may read it, and answers peers directly. Relays and the push gateway only carry sealed bytes between phones that cannot reach each other at that moment.

### 1.1 System map

```mermaid
flowchart TB
  subgraph PA["Phone A"]
    A1["App screens<br/>Compose or SwiftUI"] --- A2["Rust core<br/>keys, sync, transports"]
    A2 --- A3[("SQLCipher<br/>own data and peer copies")]
  end
  subgraph PB["Phone B"]
    B1["App screens"] --- B2["Rust core"]
    B2 --- B3[("SQLCipher")]
  end
  A2 <-->|"Tier 1: mDNS + QUIC, same Wi-Fi"| B2
  A2 <-->|"Tier 2: WebRTC, direct or TURN"| B2
  A2 <-->|"Tier 3: gift-wrapped events"| R["Three Nostr relays<br/>hold ciphertext until read"]
  R <--> B2
  A2 -.->|"what is my address?"| S["Public STUN"]
  A2 -.->|"sealed wake request"| G["Push gateway<br/>no accounts, no database"]
  G -.-> P["APNs / FCM"]
  P -.->|"wakes the app"| B2
  A2 -.->|"optional, owner's own bot"| T["Telegram Bot API"]
```

### 1.2 Who owns each kind of data

| Data | Authority | Copies | When the owner is unreachable |
| --- | --- | --- | --- |
| Live position | The moving phone | One sealed, self-replacing record on relays | Members see the last position and its age |
| Location history, trips | The phone that recorded them | Members granted `loc.history` | The member’s own copy answers |
| Places, membership, roles | Circle admins, through a signed log | Every circle phone | Works fully offline |
| Emergency (ICE) card | The person it describes | Every circle phone | Works fully offline |
| Files, photos, app list | The phone that stores them | Catalogue pages and thumbnails only, if allowed | Catalogue browsable; files marked offline |
| Notifications, SMS | The phone that received them | Held in memory on the paired phone | Not available |
| Permission grants | The phone being accessed | The holder keeps its token | Expire by time |
| Audit log | The phone being accessed | Signed checkpoints on circle phones | Tampering still detectable |

### 1.3 How a message picks its route

```mermaid
flowchart TD
  M["Something to send"] --> L{"Peer linked<br/>on this LAN?"}
  L -->|yes| T1["Tier 1: QUIC"]
  L -->|no| W{"WebRTC link<br/>already open?"}
  W -->|yes| T2["Tier 2: DataChannel or media track"]
  W -->|no| K{"Live or bulk?"}
  K -->|"stream, file, control"| O["Offer over Nostr 21059"]
  O --> Y{"Peer answers<br/>within 3 s?"}
  Y -->|yes| T2
  Y -->|no| PW["Wake push, then offer again"]
  PW --> Y
  K -->|"small message"| N{"Internet?"}
  N -->|yes| T3["Tier 3: Nostr 1059 or slot"]
  N -->|no| Q["Outbox, plus BLE hop<br/>to nearby members"]
  T3 -->|"SOS and crash only"| F["Also Telegram<br/>and SMS composer"]
```

Every message has a UUIDv7 id, so the same message may travel several routes and is applied once. SOS and crash alerts use every route at the same time instead of choosing one.

### 1.4 Tier 1: direct LAN link

```mermaid
sequenceDiagram
  autonumber
  participant V as Viewer phone
  participant L as Wi-Fi LAN
  participant O as Owner phone
  O->>L: mDNS advertise _circle1._udp, random name, salt, tags
  V->>L: mDNS browse _circle1._udp
  L-->>V: salt, tags, port
  Note over V: Recompute the tag for each known device.<br/>No match means a stranger: ignore it.
  V->>O: QUIC + TLS 1.3, ALPN circle/1, client certificate
  O-->>V: Server certificate, handshake done
  Note over V,O: Each side pins the other's Ed25519 key<br/>to the signed circle log
  V->>O: SessionOpen(token for file.read, proof)
  O->>O: Check grant, write audit entry, show banner
  O-->>V: SessionReady(scopes, seconds left)
  par up to 8 streams
    V->>O: BlockRequest(transfer, index)
  and
    O-->>V: 1 MiB block, checked against its SHA-256
  end
  Note over V,O: Wi-Fi drops: missing blocks are asked for again over Tier 2
```

| Item | Specification |
| --- | --- |
| Discovery | `_circle1._udp` over mDNS (Bonjour). `NsdManager` on Android; `NWBrowser` and `NWListener` on iOS, because [raw multicast needs an extra entitlement](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). |
| TXT record | `v=1`; `s` = 8 random bytes, renewed hourly and on every network change; `t` = one 8-byte tag per circle. |
| Tag | First 8 bytes of HMAC-SHA256(circle LAN key, `s` + device id). Outsiders cannot link two sightings. |
| Transport | QUIC v1, TLS 1.3, 0-RTT off (replay risk), idle timeout 30 s, keep-alive 10 s. |
| Why not HTTP/3 | Both ends are ours, so its semantics add nothing. The Rust `h3` crate is still at 0.0.9. `BlockRequest` gives the same byte ranges. |
| UDP blocked | WebSocket over TLS 1.3 on TCP, same port number, certificates and messages. |
| Multicast filtered | LAN addresses also travel in sealed `EndpointInfo` messages, so phones try each other directly. |
| Mobile hotspot | Same procedure. The host is also tried at the default gateway address. |
| Unknown networks | No advertising on networks the user has not marked as trusted. |
| Speed *target* | 200 Mbps or more through a Wi-Fi 6 router. Both hops share the air, so a hotspot link is faster than a router. |

Screen, camera and voice also work with no internet. They use WebRTC with local candidates only, and exchange SDP over the QUIC control stream, so there is one media stack.

### 1.5 Tier 2: WebRTC across the internet

```mermaid
sequenceDiagram
  autonumber
  participant H as Helper phone
  participant R as Nostr relays
  participant G as Push gateway
  participant T as Target phone
  H->>R: 21059: SessionRequest(screen.view, annotate)
  R-->>H: OK false, "mute: no one was listening"
  H->>G: POST /v1/wake, sealed handle + ciphertext
  G->>T: APNs or FCM push
  T->>R: Connect, AUTH with inbox key, subscribe
  T->>T: Consent screen: who, what, how long
  Note over T: Owner taps Allow and confirms<br/>with a code or biometrics
  T->>R: 21059: SessionGrant(token) + SDP offer
  R-->>H: forwarded
  H->>R: 21059: SessionOpen(proof) + SDP answer
  R-->>T: forwarded
  par trickle ICE
    H->>R: candidates
  and
    T->>R: candidates
  end
  H->>T: ICE checks: direct path first, TURN last
  T->>H: DTLS, fingerprint must match the signed SDP
  T->>T: System capture dialog, then the track starts
  T-->>H: Video + DataChannels
  Note over T: Helper's name and STOP ALL<br/>stay on screen
```

Step 2 matters: [NIP-01](https://github.com/nostr-protocol/nips/blob/master/01.md) lets a relay answer that nobody was listening to an ephemeral event. The sender then wakes the phone at once instead of waiting for a timeout.

| Item | Specification |
| --- | --- |
| STUN | Two public servers from different operators, no login. |
| TURN | Username = expiry time, password = HMAC of it, valid 10 minutes. The gateway mints both; the TURN server stores nothing. |
| Address privacy | Circle members connect directly. Helpers from outside the circle are forced through TURN, so neither side learns the other’s IP address. |
| Restart | Network change triggers an ICE restart with a higher `generation`. A session survives 30 s without a path. |
| Bitrate *targets* | Screen 0.3 to 2.5 Mbps, camera 0.5 to 2.5 Mbps, voice 24 to 32 kbps. |
| Files over TURN | Off until the user agrees, because relayed bytes cost the operator money. |

### 1.6 Tier 3: Nostr as mailbox and signalling path

```mermaid
sequenceDiagram
  autonumber
  participant D as Travelling phone
  participant Q as Its outbox
  participant R as Nostr relays
  participant M as Member phones
  loop no signal
    D->>Q: New fix, stored encrypted
  end
  Note over D: Signal returns
  Q->>R: 30078 slot: last position, replaces the old one
  Q->>R: 1059 to each history viewer: batches of 128 fixes
  R-->>Q: OK from 2 of 3 relays: mark as sent
  M->>R: On wake: AUTH, read slots, read inbox since last visit minus 48 h
  R-->>M: Slots + waiting gift wraps
  M->>M: Unwrap, decrypt, drop duplicates, store, redraw
  M->>R: Kind 5: delete the wraps addressed to me
```

The 48-hour overlap in step 5 is required, not cautious. [NIP-59](https://github.com/nostr-protocol/nips/blob/master/59.md) tells senders to back-date gift wraps, so a reader that trusts `created_at` would skip new mail.

| Relay requirement | Reason |
| --- | --- |
| [NIP-42](https://github.com/nostr-protocol/nips/blob/master/42.md) login before serving 1059 or 30078 | Only the inbox owner can list its events. |
| [NIP-40](https://github.com/nostr-protocol/nips/blob/master/40.md) expiry | Wraps carry a 9-day expiry from their back-dated timestamp, so at least 7 days remain. |
| Accepts events dated 48 h in the past | Some relays reject old timestamps. The app tests this before using a relay. |
| `max_message_length` of 16,384 bytes or more ([NIP-11](https://github.com/nostr-protocol/nips/blob/master/11.md)) | The largest message, a 4 KB piece of SOS audio, measures 14.2 KB. File blocks never go through relays. |
| Three relays from different operators; two OKs count as sent | One operator can neither censor nor lose a message alone. The user can replace any of them. |

Real messages were pushed through the chosen libraries (`vodozemac` 0.12, `nostr` 0.45.12) with SDP taken from Chromium, to size the traffic:

| Message | Protobuf | As gift wrap | As slot |
| --- | --- | --- | --- |
| Last position | 113 B | 2,567 B | 984 B |
| History batch, 32 fixes | 407 B | 3,247 B | 1,496 B |
| History batch, 128 fixes | 1,350 B | 5,979 B | 3,200 B |
| SOS opening | 139 B | 2,567 B | 984 B |
| SDP offer with video and audio | 1,544 B | 5,979 B | not used |
| ICE candidate | 200 B | 2,567 B | not used |

A phone that writes 190 slots and 700 fixes a day therefore sends each relay about 0.19 MB, plus 36 KB for each person allowed to see its history.

### 1.7 Optional Telegram bridge

```mermaid
sequenceDiagram
  autonumber
  participant S as Phone in trouble
  participant T as Telegram Bot API
  participant C as Contact in Telegram
  participant B as Bridge phone
  participant R as Nostr relays
  S->>R: Sos(OPEN) to every circle device
  S->>T: sendMessage + sendLocation(live_period)
  T-->>C: Alert and a moving map pin
  loop while SOS is open
    S->>T: editMessageLiveLocation
  end
  C->>T: Taps "I'm on it"
  B->>T: getUpdates, long poll
  T-->>B: callback_query from an allowed user id
  B->>R: SosReply(ON_MY_WAY) to the circle
  R-->>S: "Ana is on it"
```

- **Setup.** The owner creates a bot and scans its token. The token is stored encrypted by the hardware key and never leaves the circle.
- **One poller.** A 60-second lease names the single phone that polls. An open SOS takes the lease first, then a charging Android phone, then any Android phone. iPhones poll only while the app is open.
- **Live pin.** It starts with a `live_period` of one hour, which [each edit can extend](https://core.telegram.org/bots/api#editmessagelivelocation), so a dead phone’s pin ends within the hour. Its message id is stored, and a restarted app can still move or end it. It moves every 10 seconds, which stays under Telegram’s [20 messages a minute per group](https://core.telegram.org/bots/faq#my-bot-is-hitting-limits-how-do-i-avoid-this) even if edits count.
- **Who may command.** Only numeric Telegram user ids on the owner’s allowlist. Usernames are ignored because they can be reassigned.
- **What it may do.** `/where`, `/ring` and SOS replies. Never camera, microphone, screen, files, SMS or wipe.
- **Disclosure.** Before linking, the app states that Telegram can read every bridged message. The medical card is never sent; the alert says it is in the app.
- **Webhooks.** People with their own server may point a webhook at it and republish to Nostr. Telegram then [refuses polling](https://core.telegram.org/bots/api#getting-updates), so the phones stop asking. The app does not need a webhook.

### 1.8 Push gateway: the one server component

The gateway turns a sealed handle into an APNs or FCM push and forgets it. It is a few hundred lines, open source, and restarts with nothing to restore.

| Call | Request | Reply |
| --- | --- | --- |
| `POST /v1/wake` | Sealed handle, class, up to 2,800 bytes of ciphertext, collapse key, lifetime in seconds | 202 sent on, 410 handle dead, 429 slow down |
| `POST /v1/turn` | Sealed handle, as proof of a real install | TURN addresses, user name and password for 10 minutes |
| `GET /v1/keys` | none | Current and next HPKE public keys |

- **Sealed handle.** The phone encrypts its push token, app id, allowed classes and a 7-day expiry to the gateway’s HPKE key, padded to 512 bytes. It gives a different handle to each peer. Peers cannot read the token; the gateway keeps no copy.
- **Payload size.** [APNs](https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification) and [FCM](https://firebase.google.com/docs/cloud-messaging/customize-messages/set-message-type) both accept 4,096 bytes. A sealed SOS frame is 251 bytes, so the alert itself travels inside the push and works even if every relay is down.
- **Abuse limits.** Counters per handle live in memory for one hour. Classes outside the handle’s list are refused.
- **Google’s limits.** A phone takes [20 collapsible pushes in a burst](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas), then one every 3 minutes. Only location and silent wakes carry a collapse key. Alerts, SOS and calls never do.
- **Expelled members.** Their old handle can still wake the phone until it expires, at most 7 days. The payload fails authentication and is dropped.
- **Visible text.** Apple and Google see only “New family alert”. The phone replaces it after decrypting.
- **Android without Google.** The direct build can use UnifiedPush and skip the gateway.

### 1.9 Surviving in the background

The app sleeps by default and lets the operating system wake it. A service or location session runs only while the person moves, someone is watching live, or an SOS is open.

```mermaid
stateDiagram-v2
  [*] --> Still
  Still --> Moving: fence exit, activity change or significant motion
  Moving --> Still: 5 min without movement
  Moving --> Driving: in vehicle, or above 5 m/s for 20 s
  Driving --> Moving: on foot, or below 2 m/s for 3 min
  Moving --> Live: a member opens the map
  Driving --> Live: a member opens the map
  Live --> Moving: no viewer for 60 s
  Moving --> SOS: hold, button or crash
  Driving --> SOS: hold, button or crash
  SOS --> Moving: closed by the owner
```

#### Android

| Job | Component and API | Why it may start | Limit to design around |
| --- | --- | --- | --- |
| Tracking while still | `FusedLocationProviderClient`, `GeofencingClient` and activity transitions, each with a `PendingIntent` | No service needed; the system wakes the app | [Fence alerts take 2 to 3 minutes](https://developer.android.com/develop/sensors-and-location/location/geofencing) in the background; 100 fences per app |
| Trip, live view, SOS | `ForegroundService`, type `location` | [Listed exemptions](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start): fence or activity event, high-priority FCM, notification tap | Needs `ACCESS_BACKGROUND_LOCATION`. FCM [demotes urgent pushes](https://firebase.google.com/docs/cloud-messaging/android-message-priority) when a week of them showed the user nothing |
| LAN, data links, BLE | Service type [`connectedDevice`](https://developer.android.com/develop/background-work/services/fgs/service-types) with `CHANGE_WIFI_MULTICAST_STATE`, `MulticastLock` | A session or live map is open | Stopped 60 s after the last peer leaves |
| Screen sharing | Type `mediaProjection`, started right after the consent result | The user just approved it | One display per consent; ends at screen lock |
| Camera, microphone | Types `camera`, `microphone` | App visible, or the user tapped its notification or widget | Any other start throws `SecurityException` |
| Voice calls | `androidx.core.telecom`, type `phoneCall`, `CallStyle` notification | User answers | Needs `MANAGE_OWN_CALLS` |
| Large transfers | [User-initiated data transfer job](https://developer.android.com/develop/background-work/background-tasks/uidt) on Android 14+, `dataSync` service before | Scheduled while the app is visible | `dataSync` is capped at [6 hours a day](https://developer.android.com/develop/background-work/services/fgs/timeout) |
| Heartbeat, outbox, pruning | `WorkManager`: 15-minute periodic work, expedited work for the outbox | Always allowed | Doze delays it to maintenance windows |
| Doze exemption | `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Google lists [family safety apps](https://developer.android.com/training/monitoring-device-state/doze-standby) as an acceptable use | The user may refuse; FCM and fences still work |
| Ring, escort deadline | `AlarmManager.setAlarmClock()` with `SCHEDULE_EXACT_ALARM` | The user grants it in settings | [Not granted by default](https://developer.android.com/develop/background-work/services/alarms/schedule) on new installs |
| After a reboot | `BOOT_COMPLETED` receiver restores fences and alarms | System broadcast | Vault keys are locked until [first unlock](https://developer.android.com/privacy-and-security/direct-boot); the circle sees “restarted, locked” |
| Vendor task killers | Peers notice missed heartbeats; the phone shows vendor-specific steps | none | Cannot be solved in code |

#### iOS

| Job | API | What wakes the app | Limit to design around |
| --- | --- | --- | --- |
| Tracking while still | [`startMonitoringSignificantLocationChanges()`](<https://developer.apple.com/documentation/corelocation/cllocationmanager/startmonitoringsignificantlocationchanges()>), visits, `CLMonitor` | These [relaunch a terminated app](https://developer.apple.com/documentation/corelocation/requesting-authorization-to-use-location-services) under Always permission | At least 500 m and 5 minutes apart; 20 monitored places |
| Trip, live view, SOS | `CLLocationUpdate.liveUpdates()`, [`CLBackgroundActivitySession`](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background), `CLServiceSession(.always)` | Location background mode | Sessions must be recreated at once after a relaunch |
| “Where are you now?” | [Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension) | A `location` push, even if the app is not running | Only for sharing with people the owner approved; about 360 pushes a day |
| Sync hint | [Silent push](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) | `content-available` | 2 to 3 an hour, 30 s each, dropped after a force-quit |
| SOS, session request | Alert push plus Notification Service Extension, `interruption-level` `critical` or `time-sensitive` | The extension decrypts and rewrites the alert | `critical` needs Apple’s entitlement |
| Incoming voice | [PushKit with CallKit](https://developer.apple.com/documentation/pushkit/responding-to-voip-notifications-from-pushkit) | VoIP push | Every such push must show a call; never use it as a silent wake |
| Screen sharing | iOS 27+: `SCStream` and the [`screen-capture`](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes) mode. Older: broadcast extension | The user picks in the system sheet | Background stability on iOS 27 must be proven on devices first |
| Large transfers | [`BGContinuedProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados) on iOS 26+ | Started in the foreground by a tap, shows progress | The user can cancel; older systems pause when the app closes |
| Pruning, indexing | `BGAppRefreshTask`, `BGProcessingTask` | When the system chooses | Never for anything urgent |
| After a reboot | Keychain class `AfterFirstUnlockThisDeviceOnly` | none | Dark until first unlock, like Android |

**Extensions are separate endpoints.** The location and notification extensions run while the main app may also be running. Sharing one ratchet between two processes would reuse message keys. Each extension therefore has its own endpoint number, its own sessions and its own small database file, which the main app merges later.

### 1.10 What outsiders can still learn

Content is sealed everywhere except Telegram. Metadata is reduced, not eliminated.

| Observer | Can see | Reduced by |
| --- | --- | --- |
| Relay operator | IP address, event time and size, a rotating inbox key | Weekly inbox keys, size padding built into NIP-44, three separate operators |
| STUN or TURN operator | Both IP addresses, duration, volume | Short-lived logins, no logging, direct paths inside the circle |
| Push gateway | Sender’s IP, handle, class, time | No logs, memory-only counters, optional oblivious HTTP relay in front |
| Apple, Google | That this phone got a push from this app | Sealed payload, one generic sentence |
| Telegram | Everything in bridged alerts | Opt-in, no medical data |
| Someone on the same Wi-Fi | That a phone offers `_circle1` | Rotating tags, silence on untrusted networks |
| A circle member | Whatever the owner shared | Revocation stops new data. Copies already received cannot be recalled |

### 1.11 What happens when a part fails

| Failure | Effect | What still works |
| --- | --- | --- |
| One relay down | None | Two of three are enough |
| All relays down | No offline mail or new WebRTC sessions | LAN, open links, and SOS inside the push payload |
| Gateway down | Sleeping iPhones are not woken | Phones with an open socket; SOS also goes to Telegram and the SMS composer |
| TURN down | Pairs behind strict NATs cannot stream | Direct pairs, and every small message |
| No internet at all | No remote features | Same-LAN features, BLE hop, local history, medical card, crash detection |
| Phone switched off | No new data | Last position, copied history, cached catalogue |
| Phone lost or stolen | Its keys are at risk | An admin revokes the device; every circle key and grant rotates in one step |

## 2. Complete feature-by-feature matrix, Android vs. iOS

Android can do all 20 features. In the Google Play build, the file browser (9) and SMS (15) are partial, and app installs (10) and remote control (11) need Google’s approval. An iPhone fully supports 13 as the phone being helped or watched. The other seven are limited by iOS itself: file browser, app transfer, remote control, background camera, SMS and notification mirroring, lock and wipe, and quick settings.

The three tables map APIs, channels and limits. The specifications after them give each feature’s messages, permission, method and safeguards. Channel names (`telemetry`, `blk0` and so on) are defined in section 3.

### 2.1 Part I: family location and safety

| Feature | Android APIs | iOS APIs | Channel | Background | Hard iOS limit |
| --- | --- | --- | --- | --- | --- |
| **1. Live location, anti-jitter** | `FusedLocationProviderClient`, `ActivityRecognitionClient`, `TYPE_SIGNIFICANT_MOTION`, optional `WifiRttManager` | `CLLocationUpdate.liveUpdates()`, `CMMotionActivityManager`, `CLBackgroundActivitySession`, location push extension | Live: `telemetry` or QUIC datagram. Otherwise slot 30078 | Both: the OS wakes the app on movement | No Wi-Fi RTT. A closed app gets a fix every 500 m, or by location push |
| **2. History, timeline** | SQLCipher, `WorkManager` | SQLCipher, `BGProcessingTask` | 1059 batches; gaps over QUIC or `msg` | Both: copied to viewers while moving | Sparse points after a force-quit |
| **3. Places and alerts** | `GeofencingClient` as wake-up; engine in Rust | `CLMonitor` circular conditions; engine in Rust | 1059 plus alert push | Both: the OS wakes the app, the engine confirms | 20 monitored places; the app swaps in the nearest |
| **4. Device health** | `BatteryManager`, `PowerManager.getBatteryDischargePrediction()`, `NetworkCallback`, `TelephonyDisplayInfo` | `UIDevice.batteryLevel`, `NWPathMonitor`, `CTTelephonyNetworkInfo`, `CLLocationManager.authorizationStatus` | Inside the slot; 1059 on change | Both: sent at every wake | No battery-life estimate. No signal if permission is removed while the app is closed |
| **5. Driving, crash** | `SensorManager` accelerometer, gyroscope, pressure; `HIGH_SAMPLING_RATE_SENSORS` | `CMMotionManager`, `CMAltimeter`, SafetyKit `SACrashDetectionManager` | On-device; alerts use every route | Both: only in the Driving state, kept alive by the location session | [SafetyKit](https://developer.apple.com/documentation/safetykit) needs an entitlement and iPhone 14+; one app per phone receives it |
| **6. SOS** | In-app hold, widget, `TileService`, BLE button through `CompanionDeviceManager`; services `location` and `microphone` | App Intents on the Action button, Lock Screen and widgets; BLE button | Every route at once | Both: runs until closed | Volume and side buttons cannot be hooked |
| **7. Check-ins, escorts** | `AlarmManager.setAlarmClock()`, notification actions | Live Activity, scheduled local notifications | 1059; each watcher also holds the deadline | Both: watchers’ phones keep the deadline | No background timer; a local notification is scheduled ahead |
| **8. No-signal breadcrumbs, BLE** | `BluetoothLeAdvertiser`, `BluetoothLeScanner`, GATT server, `WifiP2pManager` | `CBCentralManager`, `CBPeripheralManager` with state restoration, `MultipeerConnectivity` | BLE beacon and GATT; outbox afterwards | Android: full. iPhone: scans for this app’s service only | A backgrounded iPhone’s beacon is [found only by iPhones scanning for it](<https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/startadvertising(_:)>) |

### 2.2 Part II: files, screen, camera, audio and device tools

| Feature | Android APIs | iOS APIs | Channel | Background | Hard iOS limit |
| --- | --- | --- | --- | --- | --- |
| **9. File and media browser** | `MediaStore`, `ACTION_OPEN_DOCUMENT_TREE`, `ContentResolver.loadThumbnail()`, Media3 `Transformer` | PhotoKit, `UIDocumentPickerViewController` folder bookmarks, `AVAssetWriter` | QUIC; `fs`, `blk0` to `blk3` | Android: served from a `connectedDevice` service. iPhone: only while the app is open | Photos plus folders the user picked. No general Downloads access |
| **10. File, folder, app transfer** | User-initiated transfer job, `PackageInstaller`, `<queries>` launcher list, `startLocalOnlyHotspot()` | Share sheet, `BGContinuedProcessingTask`, `NEHotspotConfiguration` | QUIC streams; `blk0` to `blk3` | Android: continues. iPhone: continues on iOS 26+ with visible progress | No app list, app sharing or app installs |
| **11. Screen, control, annotation** | `MediaProjection`, `AccessibilityService.dispatchGesture()`, `performGlobalAction()`, `TYPE_ACCESSIBILITY_OVERLAY` or `TYPE_APPLICATION_OVERLAY` | iOS 27+: `SCContentSharingPicker`, `SCStream`. Older: `RPSystemBroadcastPickerView` extension | WebRTC video; `input`, `pointer`, `annot` | Android: ends at screen lock. iPhone: controlled by the system | View only: no touch injection, no drawing over other apps |
| **12. Remote camera** | Camera2 with a custom libwebrtc `VideoCapturer`, service type `camera` | `AVCaptureSession`, `AVCaptureDevice.torchMode` | WebRTC video; `ctl` | Android: continues if started on screen. iPhone: never | Camera stops when the app leaves the screen |
| **13. Surround audio, voice** | `AudioRecord`, service type `microphone`, Core-Telecom `CallsManager` | `AVAudioSession`, background mode `audio`, CallKit, PushKit, PushToTalk | WebRTC Opus | Both: continues after a start on screen or an answered call | Recording cannot be started remotely |
| **14. Clipboard, links** | `ClipboardManager`, `TileService`, share target, `ACTION_PROCESS_TEXT` | `UIPasteControl`, Share Extension, App Intents | `msg` or 21059 | Receiving: notification with Copy. Sending: user action | No background read; a prompt appears without the paste control |
| **15. Notifications, SMS** | `NotificationListenerService`, `RemoteInput`; direct build: `SmsManager`, `Telephony.Sms` | Viewer only; `MFMessageComposeViewController` | `msg`, else 21059; never stored | Android: full | Cannot read other apps’ notifications or any SMS |
| **16. Ring, lock, wipe** | Foreground service, `USAGE_ALARM`, `DevicePolicyManager.lockNow()` | Critical alert, or AlarmKit | 21059 plus push | Both, while the phone has a network | No remote lock or wipe |
| **17. Quick settings, diagnostics** | `Settings.Panel`, `WRITE_SETTINGS`, `AudioManager`, `StatFs`, `ActivityManager.MemoryInfo` | `UIScreen.brightness`, `openSettingsURLString`, `ProcessInfo`, volume capacity keys for its own screen | `ctl` or 1059 | Reports: both. Changes: only with a session open | Opens only its own settings page |

### 2.3 Part III: identity, medical card, Wi-Fi presence

| Feature | Android APIs | iOS APIs | Channel | Background | Hard iOS limit |
| --- | --- | --- | --- | --- | --- |
| **18. Identity, key verification** | Keystore AES-GCM and P-256, StrongBox, CameraX QR scan | Secure Enclave P-256, Keychain, `DataScannerViewController` | QR code, in person | Not needed | The Enclave cannot hold Curve25519 keys |
| **19. Offline medical card** | SQLCipher, optional lock-screen notification | SQLCipher, optional widget | 1059, copied to every circle phone | Works offline | Cannot write to Apple’s Medical ID |
| **20. Wi-Fi presence** | `NetworkCallback(FLAG_INCLUDE_LOCATION_INFO)`, `WifiInfo.getBSSID()` | `NEHotspotNetwork.fetchCurrent()` | Checked locally; sent as a place event | Android: on connect. iPhone: only when another event wakes the app | Needs the [Wi-Fi info entitlement and precise location](<https://developer.apple.com/documentation/networkextension/nehotspotnetwork/fetchcurrent(completionhandler:)>); no join event |

### 2.4 Permission tiers used by every feature

Each feature needs one or more named scopes. The owner’s phone checks the scope on every command, writes an audit entry, applies a rate limit, and offers the stop button. The specifications below do not repeat those four safeguards.

| Tier | Scopes | What the owner does | Longest grant |
| --- | --- | --- | --- |
| 0: part of joining a circle | `loc.live`, `health.read`, `ring` | Accepts when joining; can pause at any time | 365 days |
| 1: low risk | `loc.history`, `drive.read`, `clip.push`, `url.push`, `voice.call`, `diag.read`, `annotate` | Turns on one switch per person | 90 to 365 days |
| 2: private data or device changes | `clip.sync`, `file.read`, `file.write`, `app.list`, `notif.read`, `notif.reply`, `sms.read`, `sms.send`, `lock`, `vault.wipe`, `settings.assist` | Turns on the switch and confirms with biometrics | 90 days |
| 3: live screen, camera, microphone, control | `screen.view`, `screen.control`, `cam.view`, `mic.listen` | Same as tier 2, plus a tap on this phone at every session | 90 days |

### 2.5 Specifications, Part I: family location and safety

#### 1. Live location and anti-jitter engine

Raw GPS never reaches the map. A filter in the Rust core first decides whether the phone really moved, and only then publishes a point.

- **Wire.** `LocationBatch` with one fix, in the phone’s 30078 slot. `LiveControl` from a viewer switches on 2-second updates over `telemetry` or a QUIC datagram, 60 seconds at a time.
- **OS permission.** Android: `ACCESS_FINE_LOCATION` first, `ACCESS_BACKGROUND_LOCATION` later on its own screen, `ACTIVITY_RECOGNITION`. iOS: While Using first, Always after the first place is created, plus Motion & Fitness.
- **Safeguards.** The owner sees who is watching live. Pausing shows “paused” to the circle and never sends a fake position.

| Step | Rule |
| --- | --- |
| Gate | Drop fixes older than 10 s or with accuracy worse than 100 m. After 5 minutes without a better one, show the last as “approximate”. |
| Filter | Constant-velocity Kalman per axis. Measurement variance = max(accuracy, 3 m)² / 2.3. Process noise by activity: still 0.02, walking 0.6, cycling 1.2, driving 3.0 m/s². |
| Outliers | Reject a fix beyond the 99.9 % gate (χ² = 13.8) and coast on the prediction. Jump only when three odd fixes agree with each other. |
| Stationary lock | While still, output the accuracy-weighted mean. Release after two moving readings in a row. |
| Publish | Only if the position moved more than max(30 m, accuracy), or a heartbeat is due. |

In simulation, a phone on a bedside table “walked” 12.9 km in eight hours of raw fixes. The engine published 12 m. In city driving the median error hardly changed (7.4 m raw, 7.3 m filtered), while the worst 0.1 % fell from 290 m to 86 m. The filter removes jumps and drift; it does not make GPS itself more exact (*simulated*).

| State | Sampling | Published | Battery under 20 % |
| --- | --- | --- | --- |
| Still | None; motion sensor, fences and Wi-Fi keep watch | Heartbeat every 15 min | 30 min |
| Walking | 15 s | 60 s or 100 m | 2 min |
| Cycling | 5 s | 45 s or 150 m | 2 min |
| Driving | 2 s | 30 s | 60 s |
| Being viewed live | 1 to 2 s | 2 s over the direct link | 10 s |
| SOS | 1 s | 2 s direct, 10 s through relays | Unchanged |

Wi-Fi RTT reaches [1 to 2 m with three responding access points](https://developer.android.com/develop/connectivity/wifi/wifi-rtt), but Android throttles it in the background and iOS has no equivalent. It only refines the map while it is open indoors. Accelerometer and gyroscope decide still or moving. They are not integrated into a position, because phone-grade errors grow within seconds.

#### 2. Location history and route timeline

Every fix has a per-phone sequence number that is never reused. A viewer therefore knows exactly which points are missing and asks for them by number.

- **Wire.** 1059 batches of 128 fixes to each holder of `loc.history`, plus `TripSummary`. `HistoryWant` and `HistoryHave` fill gaps over a direct link.
- **Trips and stops.** A trip starts when the phone is moving and 150 m from its last stop. It ends after 5 minutes without movement, so traffic lights and fuel stops stay inside the trip.
- **Map path.** Douglas–Peucker simplification with a 10 m tolerance. Raw fixes stay until they expire.
- **Retention.** The author picks 7, 30 or 90 days. The number travels in every batch, and every copy sets its own deletion date from it.
- **Size.** Five phones for 90 days make 315,000 points and 45 MB. One person’s day loads in 1.4 ms (measured on a server CPU).
- **Safeguards.** History is separate from live location and off by default. Revoking it sends `HistoryPurge`. Unmodified apps obey; a tampered app could keep its copy, and the screen says so.

#### 3. Places, arrivals and departures

False alerts come from trusting a single fix. This engine waits for several fixes that agree, plus evidence that the phone really moved.

| Change | Everything that must hold |
| --- | --- |
| Outside to inside | Distance + half the accuracy is under the radius, for 60 s and 3 fixes. Joining a known router of that place counts at once. |
| Inside to outside | Distance − accuracy is over the radius + 50 m, for 120 s and 3 fixes. The phone is off that place’s Wi-Fi. Two moving readings in a row within the last 5 minutes. |
| Always | The engine reads the filtered position, and ignores fixes worse than 100 m. |

False alerts per day, *simulated* over 250 days per row with a 100 m place:

| Situation | Single-fix check | Extra 50 m only | This engine |
| --- | --- | --- | --- |
| Asleep at home | 23.7 | 16.7 | 0 |
| At home, 85 m from the centre | 367.3 | 22.0 | 0 |
| Neighbour 210 m away, stays in | 3.8 | 3.4 | 0 |
| Neighbour 210 m away, commutes | 2.3 | 2.0 | 0 |
| Leaves and returns once | 12.4 | 8.8 | 0 |

None of 500 real crossings was missed. Half the alerts came within 68 s with home Wi-Fi and 120 s with GPS alone; 95 % came within 135 s.

- **Wire.** `PlaceDef` to the circle, highest version wins. `PlaceWatch` states who is told about whom. `PlaceEvent` goes out as 1059 plus an alert push.
- **Wake-up.** The OS fence is 100 m larger than the place and only wakes the engine. iOS monitors the 18 nearest places plus one fence around the current position.
- **Safeguards.** `PlaceWatch` is also sent to the person it names, so nobody is fenced in secret. That person can mute any rule.

#### 4. Device health and connectivity

- **Wire.** `DeviceHealth` inside every slot update. Losing GPS or location permission sends a 1059 at once.
- **Time to empty.** Android 12+ reads `getBatteryDischargePrediction()`. Otherwise the app fits a line through the last three hours of samples, after at least a 5 % drop.
- **Network type.** `NetworkCapabilities` and [`getDataNetworkType()` with `READ_BASIC_PHONE_STATE`](https://developer.android.com/reference/android/telephony/TelephonyManager) on Android 13+; `serviceCurrentRadioAccessTechnology` on iOS.
- **Wi-Fi presence.** The circle sees “on Home Wi-Fi”. The network name and router address never leave the phone, because a router address can be looked up to a street address.
- **Alerts.** Location permission, GPS, precise location or notifications switched off, after 10 minutes. A pause chosen by the owner shows as a pause.
- **Silence.** After three missed heartbeats the circle sees “no contact since 14:05”. The app cannot tell a dead battery from a missing signal or an uninstall, and does not guess.
- **Safeguards.** Only holders of `health.read` see these values. The owner’s own screen shows exactly what the others see.

#### 5. Driving and crash detection

All sensor work stays on the phone. A crash opens an SOS; it never dials an emergency number by itself.

| Stage | Starting value, to be tuned on recorded drives |
| --- | --- |
| Arm | Speed of 24 km/h or more in the last 30 s |
| Impact | Peak of 4 g or more, and a speed change of 8 km/h or more within 150 ms |
| Stop | GPS speed under 8 km/h within 10 s |
| Supporting evidence | Sharp rotation; a cabin pressure pulse from the barometer, on Android. These add points and never decide alone. |
| Reject | Free fall for 150 ms before the peak while the car keeps moving: the phone was dropped |
| Act | Score of 70 or more: 30-second loud countdown, then SOS with cause `CRASH` |

- **iPhone 14 and later.** SafetyKit delivers Apple’s own detection if Apple grants the entitlement and the owner picks this app.
- **Trip events.** Hard braking: 3 m/s² or more for 1 s. Rapid acceleration: 3 m/s² or more for 2 s. Phone use: handling above 15 km/h, plus screen-on time on Android.
- **Wire.** `DriveStats` inside `TripSummary`, only for holders of `drive.read`, which each member switches on.
- **Safeguards.** An “I was a passenger” button removes the trip from the statistics. Raw samples never leave the phone.

#### 6. SOS and silent emergency

| Time | What happens |
| --- | --- |
| 0 s | 3-second hold, BLE button, widget or Action button. A 10-second countdown starts, with an obvious Cancel. |
| 10 s | `Sos(OPEN)` leaves on every route at once: open links, relays, a critical push carrying the ciphertext, Telegram and BLE. |
| Every 2 to 10 s | Position over direct links every 2 s, `Sos(UPDATE)` through relays every 10 s. After 15 minutes, once a minute. |
| 60 s without an answer | Second push. The phone offers the emergency dialer and an SMS already filled in with the coordinates. |
| Until closed | Only the owner closes it, with biometrics or PIN. `SosReply` shows who has seen it and who is on the way. |

- **Silent mode.** No sound and a plain screen, haptic feedback only. The system’s own location and microphone indicators still show.
- **Medical card.** Already on every circle phone. The alert only names its version.
- **Audio.** A 30-second ambient recording, if the owner enabled it beforehand. It needs the app on screen or the iPhone Action button, because both systems refuse a microphone start from the background. Without a direct link it travels as 15 `SosClip` pieces of 4 KB, each 14.2 KB once wrapped.
- **Triggers.** Volume and side buttons are not used: Apple’s guideline 2.5.9 forbids it, and Android reserves the power button for its own SOS.
- **Safeguards.** A test mode marks every message as a test. The text never claims to reach the emergency services.

#### 7. Check-ins, bubbles and timed escorts

The watchers’ phones hold the deadline, so an escort still raises the alarm if the traveller’s phone is dead.

- **Check-in.** `CheckIn` with the best fix obtained in 8 seconds and an optional note. Without location permission, Android shows its [one-time location button](https://developer.android.com/guide/topics/permissions/private-alternatives/location-button) instead. A member can also ask for a check-in; answering is voluntary.
- **Bubble.** `SharingState(CITY, until)` for 1 to 6 hours. The position snaps to a fixed 5 km grid, because random noise could be averaged out. The screen says beforehand that SOS and crash alerts still send the exact position.
- **Escort.** `Escort(RUNNING, due, grace, destination)`. Every watcher schedules a local alarm for the deadline plus 5 minutes. Android uses `setAlarmClock()`; on iOS the notification extension schedules a local notification.
- **Arrival.** The place engine ends the escort by itself. Extending takes one tap. Without either, both sides escalate and the traveller’s phone opens an SOS with cause `ESCORT`.
- **Safeguards.** Only the traveller can start an escort.

#### 8. No-signal breadcrumbs and BLE hop

Offline fixes wait encrypted in the outbox. When the signal returns, the current position goes first and the history follows in batches.

| BLE item | Specification |
| --- | --- |
| Advertisement | 128-bit service id. Android adds an 8-byte rotating tag in the scan response. iOS [allows only a name and service ids](<https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/startadvertising(_:)>), so an iPhone’s tag is read after connecting. |
| Exchange | GATT service with one write and one notify characteristic. Sealed `Frame` messages of up to 4 KB, cut to the link’s MTU. |
| Store and carry | Each phone carries up to 64 frames for circle members, for 24 hours and 3 hops. It cannot read them. The first carrier with internet posts them to the relays. |
| Distance | “Near” or “out of range” only. Signal strength does not give metres. |
| Battery | Low-power scanning, and only in a trip mode that the user starts. |

- **OS permission.** Android 12+: `BLUETOOTH_SCAN`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, without the `neverForLocation` flag, because the scan does reveal who is near. iOS: Bluetooth, with both Bluetooth background modes.
- **Wi-Fi Direct.** Android to Android only, for files and voice at camp. iPhones use Multipeer Connectivity among themselves.
- **Limits.** A locked iPhone is invisible to Android scanners. Mixed groups need the app open on the iPhones.
- **Safeguards.** Strangers see a changing tag that they cannot tie to a person. Trip mode shows a notification while it runs and stops with one tap.

### 2.6 Specifications, Part II: files, screen, camera, audio and device tools

#### 9. Remote file and media browser

The owner’s phone answers with list pages, previews and byte ranges. Nothing is copied until the viewer asks for it.

- **Wire.** `CatalogQuery` returns `CatalogPage` with 200 entries and 160 px thumbnails. `PreviewRequest` starts a video, `BlockRequest` fetches bytes, `FileOp` renames, deletes or creates folders.
- **Limits in the grant.** Folders, LAN only, and a daily byte limit, separately for `file.read` and `file.write`.
- **Android access.** Media through `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` and `READ_MEDIA_AUDIO`, or only the items the owner selected on [Android 14+](https://developer.android.com/about/versions/14/changes/partial-photo-video-access). Documents through a folder the owner picks. Since Android 11 that folder [cannot be the storage root or Download itself](https://developer.android.com/training/data-storage/shared/documents-files), so full browsing needs all-files access in the direct build.
- **Renaming and deleting.** Android shows a confirmation on the owner’s phone unless the owner granted [media management access](https://developer.android.com/training/data-storage/shared/media) (Android 12+). Deletes go to the system trash first. iOS always asks on the iPhone.
- **Video.** Files the viewer can decode play from byte ranges, through a custom Media3 `DataSource` or `AVAssetResourceLoaderDelegate`. Otherwise the owner’s phone transcodes 2-second fragmented MP4 pieces at 480p, 720p or 1080p. Each piece targets 70 % of the throughput measured on the last one.
- **Encoders.** `MediaCodec` with Media3’s [`FragmentedMp4Muxer`](https://developer.android.com/reference/androidx/media3/muxer/FragmentedMp4Muxer) on Android; `AVAssetWriter` with `preferredOutputSegmentInterval` on iOS.
- **Search.** Runs on the owner’s phone, over a full-text index: 0.5 ms for 50,000 names (measured on a server CPU).
- **Safeguards.** File handles are opaque and different for every peer, so paths cannot be guessed. Hidden files, locked folders and other apps’ data are never listed. The owner is told when more than 50 files or 500 MB leave within an hour.

#### 10. File, folder and app transfer

The receiver asks for each block. That one choice gives resume, parallel streams and the LAN-to-internet handover without extra protocol.

- **Wire.** `TransferOffer` with size, SHA-256 and block hashes; `TransferReply` with a bitmap of blocks already held; then `BlockRequest`.
- **Blocks.** 1 MiB each, doubled for files above 4 GB so that an offer never lists more than 4,096 hashes. Every block is verified on arrival and the whole file at the end.
- **Parallelism.** Eight requests over QUIC on a LAN; four over WebRTC, on `blk0` to `blk3`.
- **Handover.** The next request goes over whichever link is up. Only blocks in flight are asked for again. The bitmap survives a restart.
- **Original bytes.** No recompression. Android must call [`setRequireOriginal()` with `ACCESS_MEDIA_LOCATION`](https://developer.android.com/training/data-storage/shared/media), or the system strips the GPS tags and the hash differs. iOS reads the original PhotoKit resources, so HEIC files and Live Photo pairs arrive intact.
- **No Wi-Fi nearby.** Android opens `startLocalOnlyHotspot()` and shows its credentials as a QR code. An iPhone joins through `NEHotspotConfiguration`, which asks its owner.
- **Apps (Android).** The list uses a `<queries>` entry for launchable apps, not `QUERY_ALL_PACKAGES`. An app travels as its base APK plus all splits. `PackageInstaller` asks the receiver before installing.
- **Safeguards.** The receiver accepts every offer, except between the owner’s own phones. Names with `..` or absolute paths are refused.

#### 11. Screen mirroring, remote control and annotation

Seeing, drawing and controlling are three separate scopes. The helper gets only the ones the owner picked.

| Measured bandwidth | Picture | Frames per second |
| --- | --- | --- |
| Over 2 Mbps | 1080p | 30 |
| 1 to 2 Mbps | 720p | 20 |
| 0.4 to 1 Mbps | 720p | 8 |
| Under 0.4 Mbps | 540p | 1 to 2 |

Frame rate drops before resolution, because helpers need to read text. Latency *targets*: 150 ms on a LAN, 400 ms across the internet.

- **Android capture.** `createScreenCaptureIntent(createConfigForDefaultDisplay())`, then a `mediaProjection` service feeding a `VirtualDisplay` into the hardware H.264 encoder. `onStop()` ends the session when the screen locks.
- **iPhone capture.** iOS 27: `SCContentSharingPicker` and `SCStream`. iOS 17 to 26: a broadcast extension with the hardware encoder and the small `str0m` WebRTC stack, to fit its memory limit of about 50 MB.
- **Touch.** `InputEvent` carries coordinates from 0 to 65,535 plus the `frame_id` the helper was looking at. Input for a frame older than 500 ms, or from before a rotation, is refused.
- **Live drags.** Touches become chained 50 ms strokes with [`continueStroke(…, willContinue)`](https://developer.android.com/reference/android/accessibilityservice/GestureDescription.StrokeDescription). A pinch is two strokes in one gesture.
- **Keys and typing.** `performGlobalAction()` for Back, Home and Recents. Text uses the accessibility input connection on Android 13+, and `ACTION_SET_TEXT` before.
- **A separate add-on on Google Play.** There the accessibility service is a small app of its own, `app.example.circle.control`. It obeys only the main app, recognised by its signing key, and listens to nothing outside a session.
- **The owner’s finger wins.** Android [cancels the user’s gesture when a service dispatches its own](https://developer.android.com/reference/android/accessibilityservice/AccessibilityService). The app must therefore yield: the STOP bubble notices the owner’s touch through `ACTION_OUTSIDE` and blocks the helper for 2 seconds.
- **Annotation.** `Stroke` shapes (arrow, box, freehand highlight, tap target) appear in an overlay that ignores touches and fades after 4 seconds. The control service draws it when it is on. Otherwise the owner allows “display over other apps” once. Its opacity stays at 0.8 or below, or Android 12+ [blocks touches beneath it](https://developer.android.com/about/versions/12/behavior-changes-all). On an iPhone the helper freezes a frame, and the marks appear on that still, in the app or in a Picture in Picture call window.

| Protected on Android | Detected by | Effect |
| --- | --- | --- |
| Windows with `FLAG_SECURE` | The system blanks them; `ERROR_TAKE_SCREENSHOT_SECURE_WINDOW` confirms it on Android 14+ | Helper sees “protected screen”; input off |
| Banking, password and authenticator apps | Active window’s package, checked against a signed list | Video frozen, input off, owner told why |
| Password fields and one-time codes | `isPassword()` on the focused field; code patterns in visible text | Video frozen while visible |
| Permission dialogs, app installer, accessibility and device-admin settings, this app | Package and class name | Helper can look but not touch |

Without the control service only the first row applies. Android 15 adds [its own protection](https://developer.android.com/about/versions/15/behavior-changes-all): it hides notifications, password fields and screens that show a one-time code. iOS does not tell an app which other app is in front. In both cases the owner gets a Hide Screen button and a reminder.

**Phone scams.** If a session with someone outside the circle starts during a phone call, a full-screen warning asks who told the owner to do this. The call state comes from `AudioManager.getMode()`. Control stays locked for the first 60 seconds.

#### 12. Remote camera

- **Start.** The request arrives as a push. The person opens it, sees the preview and the helper’s name, and taps Start. The stream begins only then.
- **While running.** Android keeps it alive with a `camera` service after the owner leaves the app. iOS stops the camera at once, and the helper sees “camera paused”.
- **Controls.** `MediaControl` flips the camera and switches the flashlight.
- **Monitor mode.** A spare phone can be armed in person, for a sleeping child or an elderly parent’s living room. Arming is the tap for that session: 12 hours at most, ended by leaving the screen or a restart. Each connection sounds a chime and shows a banner.
- **Indicators.** The camera dot of iOS and Android 12+ cannot be hidden by any app. The app adds a red frame, the viewer’s name and the stop button.
- **Safeguards.** The viewer gets no record button. The consent screen still says that a viewer could film their own screen.

#### 13. Surround audio and voice calls

- **Listening in.** Scope `mic.listen`, with the same start rule and Monitor mode as the camera. Opus at 48 kbps, with noise suppression and gain control off so that quiet sounds pass. Stops after 60 minutes unless extended on the phone itself. A tone plays at the start.
- **Voice calls.** Core-Telecom [`CallsManager`](https://developer.android.com/develop/connectivity/telecom/voip-app/telecom) with a `CallStyle` notification on Android; CallKit and PushKit on iOS. Opus at 24 to 32 kbps with error correction.
- **Walkie-talkie, push-to-talk.** Apple’s [PushToTalk](https://developer.apple.com/documentation/pushtotalk) framework on iOS, which supplies the system interface. On Android, a hold button inside an open call.
- **Lost phone.** It rings. It never listens.
- **Safeguards.** The same banner and stop button as the camera, and no record button. A call never answers itself.

#### 14. Clipboard and links

- **Wire.** `ClipPush` up to 64 KB; longer text travels as a file. `UrlPush` for links.
- **Sending.** Android: app screen, a Quick Settings tile that briefly opens the app to gain focus, share sheet, text-selection menu. iOS: paste control, Share Extension, Shortcuts action.
- **Auto-sync.** Scope `clip.sync`, between the owner’s own phones by default, while the app is on screen. Otherwise a received item waits in a notification with a Copy button. A hash of the last item stops echoes.
- **Credentials.** Type `SECRET` lives 60 seconds and never shows in a notification. It is marked `EXTRA_IS_SENSITIVE` on Android 13+, and local-only with an expiry on iOS.
- **Links.** “Open in browser” shows the receiver the full domain and waits for a tap. Only `https` is accepted: no `tel:`, `intent:` or `file:`.
- **Safeguards.** The audit log records type and size, never the text.

#### 15. Notification mirroring and SMS

- **Filter, in this order.** The app is on the owner’s allowlist, which starts empty. It is not on the locked list of banking, authenticator and password apps. The notification is not secret, ongoing or a group summary. One-time (2FA) codes are replaced by “code hidden”. Android 15+ also [removes codes itself](https://developer.android.com/about/versions/15/behavior-changes-all).
- **Reply.** `NotifAction` triggers the original notification’s own `RemoteInput` action. The answer therefore leaves through the messaging app itself.
- **Wire.** Direct link, or an ephemeral 21059 event. Never stored on a relay or in the database.
- **SMS, Play build.** The SMS app’s notifications are read and answered the same way, with no SMS permission. Old threads and new conversations are not available.
- **SMS, direct build.** `READ_SMS`, `RECEIVE_SMS` and `SEND_SMS`, with `SmsPage` and `SmsSend`. At most 20 messages an hour, none to short codes or premium numbers.
- **SMS, other ways on Google Play.** Google can grant a [temporary exception](https://support.google.com/googleplay/android-developer/answer/10208820) for syncing SMS across a person’s own devices, if nothing else does the job. Becoming the default SMS app also opens the permissions, but the app must then replace the phone’s whole SMS and MMS app.
- **iPhone.** Can read and answer an Android phone’s notifications. It cannot share its own: Apple forwards them [only to accessories, and only in the EU](https://developer.apple.com/documentation/accessorynotifications).
- **Safeguards.** Notifications carry other people’s words. By default only the owner’s own second device may receive them; sharing with anyone else adds a warning and a daily reminder.

#### 16. Ring, lock and wipe

- **Ring, Android.** A high-priority push starts a `mediaPlayback` service that plays with `USAGE_ALARM` at full `STREAM_ALARM` volume, then restores the old volume. It sounds in Silent mode, and in Do Not Disturb while alarms are allowed there. Total Silence [mutes alarms and vibration alike](https://developer.android.com/reference/android/app/NotificationManager), so the phone also flashes its light.
- **Ring, iPhone.** A critical alert with a sound [under 30 seconds](https://developer.apple.com/documentation/usernotifications/unnotificationsound), repeated for up to 5 minutes. Without Apple’s entitlement, AlarmKit rings as soon as the app gets to run.
- **Lock, Android.** `DevicePolicyManager.lockNow()`, after the owner makes the app a device admin with only the `force-lock` policy. A notification shows the message and a contact number. iOS has no remote lock, so the app opens the Find My steps.
- **Wipe.** `VaultWipe` needs a signature from the sending phone’s hardware key, released by biometrics. The target confirms, destroys its hardware key first so that the database is unreadable at once, deletes the files, and revokes itself.
- **Phone offline.** The command waits on the relays for 7 days. Until it arrives, encryption at rest is the protection.
- **Safeguards.** Six rings an hour, and the ringing phone shows who started it. Lock works once every 5 minutes, so it cannot be used to harass.

#### 17. Quick settings and diagnostics

| Setting | Android | iPhone |
| --- | --- | --- |
| Wi-Fi, mobile data | Opens the [internet panel](https://developer.android.com/reference/android/provider/Settings.Panel) over the current app; the owner taps | Illustrated steps |
| Bluetooth | System dialog to turn on, settings page to turn off | Illustrated steps |
| Brightness | Set directly, after the owner grants `WRITE_SETTINGS` | Set while the app is on screen |
| Volume | `AudioManager.setStreamVolume()` | Illustrated steps |
| Battery saver | Opens its settings page | Read only |
| Location, app permissions | Opens the exact page | Opens this app’s page |

- **Wire.** `SettingRequest`; the answer `SettingResult` states what really happened: done, panel shown, not possible or refused.
- **Diagnostics.** `DiagReport`: free storage, memory, OS, model, uptime and round-trip time. An iPhone gives total memory only. It never sends free storage or uptime, because Apple does not let either leave the phone (section 7.2).
- **With a control session open,** a helper can tap these switches on Android directly.
- **Safeguards.** Only brightness and volume can change without a tap on the phone. Each change shows a notice with the helper’s name.

### 2.7 Specifications, Part III: identity, medical card, Wi-Fi presence

#### 18. Identity and key verification

- **Joining in person.** One phone shows a QR code with its user key, circle id, relays and a one-time secret, valid for 10 minutes. Scanning it verifies both sides at once.
- **Joining from afar.** The same content as a link, valid for 24 hours and sent through the share sheet. The app never reads the address book. The member shows as “not verified” until both compare safety numbers.
- **Safety number.** 60 digits derived from both user keys, shown as 12 groups of 5 and as a QR code.
- **Key change.** A reinstall or new phone raises a notice and suspends that person’s tier 2 and 3 grants until verified again.

#### 19. Offline medical card

- **Wire.** `IceCard`, signed by its owner and versioned, copied to every circle phone. It holds allergies, blood type, conditions, medicines, contacts and instructions, and every field is optional.
- **Lock screen.** Off by default: a public notification on Android, a widget on iOS. The setting says that anyone holding the phone can read it.
- **Safeguards.** Never sent to Telegram, never in a cloud backup. An empty new version erases the copies; so does leaving the circle.

#### 20. Wi-Fi presence

- **Learning.** After 10 minutes inside a place on the same network, on two different days, the router address is kept as HMAC-SHA256 under a random key for that place. Every access point of a mesh is learned this way.
- **Arriving.** Android compares on each Wi-Fi connection and reports arrival at once, with no GPS. iOS compares whenever a fence, visit or push wakes the app.
- **Leaving.** Losing Wi-Fi only starts the exit check, because routers restart and phones switch to mobile data.
- **Peers.** Finding a circle phone at home over mDNS confirms presence as well.
- **Moving routers.** An address seen more than 1 km from the place is dropped; it is a hotspot or a router that moved.
- **Safeguards.** Other members only ever see the place’s name.

## 3. Cryptographic and wire protocol specification

Messages are encrypted phone to phone with the Double Ratchet before any network sees them. Relays, TURN, push and BLE carry only the result. The one exception is an alert the owner chooses to send through Telegram.

### 3.1 Key hierarchy

```mermaid
flowchart TB
  HW["Hardware key<br/>Secure Enclave, StrongBox or TEE"] -->|unwraps| DBK["Database key<br/>32 random bytes"]
  HW -->|unwraps| UK["User key<br/>Ed25519, one per person"]
  BIO["Hardware signing key<br/>P-256, released by biometrics"] -->|co-signs| CAP["Trusted grants, wipe"]
  UK -->|certifies| DK["Device key<br/>Ed25519, one per phone"]
  DK -->|signs| CAP
  DK -->|certifies| RK["Ratchet identity<br/>X25519"]
  RK -->|sets up| PS["Pair sessions<br/>Double Ratchet"]
  PS -->|deliver| GS["Group sessions<br/>Megolm, up to 24 h"]
  PS -->|deliver| ES["Circle epoch secret<br/>32 bytes, new at every membership change"]
  ES -->|HKDF| LAN["LAN tag key"]
  ES -->|HKDF| BLE["BLE tag key"]
  ES -->|HKDF| SLOT["Slot key<br/>one per phone and day"]
```

| Key | Type | Kept in | Replaced |
| --- | --- | --- | --- |
| Hardware wrapping key | iOS: P-256 in the Secure Enclave. Android: AES-256-GCM in StrongBox, else TEE | Hardware, never exported | Reinstall |
| Hardware signing key | P-256 ECDSA, biometrics required for each use | Hardware, never exported | When the enrolled biometrics change |
| Database key | 32 random bytes, passed to SQLCipher as a raw key | File, wrapped | `PRAGMA rekey`, on demand |
| User key | Ed25519 | First phone, wrapped. Optional printed recovery code | Never; a new key is a new person |
| Device key | Ed25519 | Each phone, wrapped | Reinstall |
| Ratchet identity, one-time and fallback keys | X25519 | Database | One-time keys: single use. Fallback key: weekly |
| Pair session | Double Ratchet state | Database | Heals on every reply |
| Group session | Megolm, one per sender and circle | Database | 24 h, 100 messages or a membership change |
| Circle epoch secret | 32 random bytes | Database | Every membership change |
| Nostr inbox and seal keys | secp256k1 | Database | Weekly, and when a member is removed |

Curve25519 keys are software keys because the Enclave has no such curve and the ratchet library needs the raw key. Hardware protects them at rest. The biometric P-256 signature covers what malware inside the app must not be able to do alone.

### 3.2 Identifiers and derivations

| Value | Definition |
| --- | --- |
| `user_id`, `device_id` | First 16 bytes of SHA-256(`circle/1 user` or `circle/1 device`, zero byte, public key) |
| `circle_id` | First 16 bytes of the SHA-256 of the first log entry |
| Signed data | Always starts with its own label and a zero byte: `circle/1 cert`, `circle/1 log`, `circle/1 open`, `circle/1 head`. A signature made for one purpose is useless for another. |
| LAN and BLE keys | HKDF-SHA256(epoch secret, salt = `circle_id`, info = `circle/1 lan` or `circle/1 ble`) |
| Slot key | Same HKDF with info = `circle/1 slot`, `device_id`, UTC day, counter. The first counter that gives a valid secp256k1 key wins. |
| Safety number | For each person: SHA-512 iterated 5,200 times over the user key, 30 bytes turned into 30 digits. The two halves are sorted and joined. |

### 3.3 Message framing

One `Envelope` holds one message. One `Frame` holds one sealed envelope and looks the same on every route.

Every message type and field number is in [`proto/circle.proto`](proto/circle.proto).

```
EVENT kind 1059 or 21059       signed by a single-use key, addressed to an inbox key
└─ NIP-44 → seal, kind 13      signed by the sender's weekly seal key
   └─ NIP-44 → rumor, kind 78  unsigned, content = base64(Frame)
      └─ Frame                 version, from_dev, endpoint, session, cipher, ct
         └─ Olm or Megolm      ratchet ciphertext
            └─ Envelope        msg_id, circle_id, sent_ms, ttl_s, body
```

| Route | Framing |
| --- | --- |
| QUIC control stream | 4-byte length, then `Frame` |
| QUIC block stream | One `BlockRequest`; the answer is a status byte, a 4-byte length and raw bytes |
| DataChannel, messages | One `Frame` per message: 64 KB at most, 256 KB on the file channel for long block lists |
| DataChannel, bulk | 16-byte header, then up to 16,368 bytes. Header: transfer tag 4, block index 4, offset 4, length 2, flags 1, zero 1 |
| Nostr mailbox | As drawn above |
| Nostr slot | Kind 30078, content = NIP-44 of base64(`Frame`) to the slot key itself |
| Push | base64(`Frame`) in the custom key `f`, 2,800 bytes at most |
| BLE | `Frame` up to 4 KB, in pieces with a 2-byte index-and-last header |

Five rules keep delivery and secrecy intact:

1. **Seal once.** The outbox encrypts a message at its first send and stores the ciphertext. Every retry sends the same bytes.
2. **One transaction.** The ratchet step and the stored ciphertext commit together, with `synchronous = FULL`. Losing the step after sending would reuse a key.
3. **Never drop a sealed frame.** The library keeps 40 skipped keys per session. In a test where message 60 arrived first, only the 40 before it could still be read.
4. **Apply once.** `msg_id` is remembered for 14 days, longer than any relay keeps a message.
5. **Plain envelopes only on direct links.** Cipher `DIRECT` is accepted only inside a QUIC or DTLS link whose peer key has been verified. File blocks and touches use it, so they are not encrypted twice.

### 3.4 Sessions between phones

| Topic | Decision |
| --- | --- |
| Library | `vodozemac` 0.12, session config version 2. Version 1 shortens the authentication tag to 8 bytes. |
| First contact in person | The QR secret authenticates a direct link, and both sides swap one-time keys there. |
| First contact from afar | The fallback key in the member’s signed log entry. One-time keys follow, a separate batch for each peer. |
| App extensions | Endpoint 1 (location) and 2 (notification) hold their own sessions. Senders address the endpoint they wake. |
| Broadcasts | Position slots and places use the sender’s group session. The key reaches each phone in a pair session, 2.9 KB on the wire, so about 60 KB for 20 phones. |
| Why not MLS | MLS needs everyone to agree on the order of group changes. No server here can decide that order. At family size the pairwise cost is small. |
| Quantum computers | Recorded traffic could be opened by a future machine. Protocol version 2 mixes an ML-KEM-768 secret into session setup, through the library’s low-level interface. |

### 3.5 Membership log

The circle has no admin server, so its history is a signed log that every phone keeps and checks.

1. An entry names its parents, a counter, the operation and the subject. An admin’s device key signs it.
2. Order is by counter, then by hash. A removal beats any concurrent addition or promotion of the same person.
3. Every change raises the epoch. The admin’s phone draws a new secret and sends it to each remaining phone in a pair session.
4. If two admins act at once, the entry with the lower hash sets the epoch. The other phone issues its change again on top.
5. After a removal, all group sessions, slot keys, inbox keys and push handles are replaced. Old handles can still wake a phone for up to 7 days, with a payload that fails authentication.

### 3.6 Capability tokens

The phone being accessed signs every token and is the only one that checks it. A stolen token is worthless, because the holder must also prove its device key on that exact connection.

```mermaid
sequenceDiagram
  autonumber
  participant H as Helper phone
  participant T as Target phone (issuer and judge)
  H->>T: SessionRequest(id, scopes, reason, nonce)
  T->>T: Scope switched on? Device in the circle? Not revoked?
  alt one-time approval
    T->>T: Owner taps Allow, phone shows a 6-digit code
    Note over H,T: Owner reads the code aloud<br/>or the helper scans the QR
  else trusted family
    T->>T: Existing grant found, still live
  end
  T->>H: SessionGrant(token, challenge)
  H->>T: SessionOpen(token, proof, code_mac)
  Note over T: proof = Ed25519(helper key, token hash +<br/>challenge + session id + channel binding)
  T->>T: Verify signature, holder, expiry, epoch, unused nonce, code
  T->>T: Audit entry, banner, then the system's own dialog
  T-->>H: SessionReady(scopes, seconds left)
  loop every command
    H->>T: InputEvent, BlockRequest …
    T->>T: Scope still granted? Else drop and log
  end
```

```cddl
; COSE_Sign1 (RFC 9052) around CWT-style claims (RFC 8392), deterministic CBOR
capability = #6.18([
  protected:   bytes .size 3,                   ; always h'a10132' = { alg: Ed25519 } = { 1: -19 }
  unprotected: { ? -65537 => bytes .size 64 },  ; hardware co-signature, ES256 over the same bytes
  payload:     bytes,                           ; the claims below
  signature:   bytes .size 64
])

claims = {
  1 => id,                    ; iss: device that grants
  2 => id,                    ; sub: device that receives the right
  3 => id,                    ; aud: device that will check it, equal to iss
  4 => uint,                  ; exp, seconds
  5 => uint,                  ; nbf, seconds
  7 => id,                    ; cti: grant id
  8 => { 1 => okp-key },      ; cnf: the holder must prove it owns this key
  -65537 => { + scope => limits },
  -65538 => uint,             ; revoke_epoch of the granting device
  -65539 => 0 / 1,            ; 0 = once, 1 = trusted
}

okp-key = { 1 => 1, -1 => 6, -2 => bytes .size 32 }   ; Ed25519 public key
scope   = tstr                ; a scope name such as "file.read"
limits  = {
  ? 1 => [ + bytes ],         ; folder handles
  ? 2 => bool,                ; LAN only
  ? 3 => uint,                ; bytes per day
  ? 4 => uint,                ; minutes per session
}
id = bytes .size 16
```

The target runs these checks in order and stops at the first failure:

1. Correct format, deterministic encoding, no unknown header field.
2. Signed by this phone’s own device key, for this phone.
3. The linked peer is the named holder, and its key matches `cnf`.
4. Within its dates, allowing 120 seconds of clock difference at the start.
5. `revoke_epoch` equals the phone’s current value, and the grant is not revoked. Raising the epoch cancels every token at once.
6. The requested scopes are inside the token and switched on right now.
7. A trusted token with tier 2 or 3 scopes carries a valid hardware signature.
8. The challenge is this phone’s own, unused, and under 120 seconds old.
9. `proof` verifies over the token hash, challenge, session id and channel binding.
10. For one-time grants, `code_mac` matches. Three wrong codes burn the request.
11. The nonce is spent in the database, the audit entry is written, and the banner shows. Only then does a tier 3 session ask for the owner’s tap.

| Link | Channel binding |
| --- | --- |
| WebRTC | SHA-256(`circle/1 dtls`, zero byte, target’s DTLS fingerprint, helper’s DTLS fingerprint) |
| QUIC | 32 bytes of the TLS exporter with the label `EXPORTER-circle1-open` |

A Python reference of the token, proof and code logic passes 20 tests. They cover theft, replay, a relay in the middle, tampering, wrong codes, a forged issuer, a missing hardware signature and revocation. A one-time token takes 247 bytes and a trusted one 318.

### 3.7 Helping someone outside the circle

The owner reads 12 digits aloud, or shows a QR code. The digits give both phones a shared key without trusting the relay.

1. The first 6 digits derive a Nostr mailbox for the current 10-minute window. The code works once.
2. The last 6 digits are the password of a SPAKE2 exchange. Each run allows one guess and leaks nothing to try offline.
3. After 3 failed runs the mailbox closes. An attacker’s chance is about 3 in a million per code, and the owner must still tap Allow.
4. Under the shared key both phones swap device certificates. The session continues as in 3.6, limited to `screen.view`, `annotate`, `voice.call`, and `screen.control` if the owner adds it.
5. The helper’s chosen name is shown as “not verified”. Media goes through TURN, so neither side sees the other’s IP address.

A QR code carries 32 random bytes instead of 6 digits. The Rust `spake2` crate follows an earlier draft than RFC 9382, and its newest version is a pre-release. Both ends run the same code, so this works, but it belongs in the security audit.

### 3.8 Nostr event kinds

| Kind | Purpose | Signed by | Tags | Relay keeps it |
| --- | --- | --- | --- | --- |
| 1059 | Mailbox message | Single-use key | `p`, `expiration` | Until read, 9 days at most |
| 21059 | Signalling and live control | Single-use key | `p` | Never |
| 13 | Seal, inside a wrap | Weekly seal key | none | Never seen alone |
| 78 | Rumor, inside a seal | Unsigned | none | Never seen alone |
| 30078 | Last known position and health | Slot key | `d`, `expiration` | Newest only, 3 days |
| 5 | Delete wraps already read | Inbox key | `e`, `k` | As the relay decides |
| 22242 | Relay login | Inbox or slot key | `relay`, `challenge` | Never |

```json
{ "kind": 1059, "pubkey": "<single-use key>", "created_at": 1798371204,
  "tags": [["p", "<inbox key>"], ["expiration", "1799148804"]],
  "content": "<NIP-44 of the seal>" }

{ "kind": 30078, "pubkey": "<slot key: this phone, this day>", "created_at": 1798500000,
  "tags": [["d", "9c41e07fa2b35d18"], ["expiration", "1798759200"]],
  "content": "<NIP-44 of base64(Frame), to the slot key itself>" }
```

Both samples leave out `id` and `sig`. The wrap’s date lies up to 48 hours in the past. Position slots use the real time, because the relay sees when they arrive anyway.

The `nostr` crate builds and opens kind 1059, but refuses to unwrap 21059. The core therefore needs its own small wrapper for the ephemeral kind, which worked in the size test.

### 3.9 WebRTC profile and DataChannel multiplexing

| Id | Label | Delivery | Priority | Carries |
| --- | --- | --- | --- | --- |
| 0 | `ctl` | Reliable, ordered | High | Session messages, `MediaControl`, `SettingRequest` |
| 2 | `input` | Reliable, ordered | High | Finger down and up, keys, text |
| 4 | `pointer` | No retransmission, unordered | High | Finger moves; an older `seq` is dropped |
| 6 | `telemetry` | No retransmission, unordered | Medium | Live positions, health |
| 8 | `annot` | Reliable, ordered | Medium | `Stroke` |
| 10 | `msg` | Reliable, ordered | Medium | Clipboard, links, notifications, SMS, history |
| 12 | `fs` | Reliable, ordered | Low | Catalogue, file operations, transfer offers |
| 14, 16, 18, 20 | `blk0` to `blk3` | Reliable, unordered | Very low | File blocks and video pieces |

- **Opening.** All channels use `negotiated: true` with these fixed ids, so they open together with the connection.
- **Flow control.** A sender stops filling a channel at 1 MB buffered and resumes at 256 KB. Bulk messages stay at 16 KB, so a touch never waits behind a large one.
- **Second connection.** If input delay passes 100 ms during a transfer, bulk moves to its own `PeerConnection`.
- **Media.** H.264 first, VP8 as fallback, Opus for audio. Separate tracks for screen, camera and microphone, each added only when its scope is granted.
- **Signalling.** Offers and answers travel compressed inside `Signal`. Because that message is sealed, no relay can swap a DTLS fingerprint.
- **Same link without internet.** The offer travels over the QUIC control stream, with local candidates only.

### 3.10 What each stolen key gives away

| Stolen | The attacker gains | Still safe | Repair |
| --- | --- | --- | --- |
| A relay’s whole database | Times, sizes and inbox keys, week by week | All content and names | Replace the relay |
| An inbox or seal key | Which seal keys wrote to that inbox that week | Content: the ratchet is inside | Weekly rotation |
| Circle epoch secret | Slot addresses and LAN tags: when each phone reports | Positions | New epoch |
| One pair session | That pair’s messages until both have replied once | Earlier messages | Heals by itself |
| One group session | That sender’s broadcasts, 24 hours at most | Earlier messages | Rotation |
| Device key | Can impersonate that phone | Old messages; hardware-signed grants | Admin revokes the phone |
| User key | Can add a phone in that person’s name | Everyone else’s keys | Admin removes and re-invites the person |
| Gateway keys | Empty pushes to known handles | All content | New keys; handles renew within 7 days |
| An unlocked phone | Everything on it, including copies from others | Other phones’ own data | `VaultWipe`, then revoke |

### 3.11 Visible sessions, STOP ALL and anti-stalking rules

Nothing in this app can run hidden. The rules below are fixed in the core, not options in a settings screen.

| Safeguard | How it is built |
| --- | --- |
| Session banner, Android | The service’s own notification: the helper’s name and whether it is verified, the scopes in use, the minutes so far, and STOP ALL. Android 14+ [lets users swipe such notifications away, except calls](https://developer.android.com/about/versions/14/behavior-changes-all). Sessions with voice therefore use `CallStyle.forOngoingCall()`; any other is posted again from its `deleteIntent`. A floating STOP bubble accompanies screen sharing. |
| Session banner, iPhone | A Live Activity with a stop button, beside the system’s own recording or call indicator. |
| STOP ALL | The brief’s “KILL ALL REMOTE SESSIONS” button. One tap, no network needed. It stops the tracks, closes the links, refuses input, raises `revoke_epoch` and writes the audit entry. Standing permissions must then be granted again. |
| Automatic end | Screen lock during screen sharing, the time limit, 30 seconds without a link, or removal from the circle. |
| “Who can see me” | One screen with every person, every scope and the last use. Removing one takes a single tap and works at once. |
| Reminders | A weekly summary of who used what. Tier 2 and 3 permissions must be confirmed again after 90 days. |
| No hidden mode | The icon cannot be hidden or renamed. No scope can be switched on from another phone, not even by an admin. |
| Leaving | Any adult can pause or leave without approval. The circle sees a neutral notice. |
| Unusual use | First use from a new phone, access at night and bulk copying alert the owner at once. |

The role `minor` is the only exception to free pausing and leaving. It ships only together with the monitoring-tool declaration described in section 7.

## 4. Local SQLCipher database schema

One encrypted SQLite file holds everything the phone owns, plus the copies others allowed it to keep. The DDL below loads unchanged in SQLCipher 4.12.0 and passes 50 automated checks. It has 47 tables, 20 indexes, 10 triggers and one view.

### 4.1 Opening the file

```sql
PRAGMA key = "x'<64 hex digits>'";       -- raw 32-byte key, so no password stretching
PRAGMA auto_vacuum = INCREMENTAL;        -- only when the file is created
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;             -- FULL on the connection that stores ratchet steps
PRAGMA foreign_keys = ON;
PRAGMA recursive_triggers = ON;          -- INSERT OR REPLACE then meets the delete triggers too
PRAGMA secure_delete = ON;               -- deleted rows are overwritten
PRAGMA temp_store = MEMORY;              -- no temporary files in clear text
PRAGMA trusted_schema = OFF;
```

- **Key.** The hardware key wraps it. It becomes usable after the first unlock following a restart, so background work continues while the phone is locked.
- **Backups.** The file is excluded from Android Auto Backup and iCloud. A restored copy would repeat ratchet keys. A new phone joins as a new device and fetches history from the circle.
- **iOS extensions.** Each has its own small file in the App Group, opened with `cipher_plaintext_header_size = 32` and the salt kept in the Keychain. Without a readable header, iOS does not recognise a SQLite file and [kills the app](https://www.zetetic.net/sqlcipher/sqlcipher-api/#cipher_plaintext_header_size) for holding its lock in the background.

### 4.2 Schema, version 1

Ids are 16-byte BLOBs, times are Unix milliseconds, and coordinates are degrees × 10⁷.

#### A. Identity and circle

```sql
CREATE TABLE self_device (
  one           INTEGER PRIMARY KEY CHECK (one = 1),
  user_id       BLOB    NOT NULL CHECK (length(user_id) = 16),
  device_id     BLOB    NOT NULL CHECK (length(device_id) = 16),
  user_pk       BLOB    NOT NULL CHECK (length(user_pk) = 32),   -- Ed25519 person key
  user_sk_box   BLOB,                                            -- wrapped; NULL on a second device
  sign_pk       BLOB    NOT NULL CHECK (length(sign_pk) = 32),   -- Ed25519 device key
  sign_sk_box   BLOB    NOT NULL,                                -- wrapped by the hardware key
  olm_account   BLOB    NOT NULL,                                -- X25519 identity + one-time keys
  hw_pk         BLOB    NOT NULL CHECK (length(hw_pk) = 65),     -- P-256, uncompressed point
  hw_alias      TEXT    NOT NULL,                                -- Keystore alias / Enclave key tag
  hw_level      TEXT    NOT NULL CHECK (hw_level IN ('strongbox','tee','secure_enclave','software')),
  revoke_epoch  INTEGER NOT NULL DEFAULT 1,                      -- +1 voids every grant for this phone
  created_at    INTEGER NOT NULL
) STRICT;

CREATE TABLE circle (
  circle_id     BLOB    PRIMARY KEY CHECK (length(circle_id) = 16),
  name          TEXT    NOT NULL,
  my_role       TEXT    NOT NULL CHECK (my_role IN ('admin','member','minor')),
  epoch         INTEGER NOT NULL,                                -- +1 on every membership change
  epoch_secret  BLOB    NOT NULL CHECK (length(epoch_secret) = 32),
  log_head      BLOB    NOT NULL CHECK (length(log_head) = 32),
  joined_at     INTEGER NOT NULL,
  left_at       INTEGER
) STRICT, WITHOUT ROWID;

CREATE TABLE circle_log (                                        -- signed membership history
  entry_hash    BLOB    PRIMARY KEY CHECK (length(entry_hash) = 32),
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  lamport       INTEGER NOT NULL,
  author_dev    BLOB    NOT NULL,
  op            TEXT    NOT NULL CHECK (op IN ('genesis','member_add','member_remove','role',
                                               'device_add','device_revoke','relays','rename')),
  body          BLOB    NOT NULL,                                -- exact signed bytes, with parents
  sig           BLOB    NOT NULL CHECK (length(sig) = 64),
  received_at   INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX circle_log_order ON circle_log(circle_id, lamport, entry_hash);

CREATE TABLE member (
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  user_id       BLOB    NOT NULL CHECK (length(user_id) = 16),
  user_pk       BLOB    NOT NULL CHECK (length(user_pk) = 32),
  display_name  TEXT    NOT NULL,
  role          TEXT    NOT NULL CHECK (role IN ('admin','member','minor')),
  verified_at   INTEGER,                                         -- safety number compared in person
  sharing       TEXT    NOT NULL DEFAULT 'precise' CHECK (sharing IN ('precise','city','paused')),
  sharing_until INTEGER,
  removed_at    INTEGER,
  PRIMARY KEY (circle_id, user_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE peer_device (
  device_id     BLOB    PRIMARY KEY CHECK (length(device_id) = 16),
  user_id       BLOB    NOT NULL CHECK (length(user_id) = 16),
  label         TEXT    NOT NULL,
  platform      TEXT    NOT NULL CHECK (platform IN ('android','ios')),
  sign_pk       BLOB    NOT NULL UNIQUE CHECK (length(sign_pk) = 32),
  dh_pk         BLOB    NOT NULL CHECK (length(dh_pk) = 32),
  hw_pk         BLOB    NOT NULL CHECK (length(hw_pk) = 65),
  cert          BLOB    NOT NULL,                                -- signed by the member's user_pk
  features      INTEGER NOT NULL DEFAULT 0,                      -- bitmask of what this build can do
  revoked_at    INTEGER,
  last_seen_at  INTEGER
) STRICT, WITHOUT ROWID;
CREATE INDEX peer_device_user ON peer_device(user_id);

CREATE TABLE peer_endpoint (
  device_id     BLOB    NOT NULL REFERENCES peer_device ON DELETE CASCADE,
  kind          TEXT    NOT NULL CHECK (kind IN ('lan','relay','inbox_pk','push_handle')),
  value         BLOB    NOT NULL,
  prio          INTEGER NOT NULL DEFAULT 0,
  valid_until   INTEGER,
  last_ok_at    INTEGER,
  PRIMARY KEY (device_id, kind, value)
) STRICT, WITHOUT ROWID;
```

#### B. Session keys

```sql
CREATE TABLE ratchet_session (                                   -- Double Ratchet, one per peer process
  device_id     BLOB    NOT NULL REFERENCES peer_device ON DELETE CASCADE,
  endpoint      INTEGER NOT NULL DEFAULT 0 CHECK (endpoint IN (0,1,2)),  -- app, location ext, notif ext
  session_id    BLOB    NOT NULL,
  state         BLOB    NOT NULL,                                -- vodozemac pickle
  updated_at    INTEGER NOT NULL,
  PRIMARY KEY (device_id, endpoint, session_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE sender_session (                                    -- one-to-many ratchet for broadcasts
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  sender_dev    BLOB    NOT NULL,
  session_id    BLOB    NOT NULL,
  dir           TEXT    NOT NULL CHECK (dir IN ('out','in')),
  epoch         INTEGER NOT NULL,
  state         BLOB    NOT NULL,
  messages      INTEGER NOT NULL DEFAULT 0,
  created_at    INTEGER NOT NULL,
  retired_at    INTEGER,
  PRIMARY KEY (circle_id, sender_dev, session_id)
) STRICT, WITHOUT ROWID;
CREATE UNIQUE INDEX sender_session_live ON sender_session(circle_id)
  WHERE dir = 'out' AND retired_at IS NULL;                      -- exactly one live outgoing session
```

#### C. Permissions

The consent rules live in the database itself. A bug in the interface cannot switch on a camera grant without a dated opt-in, spend a one-time grant twice, or skip the tap.

```sql
CREATE TABLE scope_def (
  scope         TEXT    PRIMARY KEY,
  tier          INTEGER NOT NULL CHECK (tier BETWEEN 0 AND 3),   -- 0 basic … 3 live sensor or control
  enabled       INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0,1)),
  max_ttl_ms    INTEGER NOT NULL,
  tap_to_start  INTEGER NOT NULL CHECK (tap_to_start IN (0,1)),  -- owner taps at every session
  enabled_at    INTEGER,
  CHECK (tier < 2 OR enabled = 0 OR enabled_at IS NOT NULL),     -- sensitive scopes need a dated opt-in
  CHECK (tier < 3 OR tap_to_start = 1)
) STRICT, WITHOUT ROWID;

INSERT INTO scope_def (scope, tier, enabled, max_ttl_ms, tap_to_start) VALUES
  ('loc.live',       0, 1, 31536000000, 0), ('loc.history',   1, 0, 31536000000, 0),
  ('health.read',    0, 1, 31536000000, 0), ('ring',          0, 1, 31536000000, 0),
  ('drive.read',     1, 0, 31536000000, 0),
  ('clip.push',      1, 0, 31536000000, 0), ('clip.sync',     2, 0,  7776000000, 0),
  ('url.push',       1, 0, 31536000000, 0), ('voice.call',    1, 0, 31536000000, 0),
  ('file.read',      2, 0,  7776000000, 0), ('file.write',    2, 0,  7776000000, 0),
  ('app.list',       2, 0,  7776000000, 0), ('notif.read',    2, 0,  7776000000, 0),
  ('notif.reply',    2, 0,  7776000000, 0), ('sms.read',      2, 0,  7776000000, 0),
  ('sms.send',       2, 0,  7776000000, 0), ('lock',          2, 0,  7776000000, 0),
  ('vault.wipe',     2, 0,  7776000000, 0), ('diag.read',     1, 0,  7776000000, 0),
  ('settings.assist',2, 0,  7776000000, 0), ('annotate',      1, 0,  7776000000, 0),
  ('screen.view',    3, 0,  7776000000, 1), ('screen.control',3, 0,  7776000000, 1),
  ('cam.view',       3, 0,  7776000000, 1), ('mic.listen',    3, 0,  7776000000, 1);

CREATE TABLE capability_grant (
  grant_id      BLOB    PRIMARY KEY CHECK (length(grant_id) = 16),
  issuer_dev    BLOB    NOT NULL,
  holder_dev    BLOB    NOT NULL REFERENCES peer_device ON DELETE CASCADE,
  target_dev    BLOB    NOT NULL,
  mode          TEXT    NOT NULL CHECK (mode IN ('once','trusted')),
  token         BLOB    NOT NULL,                                -- COSE_Sign1 bytes exactly as signed
  not_before    INTEGER NOT NULL,
  expires_at    INTEGER NOT NULL,
  epoch         INTEGER NOT NULL,                                -- must equal self_device.revoke_epoch
  uses_left     INTEGER CHECK (uses_left >= 0),                  -- NULL = any number until expiry
  created_at    INTEGER NOT NULL,
  revoked_at    INTEGER,
  CHECK (expires_at > not_before),
  CHECK (mode = 'trusted' OR (uses_left IS NOT NULL AND expires_at - not_before <= 3600000))
) STRICT, WITHOUT ROWID;
CREATE INDEX grant_holder ON capability_grant(holder_dev, expires_at);

CREATE TABLE capability_scope (
  grant_id      BLOB    NOT NULL REFERENCES capability_grant ON DELETE CASCADE,
  scope         TEXT    NOT NULL REFERENCES scope_def,
  limits        TEXT    CHECK (limits IS NULL OR json_valid(limits)),  -- folders, minutes, LAN only
  PRIMARY KEY (grant_id, scope)
) STRICT, WITHOUT ROWID;

CREATE TRIGGER capability_ttl BEFORE INSERT ON capability_scope
BEGIN
  SELECT RAISE(ABORT, 'grant outlives the scope limit')
  FROM capability_grant g JOIN scope_def d ON d.scope = NEW.scope
  WHERE g.grant_id = NEW.grant_id AND g.expires_at - g.not_before > d.max_ttl_ms;
END;

CREATE TABLE capability_use (                                    -- replay guard
  nonce         BLOB    PRIMARY KEY CHECK (length(nonce) = 16),
  grant_id      BLOB    NOT NULL REFERENCES capability_grant ON DELETE CASCADE,
  session_id    BLOB    NOT NULL UNIQUE,
  used_at       INTEGER NOT NULL
) STRICT, WITHOUT ROWID;

CREATE TRIGGER capability_spend BEFORE INSERT ON capability_use
BEGIN
  SELECT RAISE(ABORT, 'grant used up') FROM capability_grant
  WHERE grant_id = NEW.grant_id AND uses_left = 0;
  UPDATE capability_grant SET uses_left = uses_left - 1
  WHERE grant_id = NEW.grant_id AND uses_left IS NOT NULL;
END;

-- The only view the session code may read. Bind :now yourself: WHERE :now BETWEEN not_before AND expires_at
CREATE VIEW capability_live AS
SELECT g.grant_id, g.holder_dev, s.scope, s.limits, g.mode, g.not_before, g.expires_at, d.tap_to_start
FROM capability_grant g
JOIN capability_scope s USING (grant_id)
JOIN scope_def        d ON d.scope = s.scope AND d.enabled = 1
JOIN peer_device      p ON p.device_id = g.holder_dev AND p.revoked_at IS NULL
JOIN self_device      m ON m.device_id = g.target_dev AND m.revoke_epoch = g.epoch
WHERE g.revoked_at IS NULL AND (g.uses_left IS NULL OR g.uses_left > 0);
```

#### D. Location, trips and places

Every copied row carries its author’s deletion date in `purge_at`, so other phones forget it on time as well.

```sql
CREATE TABLE location_point (
  device_id     BLOB    NOT NULL CHECK (length(device_id) = 16), -- whose position this is
  seq           INTEGER NOT NULL,                                -- per-device counter, never reused
  t             INTEGER NOT NULL,
  lat_e7        INTEGER NOT NULL CHECK (lat_e7 BETWEEN  -900000000 AND  900000000),
  lon_e7        INTEGER NOT NULL CHECK (lon_e7 BETWEEN -1800000000 AND 1800000000),
  acc_dm        INTEGER NOT NULL CHECK (acc_dm >= 0),            -- 68 % radius, decimetres
  alt_dm        INTEGER,
  speed_cms     INTEGER,
  course_cd     INTEGER,                                         -- centidegrees
  activity      INTEGER NOT NULL DEFAULT 0 CHECK (activity BETWEEN 0 AND 5), -- ? still walk run bike car
  source        INTEGER NOT NULL,                                -- bits: gnss wifi cell rtt fused mesh
  battery       INTEGER CHECK (battery BETWEEN 0 AND 100),
  trip_id       BLOB,
  purge_at      INTEGER NOT NULL,                                -- the author's retention, in every copy
  PRIMARY KEY (device_id, seq)
) STRICT, WITHOUT ROWID;
CREATE INDEX location_time  ON location_point(device_id, t);
CREATE INDEX location_purge ON location_point(purge_at);

CREATE TABLE trip (
  trip_id       BLOB    PRIMARY KEY CHECK (length(trip_id) = 16),
  device_id     BLOB    NOT NULL,
  mode          INTEGER NOT NULL CHECK (mode BETWEEN 0 AND 5),
  started_at    INTEGER NOT NULL,
  ended_at      INTEGER,
  start_place   BLOB,
  end_place     BLOB,
  distance_m    INTEGER NOT NULL DEFAULT 0,
  moving_ms     INTEGER NOT NULL DEFAULT 0,
  top_speed_cms INTEGER,                                         -- driving fields stay NULL without opt-in
  hard_brakes   INTEGER,
  rapid_accels  INTEGER,
  phone_use_ms  INTEGER,
  polyline      BLOB,                                            -- simplified path for the map
  purge_at      INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX trip_time  ON trip(device_id, started_at);
CREATE INDEX trip_purge ON trip(purge_at);

CREATE TABLE visit (                                             -- a stop between trips
  visit_id      BLOB    PRIMARY KEY CHECK (length(visit_id) = 16),
  device_id     BLOB    NOT NULL,
  place_id      BLOB,
  lat_e7        INTEGER NOT NULL,
  lon_e7        INTEGER NOT NULL,
  arrived_at    INTEGER NOT NULL,
  left_at       INTEGER,
  purge_at      INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX visit_time  ON visit(device_id, arrived_at);
CREATE INDEX visit_purge ON visit(purge_at);

CREATE TABLE place (                                             -- geofence definition
  place_id      BLOB    PRIMARY KEY CHECK (length(place_id) = 16),
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  name          TEXT    NOT NULL,
  icon          TEXT    NOT NULL DEFAULT 'pin',
  lat_e7        INTEGER NOT NULL,
  lon_e7        INTEGER NOT NULL,
  radius_m      INTEGER NOT NULL CHECK (radius_m BETWEEN 100 AND 5000),
  exit_pad_m    INTEGER NOT NULL DEFAULT 50  CHECK (exit_pad_m BETWEEN 0 AND 500),   -- hysteresis
  enter_dwell_s INTEGER NOT NULL DEFAULT 60  CHECK (enter_dwell_s BETWEEN 0 AND 900),
  exit_dwell_s  INTEGER NOT NULL DEFAULT 120 CHECK (exit_dwell_s BETWEEN 0 AND 900),
  wifi_salt     BLOB,
  version       INTEGER NOT NULL,                                -- highest version wins, then updated_by
  updated_by    BLOB    NOT NULL,
  deleted_at    INTEGER
) STRICT, WITHOUT ROWID;

CREATE TABLE place_wifi (                                        -- routers seen at a place, hashed
  place_id      BLOB    NOT NULL REFERENCES place ON DELETE CASCADE,
  bssid_hash    BLOB    NOT NULL CHECK (length(bssid_hash) = 32),-- HMAC-SHA256(wifi_salt, bssid)
  confirmed_at  INTEGER NOT NULL,
  PRIMARY KEY (place_id, bssid_hash)
) STRICT, WITHOUT ROWID;

CREATE TABLE geofence_state (
  place_id      BLOB    NOT NULL REFERENCES place ON DELETE CASCADE,
  device_id     BLOB    NOT NULL,
  state         TEXT    NOT NULL CHECK (state IN ('outside','entering','inside','leaving')),
  since         INTEGER NOT NULL,
  good_fixes    INTEGER NOT NULL DEFAULT 0,                      -- agreeing fixes in the current state
  last_seq      INTEGER,
  PRIMARY KEY (place_id, device_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE place_event (
  event_id      BLOB    PRIMARY KEY CHECK (length(event_id) = 16),
  place_id      BLOB    NOT NULL,
  device_id     BLOB    NOT NULL,
  kind          TEXT    NOT NULL CHECK (kind IN ('arrive','leave')),
  at            INTEGER NOT NULL,
  source        TEXT    NOT NULL CHECK (source IN ('gps','wifi','lan')),
  purge_at      INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX place_event_time ON place_event(device_id, at);

CREATE TABLE place_alert (                                       -- who is told about whom
  place_id      BLOB    NOT NULL REFERENCES place ON DELETE CASCADE,
  subject_user  BLOB    NOT NULL,
  watcher_user  BLOB    NOT NULL,
  on_arrive     INTEGER NOT NULL DEFAULT 1,
  on_leave      INTEGER NOT NULL DEFAULT 1,
  quiet_from    INTEGER,                                         -- minutes after midnight
  quiet_to      INTEGER,
  muted         INTEGER NOT NULL DEFAULT 0,                      -- set by the person being watched
  PRIMARY KEY (place_id, subject_user, watcher_user)
) STRICT, WITHOUT ROWID;
```

#### E. Device health, driving and emergencies

```sql
CREATE TABLE device_health (                                     -- latest report per device
  device_id     BLOB    PRIMARY KEY CHECK (length(device_id) = 16),
  at            INTEGER NOT NULL,
  battery       INTEGER CHECK (battery BETWEEN 0 AND 100),
  charging      INTEGER NOT NULL DEFAULT 0,
  empty_in_min  INTEGER,
  net           TEXT    NOT NULL CHECK (net IN ('5g','4g','3g','2g','wifi','wired','offline')),
  wifi_place    BLOB,                                            -- matched place, never the raw SSID
  gps_on        INTEGER NOT NULL,
  loc_perm      TEXT    NOT NULL CHECK (loc_perm IN ('always','while_using','denied')),
  loc_precise   INTEGER NOT NULL,
  notif_ok      INTEGER NOT NULL,
  battery_free  INTEGER NOT NULL,                                -- 1 = exempt from battery limits
  power_saver   INTEGER NOT NULL DEFAULT 0,
  monitor_armed INTEGER NOT NULL DEFAULT 0,                      -- spare phone armed in person
  app_version   TEXT    NOT NULL,
  os_version    TEXT    NOT NULL
) STRICT, WITHOUT ROWID;

CREATE TABLE battery_sample (                                    -- own device only, for time-to-empty
  t             INTEGER PRIMARY KEY,
  pct           INTEGER NOT NULL CHECK (pct BETWEEN 0 AND 100),
  charging      INTEGER NOT NULL
) STRICT;

CREATE TABLE drive_event (
  event_id      BLOB    PRIMARY KEY CHECK (length(event_id) = 16),
  trip_id       BLOB    NOT NULL REFERENCES trip ON DELETE CASCADE,
  kind          TEXT    NOT NULL CHECK (kind IN ('hard_brake','rapid_accel','speeding','phone_use')),
  at            INTEGER NOT NULL,
  lat_e7        INTEGER,
  lon_e7        INTEGER,
  value         INTEGER,                                         -- cm/s2, cm/s or milliseconds by kind
  length_ms     INTEGER
) STRICT, WITHOUT ROWID;
CREATE INDEX drive_event_trip ON drive_event(trip_id, at);

CREATE TABLE crash_event (                                       -- raw samples stay on this phone
  event_id      BLOB    PRIMARY KEY CHECK (length(event_id) = 16),
  at            INTEGER NOT NULL,
  lat_e7        INTEGER,
  lon_e7        INTEGER,
  peak_mg       INTEGER NOT NULL,                                -- peak acceleration, milli-g
  delta_v_cms   INTEGER NOT NULL,
  baro_pa       INTEGER,
  speed_before  INTEGER,
  speed_after   INTEGER,
  score         INTEGER NOT NULL CHECK (score BETWEEN 0 AND 100),
  outcome       TEXT    NOT NULL CHECK (outcome IN ('counting','cancelled','sent')),
  samples       BLOB
) STRICT, WITHOUT ROWID;

CREATE TABLE sos_incident (
  sos_id        BLOB    PRIMARY KEY CHECK (length(sos_id) = 16),
  device_id     BLOB    NOT NULL,
  cause         TEXT    NOT NULL CHECK (cause IN ('hold','button','widget','crash','escort','test')),
  silent        INTEGER NOT NULL DEFAULT 0,
  opened_at     INTEGER NOT NULL,
  sent_at       INTEGER,                                         -- NULL while the countdown runs
  closed_at     INTEGER,
  closed_by     BLOB,
  close_reason  TEXT    CHECK (close_reason IN ('cancelled','safe','false_alarm'))
) STRICT, WITHOUT ROWID;
CREATE UNIQUE INDEX sos_one_open ON sos_incident(device_id) WHERE closed_at IS NULL;

CREATE TABLE sos_delivery (
  sos_id        BLOB    NOT NULL REFERENCES sos_incident ON DELETE CASCADE,
  channel       TEXT    NOT NULL CHECK (channel IN ('lan','webrtc','nostr','push','telegram','sms','ble')),
  target        BLOB    NOT NULL,
  state         TEXT    NOT NULL CHECK (state IN ('trying','sent','seen','answered','failed')),
  at            INTEGER NOT NULL,
  error         TEXT,
  remote_ref    TEXT,                                            -- Telegram message id, to move or end the live pin
  PRIMARY KEY (sos_id, channel, target)
) STRICT, WITHOUT ROWID;

CREATE TABLE check_in (
  check_id      BLOB    PRIMARY KEY CHECK (length(check_id) = 16),
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  device_id     BLOB    NOT NULL,
  at            INTEGER NOT NULL,
  lat_e7        INTEGER,
  lon_e7        INTEGER,
  note          TEXT,
  purge_at      INTEGER NOT NULL
) STRICT, WITHOUT ROWID;

CREATE TABLE escort (                                            -- timed walk or drive home
  escort_id     BLOB    PRIMARY KEY CHECK (length(escort_id) = 16),
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  device_id     BLOB    NOT NULL,
  dest_place    BLOB,
  dest_lat_e7   INTEGER,
  dest_lon_e7   INTEGER,
  started_at    INTEGER NOT NULL,
  due_at        INTEGER NOT NULL,
  grace_s       INTEGER NOT NULL DEFAULT 300,
  state         TEXT    NOT NULL CHECK (state IN ('running','arrived','extended','overdue','escalated','cancelled')),
  CHECK (due_at > started_at),
  CHECK (dest_place IS NOT NULL OR (dest_lat_e7 IS NOT NULL AND dest_lon_e7 IS NOT NULL))
) STRICT, WITHOUT ROWID;
CREATE INDEX escort_due ON escort(due_at) WHERE state IN ('running','extended','overdue');

CREATE TABLE ice_card (                                          -- medical and emergency card
  user_id       BLOB    PRIMARY KEY CHECK (length(user_id) = 16),
  version       INTEGER NOT NULL,
  body          BLOB    NOT NULL,                                -- protobuf IceCard
  sig           BLOB    NOT NULL CHECK (length(sig) = 64),
  updated_at    INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
```

#### F. Files, media and transfers

```sql
CREATE TABLE media_root (
  root_id       INTEGER PRIMARY KEY,
  device_id     BLOB    NOT NULL,                                -- self or a peer whose catalogue is cached
  kind          TEXT    NOT NULL CHECK (kind IN ('photo','video','audio','download','document','folder')),
  os_ref        TEXT    NOT NULL,                                -- MediaStore volume, tree URI or bookmark id
  label         TEXT    NOT NULL,
  change_token  TEXT,                                            -- MediaStore generation / PhotoKit token
  UNIQUE (device_id, os_ref)
) STRICT;

CREATE TABLE media_item (
  item_id       INTEGER PRIMARY KEY,
  root_id       INTEGER NOT NULL REFERENCES media_root ON DELETE CASCADE,
  os_id         TEXT    NOT NULL,                                -- opaque handle, never a raw path
  name          TEXT    NOT NULL,
  folder        TEXT    NOT NULL DEFAULT '',
  mime          TEXT    NOT NULL,
  bytes         INTEGER NOT NULL CHECK (bytes >= 0),
  width         INTEGER,
  height        INTEGER,
  length_ms     INTEGER,
  taken_at      INTEGER,
  modified_at   INTEGER NOT NULL,
  sha256        BLOB    CHECK (sha256 IS NULL OR length(sha256) = 32),  -- filled when first hashed
  UNIQUE (root_id, os_id)
) STRICT;
CREATE INDEX media_item_recent ON media_item(root_id, coalesce(taken_at, modified_at) DESC);

CREATE VIRTUAL TABLE media_fts USING fts5(
  name, folder, content = 'media_item', content_rowid = 'item_id',
  tokenize = "unicode61 remove_diacritics 2", prefix = '2 3');
CREATE TRIGGER media_fts_ai AFTER INSERT ON media_item BEGIN
  INSERT INTO media_fts(rowid, name, folder) VALUES (NEW.item_id, NEW.name, NEW.folder);
END;
CREATE TRIGGER media_fts_ad AFTER DELETE ON media_item BEGIN
  INSERT INTO media_fts(media_fts, rowid, name, folder) VALUES ('delete', OLD.item_id, OLD.name, OLD.folder);
END;
CREATE TRIGGER media_fts_au AFTER UPDATE OF name, folder ON media_item BEGIN
  INSERT INTO media_fts(media_fts, rowid, name, folder) VALUES ('delete', OLD.item_id, OLD.name, OLD.folder);
  INSERT INTO media_fts(rowid, name, folder) VALUES (NEW.item_id, NEW.name, NEW.folder);
END;

CREATE TABLE thumb (                                             -- small previews, least recently used out
  item_id       INTEGER NOT NULL REFERENCES media_item ON DELETE CASCADE,
  edge_px       INTEGER NOT NULL CHECK (edge_px IN (160, 320, 1280)),
  img           BLOB    NOT NULL,
  used_at       INTEGER NOT NULL,
  PRIMARY KEY (item_id, edge_px)
) STRICT;
CREATE INDEX thumb_lru ON thumb(used_at);

CREATE TABLE transfer (
  transfer_id   BLOB    PRIMARY KEY CHECK (length(transfer_id) = 16),
  peer_dev      BLOB    NOT NULL,
  dir           TEXT    NOT NULL CHECK (dir IN ('send','recv')),
  name          TEXT    NOT NULL,
  mime          TEXT    NOT NULL,
  bytes         INTEGER NOT NULL CHECK (bytes >= 0),
  block_size    INTEGER NOT NULL DEFAULT 1048576,
  sha256        BLOB    CHECK (sha256 IS NULL OR length(sha256) = 32),  -- whole file
  os_ref        TEXT    NOT NULL,                                -- source handle or temp destination
  have          BLOB    NOT NULL,                                -- bitmap, one bit per verified block
  bytes_done    INTEGER NOT NULL DEFAULT 0,
  state         TEXT    NOT NULL CHECK (state IN ('offered','active','paused','verifying','done','failed','cancelled')),
  via           TEXT    CHECK (via IN ('lan','p2p','turn')),
  created_at    INTEGER NOT NULL,
  finished_at   INTEGER,
  error         TEXT
) STRICT, WITHOUT ROWID;

CREATE TABLE transfer_block (                                    -- expected hash of each block
  transfer_id   BLOB    NOT NULL REFERENCES transfer ON DELETE CASCADE,
  idx           INTEGER NOT NULL,
  sha256        BLOB    NOT NULL CHECK (length(sha256) = 32),
  PRIMARY KEY (transfer_id, idx)
) STRICT, WITHOUT ROWID;
```

#### G. Outbox, inbox and sync

A new position replaces an older one that has not left yet, through `merge_key`. Once sealed, a row can no longer be merged or changed.

```sql
CREATE TABLE outbox (
  msg_id        BLOB    PRIMARY KEY CHECK (length(msg_id) = 16), -- UUIDv7, also the dedupe key
  to_dev        BLOB    REFERENCES peer_device ON DELETE CASCADE,
  to_circle     BLOB    REFERENCES circle ON DELETE CASCADE,
  kind          INTEGER NOT NULL,                                -- field number in Envelope.body
  prio          INTEGER NOT NULL CHECK (prio BETWEEN 0 AND 3),   -- 0 SOS, 1 control, 2 normal, 3 bulk
  body          BLOB,                                            -- plaintext until first send
  frame         BLOB,                                            -- ciphertext, resent byte for byte
  merge_key     TEXT,                                            -- newest unsent message wins
  state         TEXT    NOT NULL DEFAULT 'queued' CHECK (state IN ('queued','sent','acked','dead')),
  tries         INTEGER NOT NULL DEFAULT 0,
  next_try_at   INTEGER NOT NULL,
  expires_at    INTEGER NOT NULL,
  created_at    INTEGER NOT NULL,
  CHECK ((to_dev IS NULL) <> (to_circle IS NULL)),
  CHECK ((body IS NULL) <> (frame IS NULL))                      -- sealing swaps one for the other
) STRICT, WITHOUT ROWID;
CREATE INDEX outbox_due ON outbox(prio, next_try_at) WHERE state = 'queued';
CREATE UNIQUE INDEX outbox_merge ON outbox(coalesce(to_dev, to_circle), merge_key)
  WHERE merge_key IS NOT NULL AND state = 'queued' AND frame IS NULL;

CREATE TABLE outbox_receipt (                                    -- sent = two relay OKs or one direct ack
  msg_id        BLOB    NOT NULL REFERENCES outbox ON DELETE CASCADE,
  route         TEXT    NOT NULL,                                -- 'lan', 'p2p' or a relay URL
  ok_at         INTEGER NOT NULL,
  PRIMARY KEY (msg_id, route)
) STRICT, WITHOUT ROWID;

CREATE TABLE inbox_seen (
  msg_id        BLOB    PRIMARY KEY CHECK (length(msg_id) = 16),
  from_dev      BLOB    NOT NULL,
  at            INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX inbox_seen_age ON inbox_seen(at);

CREATE TABLE replica_range (                                     -- which history this phone already holds
  author_dev    BLOB    NOT NULL,
  feed          TEXT    NOT NULL CHECK (feed IN ('loc','trip','place')),
  from_seq      INTEGER NOT NULL,
  to_seq        INTEGER NOT NULL,
  PRIMARY KEY (author_dev, feed, from_seq),
  CHECK (to_seq >= from_seq)
) STRICT, WITHOUT ROWID;

CREATE TABLE relay (
  url           TEXT    PRIMARY KEY,
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  max_event     INTEGER NOT NULL DEFAULT 65536,                  -- from the NIP-11 document
  since         INTEGER NOT NULL DEFAULT 0,                      -- newest event read, seconds
  ok_streak     INTEGER NOT NULL DEFAULT 0
) STRICT, WITHOUT ROWID;

CREATE TABLE telegram_link (
  one           INTEGER PRIMARY KEY CHECK (one = 1),
  bot_token_box BLOB    NOT NULL,                                -- wrapped by the hardware key
  chat_id       INTEGER NOT NULL,
  allowed_users TEXT    NOT NULL CHECK (json_valid(allowed_users)),
  poller_dev    BLOB    NOT NULL,                                -- the one phone that calls getUpdates
  lease_until   INTEGER NOT NULL,
  update_offset INTEGER NOT NULL DEFAULT 0,
  consent_at    INTEGER NOT NULL                                 -- user accepted "Telegram can read this"
) STRICT;
```

#### H. Clipboard and notification rules

```sql
CREATE TABLE clip_item (
  clip_id       BLOB    PRIMARY KEY CHECK (length(clip_id) = 16),
  from_dev      BLOB    NOT NULL,
  kind          TEXT    NOT NULL CHECK (kind IN ('text','url','secret')),
  body          TEXT    NOT NULL,
  created_at    INTEGER NOT NULL,
  expires_at    INTEGER NOT NULL,
  CHECK (kind <> 'secret' OR expires_at - created_at <= 60000)   -- credentials live one minute
) STRICT, WITHOUT ROWID;

CREATE TABLE notif_rule (                                        -- allowlist: no row means not mirrored
  package       TEXT    PRIMARY KEY,
  mode          TEXT    NOT NULL CHECK (mode IN ('mirror','title_only','never')),
  locked        INTEGER NOT NULL DEFAULT 0,                      -- 1 = shipped denylist, not editable
  updated_at    INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE TRIGGER notif_rule_keep BEFORE UPDATE ON notif_rule WHEN OLD.locked = 1
BEGIN SELECT RAISE(ABORT, 'package is on the protected list'); END;
CREATE TRIGGER notif_rule_stay BEFORE DELETE ON notif_rule WHEN OLD.locked = 1
BEGIN SELECT RAISE(ABORT, 'package is on the protected list'); END;
```

#### I. Remote sessions and the audit log

```sql
CREATE TABLE remote_session (
  session_id    BLOB    PRIMARY KEY CHECK (length(session_id) = 16),
  dir           TEXT    NOT NULL CHECK (dir IN ('viewed','viewing')),
  peer_dev      BLOB    NOT NULL,
  grant_id      BLOB,
  scopes        TEXT    NOT NULL CHECK (json_valid(scopes)),
  via           TEXT    NOT NULL CHECK (via IN ('lan','p2p','turn')),
  started_at    INTEGER NOT NULL,
  ended_at      INTEGER,
  end_reason    TEXT    CHECK (end_reason IN ('owner_stop','kill_all','peer_left','expired','screen_locked',
                                              'protected_app','network','error')),
  bytes_out     INTEGER NOT NULL DEFAULT 0,
  bytes_in      INTEGER NOT NULL DEFAULT 0
) STRICT, WITHOUT ROWID;

CREATE TABLE audit_log (
  seq           INTEGER PRIMARY KEY,                             -- 1, 2, 3 … set by the caller, no gaps
  at            INTEGER NOT NULL,
  actor_dev     BLOB,                                            -- NULL = the owner of this phone
  session_id    BLOB,
  action        TEXT    NOT NULL,
  detail        TEXT    NOT NULL CHECK (json_valid(detail)),
  prev_hash     BLOB    NOT NULL CHECK (length(prev_hash) = 32),
  hash          BLOB    NOT NULL CHECK (length(hash) = 32)       -- SHA-256(prev_hash || canonical row)
) STRICT;
CREATE INDEX audit_session ON audit_log(session_id);

CREATE TRIGGER audit_chain BEFORE INSERT ON audit_log
BEGIN
  SELECT CASE
    WHEN NEW.seq IS NOT (SELECT coalesce(max(seq), 0) + 1 FROM audit_log)
      THEN RAISE(ABORT, 'audit_log: sequence gap')
    WHEN NEW.prev_hash IS NOT coalesce((SELECT hash FROM audit_log ORDER BY seq DESC LIMIT 1), zeroblob(32))
      THEN RAISE(ABORT, 'audit_log: broken chain')
  END;
END;
CREATE TRIGGER audit_no_update BEFORE UPDATE ON audit_log
BEGIN SELECT RAISE(ABORT, 'audit_log is append-only'); END;
CREATE TRIGGER audit_no_delete BEFORE DELETE ON audit_log
BEGIN SELECT RAISE(ABORT, 'audit_log is append-only'); END;

CREATE TABLE audit_head (                                        -- signed checkpoints, own and peers'
  device_id     BLOB    NOT NULL,
  seq           INTEGER NOT NULL,
  hash          BLOB    NOT NULL CHECK (length(hash) = 32),
  signed_at     INTEGER NOT NULL,
  sig           BLOB    NOT NULL CHECK (length(sig) = 64),
  PRIMARY KEY (device_id, seq)
) STRICT, WITHOUT ROWID;
```

#### J. Retention

```sql
CREATE TABLE retention (
  data_class    TEXT    PRIMARY KEY CHECK (data_class IN ('location','alerts','clipboard','previews')),
  keep_days     INTEGER NOT NULL,
  CHECK (data_class <> 'location' OR keep_days IN (7, 30, 90))
) STRICT, WITHOUT ROWID;
INSERT INTO retention VALUES ('location', 30), ('alerts', 30), ('clipboard', 1), ('previews', 30);

PRAGMA user_version = 1;
```

### 4.3 Audit log: what “immutable” really means

The owner of a phone controls its storage, so no local log can be impossible to change. This one makes every change visible.

- **Chain.** `hash` = SHA-256 over `prev_hash`, then `seq`, `at`, `actor_dev`, `session_id`, `action` and `detail`, each preceded by a 4-byte length. Triggers refuse updates, deletes, gaps and wrong links.
- **Checkpoints.** The device key signs the newest hash after each session and once a day. The signed `AuditHead` goes to the circle and to the helper of that session.
- **Why both.** In the test, an attacker with the database key removed the triggers, deleted one entry and rebuilt the chain. The log then looked intact by itself. A checkpoint held by another phone exposed it.
- **Contents.** Who, which scope, when, how long, which file or setting. Never message text, clipboard text or images.
- **Growth.** About 200 bytes per entry. It is never pruned; the owner can export it as a signed file.

### 4.4 Housekeeping and test results

```sql
-- Nightly while charging. Repeat until no row changes, then return the free pages.
DELETE FROM location_point WHERE (device_id, seq) IN
  (SELECT device_id, seq FROM location_point WHERE purge_at < :now LIMIT 5000);
PRAGMA incremental_vacuum;
```

The same pattern clears trips, visits, place events and check-ins. `inbox_seen` keeps 14 days, and previews are removed oldest first above 200 MB.

| Test group | Checks | Notable results |
| --- | --- | --- |
| Encryption | 6 | Header is ciphertext, a wrong key is refused, page authentication verifies |
| Audit log | 10 | Every tampering attempt refused, or exposed by the checkpoint |
| Permissions | 15 | Replay, overuse, overlong grants and disabled scopes refused; raising the epoch voids all grants |
| Outbox | 5 | 50 waiting positions collapse into one; SOS leaves first; sealed frames stay untouched |
| Content rules | 6 | Clipboard secrets, protected apps, retention, one open SOS per phone |
| Speed and upkeep | 8 | See below |

Measured on a server CPU, so phones will be slower: 315,000 points take 45 MB. One day of one person loads in 1.4 ms. Pruning a week removes 24,505 rows in 89 ms. Name search over 50,000 files takes 0.5 ms. A 20,200-entry audit chain verifies in 52 ms.

## 5. Recommended cross-platform and native tech stack

One Rust core holds every rule that must be identical on both phones: keys, permissions, storage, sync and transports. Kotlin and Swift own what only the operating system can do: screens, sensors, capture, notifications and background starts.

### 5.1 Layers

```mermaid
flowchart TB
  A["<b>Android app, Kotlin</b><br/>Compose screens<br/>foreground services<br/>accessibility service<br/>notification listener<br/>Keystore, sensors"]
  I["<b>iPhone app, Swift</b><br/>SwiftUI screens<br/>push extensions<br/>ScreenCaptureKit<br/>CallKit, Live Activity<br/>Secure Enclave, sensors"]
  RTC["<b>libwebrtc</b><br/>video, audio, DataChannels"]
  FFI["<b>UniFFI boundary</b><br/>one interface, generated<br/>Kotlin and Swift"]
  subgraph CORE["Shared Rust core"]
    C1["<b>Engine</b><br/>location, places,<br/>trips, SOS"]
    C2["<b>Permissions</b><br/>tokens, sessions,<br/>audit"]
    C3["<b>Store</b><br/>SQLCipher,<br/>sync, outbox"]
    C4["<b>Crypto</b><br/>ratchets, seals"]
    C5["<b>Network</b><br/>QUIC, Nostr, BLE"]
    C1 ~~~ C4
    C2 ~~~ C5
  end
  A --> FFI
  I --> FFI
  A --- RTC
  I --- RTC
  RTC -->|"messages in"| FFI
  FFI --> CORE
```

| Concern | Lives in | Why there |
| --- | --- | --- |
| Keys, ratchets, tokens, audit chain | Rust | One implementation to audit, and memory that can be wiped on purpose |
| Database, sync, outbox | Rust, `rusqlite` with SQLCipher | Ratchet step and message must commit in one transaction |
| Anti-jitter, places, trips, crash score, SOS and escort timers | Rust | The simulations in section 2 run against the shipped code |
| QUIC, relays, gateway, BLE framing, route choice | Rust | Identical behaviour, testable on a computer |
| LAN discovery, BLE radio | Kotlin and Swift | System APIs handle the permission prompts and save battery; they pass addresses and bytes to Rust |
| Screen, camera, microphone, encoders, WebRTC | Kotlin and Swift with libwebrtc | Hardware codecs and echo cancellation. Rust decides when a track may start and stop. |
| Screens, permissions, services, extensions | Kotlin and Swift | No cross-platform layer covers them |

### 5.2 The boundary, as code

This shortened interface comes from a file that compiles with UniFFI 0.33 and generates the Kotlin and Swift code. Ten tests call it in both directions, with Python standing in for the phone.

```rust
/// Services only the phone can provide. Written in Kotlin and in Swift, called by the core.
#[uniffi::export(foreign)]
#[async_trait::async_trait]
pub trait Platform: Send + Sync {
    /// Keystore or Secure Enclave opens a wrapped key. The hardware key stays in the chip.
    fn unwrap_key(&self, wrapped: Vec<u8>) -> Result<Vec<u8>, PlatformError>;
    /// Shows the biometric prompt and returns a P-256 signature.
    async fn co_sign(&self, reason: String, message: Vec<u8>) -> Result<Vec<u8>, PlatformError>;
    /// The owner's tap. A tier 3 session cannot start without `Decision::Allow`.
    async fn ask_owner(&self, request: ConsentRequest) -> Decision;
    /// Shows, updates or (with None) removes the session banner and its STOP ALL button.
    fn show_banner(&self, banner: Option<SessionBanner>);
    fn set_tracking(&self, mode: TrackingMode);
    fn wake_me_at(&self, at_ms: u64);
    /// MediaStore, folder or PhotoKit item as a file descriptor the core then owns.
    async fn open_file(&self, handle: Vec<u8>) -> Result<i32, PlatformError>;
}

#[uniffi::export(async_runtime = "tokio")]
impl Core {
    #[uniffi::constructor]
    pub async fn open(dir: String, wrapped_db_key: Vec<u8>, platform: Arc<dyn Platform>) -> Result<Arc<Self>, CoreError>;
    // events from the operating system
    pub fn on_fix(&self, fix: Fix);
    pub fn on_network(&self, link: Link);
    /// Must finish inside `budget_ms`: 30 s in an iOS extension, 10 s after an Android push.
    pub async fn on_push(&self, payload: Vec<u8>, budget_ms: u32) -> PushResult;
    // questions from the screens
    pub async fn timeline(&self, device: Vec<u8>, from_ms: u64, to_ms: u64) -> Result<Vec<TimelineItem>, CoreError>;
    pub async fn accept_session(&self, request: ConsentRequest) -> Result<bool, CoreError>;
    /// Works offline and never waits for the network. Returns how many sessions ended.
    pub fn stop_all(&self) -> u32;
}
```

The generator turns `timeline` into these two signatures:

```
Kotlin  suspend fun timeline(device: ByteArray, fromMs: ULong, toMs: ULong): List<TimelineItem>
Swift   func timeline(device: Data, fromMs: UInt64, toMs: UInt64) async throws -> [TimelineItem]
```

Four rules keep this boundary fast and safe:

- **No media and no file bytes cross it.** Video stays in libwebrtc. Files cross as descriptors: `openFileDescriptor().detachFd()` on Android, a duplicated `FileHandle` descriptor on iOS.
- **Sensor samples cross in one-second batches**, not one by one.
- **Rust never blocks the main thread**, and never calls the phone while it holds a lock.
- **A panic becomes an error.** The app shows it and closes every session, because a half-working session is the dangerous case.

### 5.3 Libraries and versions

All Rust libraries below were resolved, built and run together in one binary on Linux: 381 packages in about two minutes. The schema from section 4 loads there in SQLCipher 4.21. Building for the phones is the first task of Phase 0.

| Purpose | Library and version | Licence | Note |
| --- | --- | --- | --- |
| Bindings | `uniffi` 0.33.0 | MPL-2.0 | [Used in Firefox for Android and iOS](https://github.com/mozilla/uniffi-rs). Still before 1.0, so pin it. |
| Runtime | `tokio` 1.55 | MIT | Two worker threads are enough |
| Ratchets | `vodozemac` 0.12.0 | Apache-2.0 | Needs the feature `experimental-session-config` for config version 2 |
| Nostr | `nostr` 0.45.12, `nostr-sdk` 0.45.8 | MIT | Own wrapper for kind 21059 (section 3.8) |
| QUIC | `quinn` 0.11.12 | MIT or Apache-2.0 | 0-RTT stays off |
| Database | `rusqlite` 0.44.0 with SQLCipher 4.21 | MIT and BSD-style | On Apple systems SQLCipher uses the system’s own crypto. Its licence text must be [visible to users](https://www.zetetic.net/sqlcipher/license/) |
| Messages | `prost` 0.14.6 | Apache-2.0 |  |
| Tokens | `coset` 0.4.2, `ciborium` 0.2.2 | Apache-2.0 |  |
| Signatures, key derivation | `ed25519-dalek` 3.0.0, `hkdf` 0.13.0 | MIT, BSD or Apache-2.0 |  |
| Sealed push handles, post-quantum step | `hpke` 0.15.3, `ml-kem` 0.3.8 | MIT or Apache-2.0 |  |
| Helper from outside | `spake2` 0.5.0-pre.0 | MIT or Apache-2.0 | Pre-release: put it in the audit scope |
| Broadcast extension, iOS 17 to 26 | `str0m` 0.26.0, feature `apple-crypto` | MIT or Apache-2.0 | Small enough for the extension’s memory limit, which must be measured |
| Media, both phones | libwebrtc 150, community builds: `io.github.webrtc-sdk:android`, `WebRTC-SDK` pod | BSD-3-Clause | Build it yourself before launch, so that security fixes do not wait for someone else |
| Gateway | `axum` 0.8, `a2` 0.10 for APNs, `hpke` | MIT | Same workspace, shares the handle format |
| TURN | coturn with time-limited logins | BSD-3-Clause |  |

**Keep the crypto libraries few.** With default features the tree carries three C libraries: `ring`, `aws-lc` and OpenSSL. Set `quinn`, `str0m` and `nostr-sdk` to `aws-lc-rs`. One small patch remains: the socket crate under `nostr-sdk` still switches `ring` on. SQLCipher keeps OpenSSL on Android. No library in the tree uses the GPL or AGPL.

**Android side.** Kotlin 2.5, Jetpack Compose, Play services location, WorkManager, Media3, Core-Telecom, FCM. Native code must be aligned for [16 KB memory pages](https://developer.android.com/guide/practices/page-sizes), which Google Play requires. New versions must [target Android 16 or later](https://developer.android.com/google/play/requirements/target-sdk).

**iPhone side.** SwiftUI with the scene lifecycle, Core Location, ActivityKit, ScreenCaptureKit, CallKit, PushKit, App Intents.

### 5.4 Two Android builds, one iPhone build

The same code produces a Google Play build and a direct build. Extra permissions sit only in the direct build’s own source folder, so the Play package never contains them.

|  | Play build | Direct build |
| --- | --- | --- |
| Notification mirroring and reply | Yes | Yes |
| Full SMS inbox and new SMS | No, unless Google grants an exception | Yes |
| Browsing all files | Media and chosen folders | Yes, with all-files access |
| Installing received apps | Only if Google approves the declaration | Yes |
| Screen control | Yes, as a separate add-on app, with declaration and disclosure | Yes |
| Push | FCM through the gateway | FCM or UnifiedPush |
| Updates | Google Play | Signed update file, checked by the app; the owner confirms |
| Application id | `app.example.circle` | `app.example.circle.direct` |

- **Separate ids are deliberate.** The two builds have different signing keys, so one cannot update the other. A person who switches adds the new build as a new device.
- **Extra friction.** Android 13 and later restricts accessibility and notification access for apps installed from a downloaded file, until the user allows it in the app’s settings page.
- **Verified developer.** Google’s [developer verification](https://developer.android.com/developer-verification) took effect on September 30, 2026 in selected countries and expands worldwide in 2027. The direct build needs a registered developer.
- **iPhone.** One build. Features that iOS cannot offer are absent from the program, not hidden, because guideline 2.5.19 forbids dormant features.

### 5.5 Source layout

```
core/             Rust workspace
  circle-proto    Protocol Buffers, framing, tokens
  circle-crypto   key schedule, ratchets, seals, slots
  circle-store    schema, migrations, audit chain, sync
  circle-engine   location filter, places, trips, crash score, SOS, escorts
  circle-net      QUIC, relays, gateway client, BLE frames, route choice
  circle-ffi      the only crate that knows UniFFI
  circle-cast     str0m sender for the iOS 17 to 26 broadcast extension
android/          app, location, session, notifications; control (add-on app on Play); flavours play and direct
ios/              App, LocationPush, NotificationService, Share, Widgets, Broadcast
gateway/          push and TURN logins, no disk
lab/              simulators, test relay and TURN in containers, device-farm scripts
```

### 5.6 Checks that run on every change

| Check | Tool | Blocks a release when |
| --- | --- | --- |
| Shared test vectors: tokens, framing, safety number, slot keys | Rust, Kotlin and Swift read the same JSON files | Any platform differs by one byte |
| Fuzzing of every parser that takes network bytes | `cargo-fuzz` | Any crash |
| Schema and migrations | The 50 checks of section 4, on phones too | Any failure |
| Location engine | The 250-day simulation, plus recorded real trips | Any false alert, or a missed crossing |
| Dependencies | `cargo-deny`, lock files, a bill of materials | Known vulnerability or forbidden licence |
| Permissions in the Play package | Compare the merged manifest with an approved list | Any extra permission |
| Memory and size | Location service within Google’s memory limits (section 7.1). Core library under 12 MB per processor type *target* | Over either limit |
| Same source, same bytes | Rebuild the direct build and the gateway from the public code | Files differ |

### 5.7 Options considered and not chosen

| Option | Why not | When it would be right |
| --- | --- | --- |
| Flutter or React Native | Services, extensions, capture and accessibility need native code anyway. A second runtime does not fit in small iOS extensions. | An app that is mostly screens |
| Kotlin Multiplatform core | Good for sharing Kotlin. Ratchets, QUIC and Nostr of this quality exist in Rust, and secrets are harder to wipe in garbage-collected memory. | A team with no Rust and no plan to learn it |
| `libsignal` | AGPL-3.0 would apply to the whole app | An app published under the AGPL |
| `openmls` 0.10 | MLS needs an agreed order of group changes (section 3.4) | Groups of hundreds with an ordering server |
| `iroh` 1.7 | Strong QUIC hole punching, but video still needs WebRTC, so there would be two ways through every NAT | If file speed over DataChannels disappoints |
| `webrtc` 0.22 in Rust | Still an alpha, without the phones’ hardware encoders | Tests on a computer |
| `h3` 0.0.9 | HTTP/3 adds nothing between two own endpoints | A browser as the viewer |
| `mdns-sd` on the phones | iOS needs a special entitlement for raw multicast | The computers in the test lab |

## 6. Phased development roadmap

First test the nine things that can break the design, then ship one reviewed release per phase. The brief leaves store compliance to Phase 3. This plan spreads it: each release asks only for the permissions it uses, so a refused feature cannot hold back the others.

![Roadmap: four phases, each closed by a gate](diagrams/roadmap.svg)

The weeks are planning estimates for a team of eight: two for Rust, two for Android, two for iOS, one for design and product, one for testing. They add up to 42 to 56 weeks. Replace them with measured speed after Phase 0.

### 6.1 Phase 0: prove the risky parts

| # | Question | Test | Pass | If it fails |
| --- | --- | --- | --- | --- |
| 1 | Does iOS 27 keep a screen stream alive while the person uses other apps? | 20 sessions of 30 minutes on three iPhone models | 19 end only when the person ends them | iPhone screens are shared as stills, or inside the app only |
| 2 | Will Apple grant Critical Alerts and SafetyKit, and does location push hold up? | Apply in week 1, with a demo video. Send 300 location pushes over two days | Both granted; 95 % of the pushes answered within 30 s | 500 m location steps; AlarmKit for ringing; own crash detection |
| 3 | Do pushes wake sleeping Android phones? | 500 pushes overnight on Samsung, Xiaomi, Motorola and Pixel | 95 % act within 30 s | Ask for the battery exemption during setup |
| 4 | Do relays keep their promises? | 10,000 back-dated, expiring, login-protected events on six relays for 8 days | 99.9 % arrive through any two of three | Run one relay and pay for two |
| 5 | How much battery does a day of tracking use? | Four phones, four daily routines | 5 % or less for a commuter | Longer intervals |
| 6 | How many phone pairs connect without TURN? | 200 pairs across home Wi-Fi and three mobile carriers | 80 % or more | Larger TURN budget |
| 7 | Is remote control smooth, and does the owner’s finger win? | Scripted taps, drags and pinches on Android 11 to 17 | 150 ms on a LAN; the owner takes over within 100 ms | Taps and keys only |
| 8 | Does the core run well on old phones? | Rust core with SQLCipher on a 2019 Android phone and an iPhone with iOS 17 | Under 12 MB; database open in 100 ms | Trim libraries |
| 9 | Does Google accept the sensitive uses? | Closed test with the declarations for background location, precise location and accessibility | All accepted | Screen control moves to the direct build. Background location has no substitute: rework and resubmit. |

Order the Apple requests and the Google test first. They depend on other companies and take the longest.

### 6.2 Phase 1: core family safety

**Ships:** features 1, 2, 3, 4, 6, 7, 18, 19 and 20; trip statistics from 5; offline breadcrumbs from 8; ringing from 16.

1. Identity, circle log, encrypted store, outbox and relays. Two phones exchange positions.
2. Location engine, places, timeline and background operation on both systems.
3. Push gateway, SOS, escorts, medical card, Telegram bridge, live view over WebRTC data channels.
4. Crash detection in silent mode: it calculates a score and stores it on the phone, but alerts nobody.
5. Test with 50 families for two weeks, then store review.

**Gate 1**

- At most one false place alert per family per month; 95 % of arrivals reported within 3 minutes.
- 99 % of test SOS messages reach another phone within 10 s when it is awake, 60 s when asleep.
- Battery use of 5 % a day or less for a commuter.
- Outside review of the crypto design finished, no serious finding open.
- Background location approved in both stores, and Google’s declaration for precise location accepted.

### 6.3 Phase 2: file and media hub, clipboard

**Ships:** features 9, 10, 14, 15 (notifications and reply) and 17; BLE hop from 8; crash alerts from 5.

1. LAN discovery, QUIC blocks, catalogue and thumbnails.
2. Resume, LAN-to-internet handover, video pieces, app sharing on Android.
3. Clipboard, links, notification mirroring with filters, diagnostics and settings panels.
4. BLE hop between phones; crash detection switched on after its own tests.

**Gate 2**

- 10 GB across 20 forced network switches, every hash correct. 200 Mbps or more on Wi-Fi 6.
- None of 500 sample bank messages and one-time codes leaves the phone.
- No false crash countdown in 1,000 hours of recorded driving. At least 90 % of replayed crash-test recordings detected.
- Notification access, photo access and app installation approved, or moved to the direct build.

### 6.4 Phase 3: remote help and hardening

**Ships:** features 11, 12 and 13; lock and wipe from 16; helpers from outside the circle; the direct Android build with full SMS and file access.

1. Screen viewing and annotation, then voice, then camera and microphone, then control. Control comes last because it carries the most risk. On Google Play it ships as its own add-on app.
2. Protected-app list, scam warning, Monitor mode, STOP ALL under every failure.
3. Outside penetration test and code audit, fixes, second check.
4. Direct build with a verified developer account.

**Gate 3**

- Three testers get two days each. None starts a camera, microphone or screen without a tap on that phone, and none hides a session.
- STOP ALL ends every stream within 0.5 s, also in airplane mode.
- 50 banking and password apps: no readable frame reaches the helper.
- No high-severity audit finding open.
- Accessibility, screen capture, camera and microphone declarations approved.

### 6.5 Running costs to plan for

No database does not mean no bill. These volumes follow from the measured message sizes in section 1.

| Service | Volume | What to plan |
| --- | --- | --- |
| Relays | One phone with three history viewers sends each relay about 0.3 MB a day; 100,000 phones send 30 GB a day | Public relays owe you nothing. Run one yourself, open source and with the same short expiry, and pay two other operators. |
| Push gateway | At 30 pushes per phone and day, 100,000 phones make about 35 a second | Two small machines in different regions, no disk |
| TURN | One relayed hour at 1.5 Mbps is 0.7 GB in and 0.7 GB out | The largest variable cost. Gate question 6 gives the share of sessions that need it. |
| Signed static files | Protected-app list, relay list, lowest safe version | Any web host; phones check the signature |

### 6.6 Work that is not code

| Before | Needed |
| --- | --- |
| Phase 0 | A registered company as publisher. Apple [asks for a legal entity](https://developer.apple.com/app-store/review/guidelines/) for apps that need sensitive data (5.1.1 ix). Google asks health apps for [an organisation account](https://support.google.com/googleplay/android-developer/answer/10788890), and its D-U-N-S number [can take 30 days](https://support.google.com/googleplay/android-developer/answer/13628312). Name and trademark search. |
| Phase 1 release | Privacy policy, Google’s data safety form, its declarations for background location, precise location, service types and health, Apple’s privacy details and encryption papers, reporting and blocking inside the app, trader status in both stores, a data-protection impact assessment, support and abuse contacts |
| Phase 2 release | Google’s declarations for photo access, app installs and local network access; help pages for every permission |
| Phase 3 release | Published audit summary, a safety page for people who fear being watched, and a contact at a domestic-violence organisation who has reviewed it |

**Left out on purpose:** child mode, desktop and web viewers, watches, and staffed services such as dispatch. Each can follow Phase 3 without changing the protocol.

## 7. Store rejection failure modes and exact mitigations

Six things carry most of the review risk: background location, remote control, screen viewing, camera and microphone, messages, and critical alerts. Each has a design change below, the proof to send, and a version that ships if the answer is still no. Nobody can promise approval, because reviewers decide case by case.

Both rulebooks were read at the source in December 2026: Apple’s [guidelines of October 16, 2026](https://developer.apple.com/app-store/review/guidelines/), and each Google Play policy and help page linked below. Seven links were not opened: TeamViewer, AnyDesk, RustDesk, The Hacker News, Google’s security blog, Justia and Brazil’s data-protection authority. What this section says about them rests on search summaries.

### 7.1 Google Play: what gets refused, and the design that passes

| What gets refused | Google’s reason | Design that passes | Proof to send |
| --- | --- | --- | --- |
| **Background location**, `ACCESS_BACKGROUND_LOCATION` | Asked at first launch, not explained in the app, or not needed for the main function. It takes a [declaration, a video and a prominent disclosure](https://support.google.com/googleplay/android-developer/answer/9799150). Declaring more than one feature is a refusal by itself. | Location “while using” first. The background request comes when the owner turns on a place or constant sharing, after the text in 7.3. Refusing keeps check-ins, escorts and sharing with the app open. | Declare one feature: family members share their position, which is [Google’s own example](https://developer.android.com/develop/sensors-and-location/location/permissions). A video of 30 seconds or less: disclosure, permission, app closed, alert on the second phone. Repeat the disclosure in the store description and on the website. |
| **Permanent precise location**, `ACCESS_FINE_LOCATION` | From January 27, 2027 [every app that asks for it](https://support.google.com/googleplay/android-developer/answer/17033915) must declare why approximate location or the one-time location button is not enough. | Constant sharing cannot work through that button, which is [required only](https://developer.android.com/guide/topics/permissions/private-alternatives/location-button) where every use is a single session. With approximate location, the map shows a wide circle and places pause. | In the form, choose “Live tracking” and “Area specific actions”. State what fails without precision: arrivals, the SOS position, trip start. |
| **Background services**: `location`, `camera`, `microphone`, `mediaProjection`, `connectedDevice`, `phoneCall`, `mediaPlayback` | A service type [declared in Play Console](https://developer.android.com/develop/background-work/services/fgs/service-types) without a visible task that the user started. From January 27, 2027 geofencing [no longer counts](https://support.google.com/googleplay/android-developer/answer/16926792) as a reason. | Fences use `GeofencingClient`, transfers use a user-initiated job (a data-sync service before Android 14), and every service ends with its task. Each release lists only the types it uses. Ringing is the weak point, because someone else starts it. Its fallback is an insistent notification with an alarm sound, which needs no service. | For each type: its purpose, what the user loses if the system delays or stops it, and a video of the tap that starts it. The table below names the use to choose. |
| **Remote control**, `AccessibilityService` | Posing as an accessibility tool, no disclosure, or a service that [acts on its own](https://support.google.com/googleplay/android-developer/answer/10964491), changes settings unasked or blocks removal. | `isAccessibilityTool` stays false. The service lives in a separate add-on app, as at [TeamViewer](https://www.teamviewer.com/en/global/support/knowledge-base/teamviewer-classic/mobile/android/universal-add-on-for-android/) and [AnyDesk](https://support.anydesk.com/docs/anydesk-for-android.md), so a refusal does not touch the main app. It repeats a named person’s live gestures and nothing else. | Accessibility declaration, and a sentence in the store description. Video with both phones in the picture: the whole disclosure, refusing it, opening it again, consent, a gesture, the owner’s finger taking over, STOP ALL. |
| **Screen viewing**, `MediaProjection` | Capture that starts without the system dialog, runs unseen or outlives its purpose. Getting around another app’s [`FLAG_SECURE`](https://support.google.com/googleplay/android-developer/answer/9888379) is forbidden. | The system dialog at every session, a notification with the viewer’s name, an end at screen lock. Windows marked `FLAG_SECURE` stay black, and nothing read from them is sent. Android 15 and later also [hides passwords and one-time codes](https://developer.android.com/about/versions/15/behavior-changes-all) from viewers. | Video from the first tap to STOP. |
| **Camera and microphone from afar** | A stream that the person holding the phone did not start is what spyware does. | The tap happens on the phone being viewed. Android [refuses other starts](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) anyway. Monitor mode is armed in person, shows a banner and ends after 12 hours. | Video of both phones, and a sentence in the store description. |
| **Notification mirroring**, `NotificationListenerService` | Sending other people’s messages off the phone without saying so breaks the user data policy. No separate declaration form was found. | A disclosure before the system page. The app list starts empty, banking and password apps are locked out, codes are hidden, nothing is stored. | Data safety form, video, a sentence in the store description. |
| **SMS and call log**, `READ_SMS`, `SEND_SMS`, `READ_CALL_LOG` | Reserved for the [default SMS, phone or assistant app](https://developer.android.com/guide/topics/permissions/default-handlers), with a few named exceptions. Each is temporary, and only for a core function that has no other way. | None of these permissions is in the first Play package. Replies go through the message’s own notification. SOS opens the SMS app with the text ready. Two of [Google’s exceptions](https://support.google.com/googleplay/android-developer/answer/10208820) fit later: syncing SMS across devices for feature 15, and emergency alerts with `SEND_SMS` only. | Nothing, while the permissions are absent. A build check enforces that. |
| **Photos and videos**, `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` | [Reserved for apps](https://support.google.com/googleplay/android-developer/answer/14115180) whose main purpose needs broad access, or where the photo picker technically cannot do the job. | Declare the media browser as a core function. If refused, viewers see only [items the owner selected](https://developer.android.com/about/versions/14/changes/partial-photo-video-access) and chosen folders. | Why the picker fails here: the person browsing holds a different phone. |
| **Installing received apps**, `REQUEST_INSTALL_PACKAGES` | Allowed where sending, receiving and installing app packages is a [core function](https://support.google.com/googleplay/android-developer/answer/12085295). Sharing between phones counts only as the app’s core purpose. Every install is the user’s choice. | The store description names file and app transfer as a main function. The system installer asks each time. A refusal is possible: received files are then saved to Downloads. | Declaration as file transfer; video of one transfer and install. |
| **List of installed apps**, `<queries>` for apps that can be opened | Google treats the list as personal data. Any method that [comes close to a full list](https://support.google.com/googleplay/android-developer/answer/16558241) is restricted to core functions that users see. | Two uses only: choosing whose notifications to mirror, and sending an app. The list leaves the phone only after the text in 7.3 and an `app.list` permission. If refused, an app joins the mirror list when it first notifies. | Video of both uses, and a sentence in the store description. |
| **Direct Wi-Fi links**, `ACCESS_LOCAL_NETWORK` when targeting Android 17 | From [August 25, 2027](https://support.google.com/googleplay/android-developer/table/12921780) a [declaration](https://support.google.com/googleplay/android-developer/answer/18100766) must show why the system’s device picker is not enough. | Links between phones that are already paired are the core of the file hub. If refused, the [picker](https://developer.android.com/privacy-and-security/local-network-permission) lets the owner choose one phone without the permission. | Why a picker is not enough: several known phones that reconnect without a tap. |
| **Alarms and full-screen alerts**, `USE_EXACT_ALARM`, `USE_FULL_SCREEN_INTENT` | The first is [for clock and calendar apps](https://developer.android.com/develop/background-work/services/alarms/schedule). The second is on by default only for [calls and alarms](https://support.google.com/googleplay/android-developer/answer/13392821); other apps must ask the user. | `SCHEDULE_EXACT_ALARM` instead, which the user grants. Full screen only for incoming voice calls; an SOS falls back to a loud notification. | Full-screen declaration that names the call function. |
| **Battery exemption** | Not accepted without a core need. | Google’s table [accepts safety apps](https://developer.android.com/training/monitoring-device-state/doze-standby) that protect users and families. The app asks only after a phone has missed wake-ups. | That table row. |
| **Remote lock**, device admin | An active device admin cannot be uninstalled, which looks like stalkerware. | Only the `force-lock` policy, off by default. “Remove this app” in the settings gives the role back first. | The removal steps in the review notes. |
| **Medical card** | Every app fills in the [health declaration](https://support.google.com/googleplay/android-developer/answer/14738291), and a card with health details counts as a health feature. | Declare “Emergency and First Aid” and “Healthcare Services and Management”. The card holds the owner’s own words, gives no advice, and reminds people to ask a doctor. | Google’s [required words](https://support.google.com/googleplay/android-developer/answer/16679511) in the store description: “not a medical device and does not diagnose, treat, cure, or prevent any medical condition.” |
| **Content between people** | The app needs [accepted terms, reporting and blocking](https://support.google.com/googleplay/android-developer/answer/9876937). | The terms are accepted before someone joins a circle, so before anything can be sent. Block and report sit on every person, as in 7.2. | Screenshots of the three functions. |
| **Tracking an adult** | Monitoring apps are allowed for children and employees only. A partner may not be tracked [even with consent](https://support.google.com/googleplay/android-developer/answer/9888380). | This is sharing, not monitoring. Each adult installs the app, turns on their own sharing, sees who can see them, and can pause or leave. No `isMonitoringTool` flag, because nobody is monitored. If Google disagrees, the flag’s value `other` [asks for an assessment](https://support.google.com/googleplay/android-developer/answer/12955211); Play Protect then warns users. | Listing and screenshots of two people sharing with each other. |
| **Children** | A child mode makes this a monitoring app: the [`child_monitoring` flag](https://support.google.com/googleplay/android-developer/answer/12955211), a permanent notification, store disclosure and the Families rules. | Not in these releases. Target ages start at 13, and [Play Age Signals](https://developer.android.com/google/play/age-signals/overview) supplies the age range where a law asks for it. | A target-audience form that matches the listing. |
| **The direct build** | An app from Play [may not update or replace itself](https://support.google.com/googleplay/android-developer/answer/9888379) from another source. | The Play build never mentions, links to or downloads the direct build. The website explains both. | None. |

**What to choose in the service form.** Google [lists the accepted uses](https://support.google.com/googleplay/android-developer/answer/13392821) for each service type. These fit the app.

| Service type | Use to choose | What the video shows |
| --- | --- | --- |
| `location` | User-initiated location sharing | The owner turns on sharing, or starts an escort |
| `connectedDevice` | Continuous data transfer to an external device | Two phones pair inside the app, then send a file |
| `mediaProjection` | Media or content projection | The owner starts sharing the screen |
| `camera` | Background camera streaming | The owner starts the video |
| `microphone` | Background audio access | The owner starts the sound |
| `phoneCall` | Calling | A voice call begins |
| `dataSync`, before Android 14 | Network transfer, upload or download | The owner starts a transfer |
| `mediaPlayback` | No listed use covers an alarm: enter “find my phone” by hand | The owner tests the ring |

**Never requested in the Play package:** `READ_CONTACTS` (invites use the share sheet), `QUERY_ALL_PACKAGES`, `MANAGE_EXTERNAL_STORAGE`, `READ_CALL_LOG` and `USE_EXACT_ALARM`. Google’s [list for all-files access](https://developer.android.com/training/data-storage/manage-all-files) does include file managers and device-to-device transfer, so a later request is possible.

**Android itself blocks remote control in some moments.** The app explains these cases and never works around them.

- **During a phone call.** Android 16 [refuses to switch on accessibility](https://blog.google/security/whats-new-in-android-security-privacy-2025/) while the owner talks to someone who is not a contact. Set up control before the call.
- **Advanced Protection.** With it on, Android 17 is reported to [take accessibility away](https://thehackernews.com/2026/10/android-17-advanced-protection-locks.html) from every app that is not an accessibility tool. The app asks [`AdvancedProtectionManager`](https://developer.android.com/privacy-and-security/advanced-protection-mode) and offers viewing and drawing instead.
- **Protected screens.** Any app can open a screen [to accessibility tools only](<https://developer.android.com/reference/android/view/View#setAccessibilityDataSensitive(int)>). A helper’s touch does nothing there.
- **Scams.** RustDesk [left Google Play by its own choice](https://rustdesk.com/blog/rustdesk-and-remote-access-scams) because scammers used it. The scam warning and the 60-second lock of feature 11 are therefore arguments to put in the review notes.

| Date | What changes on Google Play | Effect here |
| --- | --- | --- |
| January 27, 2027 | Declaration for every app that asks for [precise location](https://support.google.com/googleplay/android-developer/answer/17033915). Geofencing no longer justifies a service | Send it with the first release |
| February 1, 2027 | No updates without [16 KB pages](https://developer.android.com/guide/practices/page-sizes) | Build setting from day one |
| February 1, 2027 | Every developer account must have declared its [trader status](https://support.google.com/googleplay/android-developer/answer/17594752), or updates stop | Declare it when the account is opened |
| February 15, 2027 | [Memory limits](https://developer.android.com/blog/posts/elevating-app-quality-reducing-memory-usage-and-improving-device-migration). Apps with more than 10 MB of DEX code need [25 % of it optimised](https://support.google.com/googleplay/android-developer/table/12921780) by a tool such as R8 | Watch the location service’s memory in Phase 0 |
| April 2027 | [Zero-tap sign-in](https://developer.android.com/blog/posts/elevating-app-quality-reducing-memory-usage-and-improving-device-migration) after changing phones, for apps with sign-in | None expected: there is no sign-in. A new phone is added from the old one. |
| August 2027 | Expected, not announced: Android 17 as the minimum target, as [Android 16 was in 2026](https://developer.android.com/google/play/requirements/target-sdk) | Target Android 17 from the start |
| August 25, 2027 | Declaration for local network access, when targeting Android 17 | Send it with the file hub |
| During 2027 | [Verified developer](https://developer.android.com/developer-verification) needed worldwide for apps outside Play | Register before the direct build. [Play Console](https://support.google.com/googleplay/android-developer/table/12921780) also accepts apps from outside Play |

### 7.2 App Store: what gets refused, and the design that passes

Numbers refer to Apple’s [guidelines](https://developer.apple.com/app-store/review/guidelines/).

| What gets refused | Apple’s rule | Design that passes | Proof to send |
| --- | --- | --- | --- |
| **Always-on location** | 5.1.1: consent that can be withdrawn, and no forcing. 5.1.2 (i): no function may demand location first. 5.1.5: ask before collecting or sending. | “While Using” first, “Always” after the first place is saved. Refusing leaves check-ins, files and calls. The location push extension answers only [people the owner approved](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension), which is Apple’s condition for it. | Video: app closed, arrival alert, then the map updating. |
| **Background modes** | 2.5.4: only for their intended purposes. | `location` for trips and live view. `audio` while a stream or call runs, never silence. `voip` pushes [always show a call](https://developer.apple.com/documentation/pushkit/responding-to-voip-notifications-from-pushkit). Bluetooth modes in trip mode only. The push-to-talk mode serves the walkie-talkie; screen capture runs only while the owner shares. | One line per mode in the review notes. |
| **Camera and microphone** | 2.5.14: explicit consent, and a visible or audible sign. | A tap on the phone being viewed starts every stream. A red frame, the viewer’s name and a tone come on top of the system’s own dot. The viewer gets no record button. | Video of both phones: nothing runs before the tap. |
| **Screen viewing** | 2.5.14 again. 2.5.1: system interfaces only for their intended purposes. | iOS 27: the system’s sharing picker. Older: the broadcast button. Both need the owner’s tap. Hide Screen is always one tap away. | Two videos, on iOS 26 and iOS 27. |
| **Controlling an Android phone from an iPhone** | 4.2.7 restricts remote desktops that mirror *specific* software. A generic mirror of the host device falls outside those limits. | The whole screen, as it is. No app catalogue, no game or media launcher, nothing for sale in it. | A paragraph on who owns the other phone and how they consent each time. |
| **The word “Android”** | 2.3.10: no names or images of other mobile platforms without approved interactive functionality. | Name, subtitle, icon and screenshots say “the other phone”. Help texts name Android only after approval. | The request itself, in the review notes. |
| **Critical alerts** | The [entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts) is granted on request. 2.5.9: no interference with the volume buttons or the silent switch. | Four uses: SOS, crash, missed escort, ring my phone. Each has its own switch and a rate limit. Everything else is time-sensitive or ordinary. The app never touches buttons or volume. | The request form, with the four texts and who can send them. |
| **Emergency claims** | 5.1.5: location functions should not provide emergency services. 1.1.6: no inaccurate device data. | SOS says “alerts your circle, not the emergency services”, then offers the dialer. Crash detection is called an aid that can miss a crash. | The same sentences in the listing and at first use. |
| **Medical card** | 5.1.3 (ii): no personal health information in iCloud. 1.4.1: remind people to ask a doctor. | The owner’s own words, with no scores or advice. Kept out of every backup and out of Telegram. The editing screen carries the reminder. | Screenshot of the editing screen. |
| **Phone diagnostics** | Free storage and start time are [restricted data](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). They may not leave the phone, except in a bug report that the person sends. | An iPhone shows its free storage on its own screen only. The report it sends leaves out storage and uptime. | The privacy manifest below. |
| **Pushes with content** | 4.5.4: pushes must not be required, and should not carry sensitive information. | Apple only ever sees “New family alert”; the extension decrypts on the phone. With pushes off, the app syncs when opened. | A test with notifications refused. |
| **Content between people** | 1.2: a filter, reporting, blocking and a published contact. | Block and report sit on every person. A report sends only what the user picks, because nobody else can read it. Strangers cannot send anything. | Screenshots of both functions. |
| **Hidden functions** | 2.5.19: nothing hidden, dormant or undocumented. 2.3.1: every new function described with specificity. | What iOS cannot do is not in the program. Nothing can be switched on from outside; a signed file may only switch something off. | A function list per release, as in 7.4. |
| **Contacts** | 5.1.1 (iii): use a picker or share sheet. 5.1.2 (v): no Select All, and show the message first. | Invites go through the share sheet, one person at a time. The address book is never read. | None. |
| **Look-alikes** | 4.1 and 5.2.1: no copies, no other brand’s name. | Own name, icon, colours and words. “Life360” and “AirDroid” appear in neither the app nor the listing, keywords included. The same holds on Google Play. | Trademark search from Phase 0. |
| **Telegram** | 5.2.2: only as the other service’s terms allow. | The owner’s own bot, the public Bot API, no Telegram logo as your own. | Link to the terms in the notes. |
| **Accounts and publisher** | 5.1.1 (v): no forced login, deletion inside the app. 5.1.1 (ix): a legal entity for sensitive data. | There is no account. “Delete my identity” erases the keys, tells the circle and asks the relays to delete. A company publishes the app. | The path to that screen. |
| **Selling extra relay or TURN capacity** | 3.1.1: in-app purchase for functions inside the app. 4.10: no charge for built-in abilities such as push or camera. | Sell capacity through in-app purchase on the iPhone, and through [Google Play’s billing](https://support.google.com/googleplay/android-developer/answer/9858738) on Android. Keep camera, push and SOS free. | None at launch. |
| **Networks without IPv4** | 2.5.5: must work on IPv6-only networks. | Gateway, relays and TURN answer on IPv6, tested behind NAT64. | Test report. |
| **Encryption papers** | [Export rules](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) apply, because the app brings its own encryption. | `ITSAppUsesNonExemptEncryption` is `YES`. The documents are uploaded once, and Apple’s code goes into `Info.plist`. | That code. |

**Privacy manifest.** App Store Connect [refuses uploads](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) that use these interfaces without a stated reason. The Rust core counts as part of the app.

| Data | Reason codes | Use here |
| --- | --- | --- |
| File times and sizes | `C617.1`, `3B52.1` | The app’s own files; folders the owner picked |
| Time since start | `35F9.1` | Timers. Only the time between the app’s own events may be sent. |
| Free storage | `E174.1`, `85F4.1` | A check before receiving a file; the figure on the owner’s own screen |
| Stored settings | `CA92.1`, `1C8F.1` | The app’s own settings, and those shared with its extensions |

### 7.3 Texts that can be used as written

Each Android text gets its own screen, right before the system asks, with two equal buttons: “Not now” and “Continue”. “Circle” stands for the final app name and “Ana” for the other person. The location text follows [Google’s recommended wording](https://support.google.com/googleplay/android-developer/answer/9799150): it names every function that works in the background, and none that the release lacks.

| Shown before | Text |
| --- | --- |
| Background location | “Circle collects location data to enable live sharing with the people you choose, arrival alerts, trip history, escorts, SOS and crash alerts, even when the app is closed or not in use. Only those people can read it. You can pause at any time.” |
| Accessibility, in the add-on | “Circle Control uses the accessibility service so that a person you approve can tap, swipe and type on this phone during a session you start. During a session it can see what is on the screen. Outside a session it does nothing. One tap stops it.” |
| Notification access | “Circle reads the notifications of the apps you choose and sends them, encrypted, to your other phone. They can contain other people’s messages. Banking, password and login-code apps are always left out.” |
| Screen sharing | “Ana will see everything on this screen, including messages that appear. Close anything private first. If a stranger called and asked you to do this, stop now.” |
| Camera or microphone | “Ana will see and hear what is around this phone until you tap Stop. Tell anyone who is with you.” |
| Photo access | “People you approve can look through the photos and videos you allow here, until you switch it off.” |
| List of apps | “People you approve can see which apps are installed on this phone, until you switch it off.” |

```
/* InfoPlist.strings, iPhone */
NSLocationWhenInUseUsageDescription = "Shows your position to the people in your circle while you use the app.";
NSLocationAlwaysAndWhenInUseUsageDescription = "Lets your circle see where you are and get arrival alerts when the app is closed. You can pause at any time.";
NSMotionUsageDescription = "Tells walking from driving to save battery, and notices a hard crash.";
NSCameraUsageDescription = "Shows live video to a person you approve, and scans the codes that add family members.";
NSMicrophoneUsageDescription = "Lets you talk to your circle, share sound after you tap Start, and add a short recording to an SOS if you switch that on.";
NSPhotoLibraryUsageDescription = "Lets people you approve browse the photos you allow.";
NSPhotoLibraryAddUsageDescription = "Saves photos and videos that you receive.";
NSBluetoothAlwaysUsageDescription = "Finds your group nearby when there is no signal, and connects an SOS button.";
NSLocalNetworkUsageDescription = "Connects directly to your family's phones on the same Wi-Fi, so files stay off the internet.";
NSFaceIDUsageDescription = "Confirms it is you before sharing files, your screen or your card.";
NSAlarmKitUsageDescription = "Rings this phone when your family looks for it, or when an escort runs late.";
```

`Info.plist` must also list `_circle1._udp` and the Multipeer type `_circle1-near._tcp` under [`NSBonjourServices`](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbonjourservices). These entries belong in the app, [not in its extensions](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

**In the store listing, write** “share your location with your family, by choice” and “help a relative with their phone while they watch”. **Never write** track, spy, monitor, secretly, catch, emergency service or guaranteed.

### 7.4 What the reviewer receives

A reviewer holds one phone, while every feature needs two. The review notes therefore carry a link that joins a demo circle with two real phones in the test lab.

- The demo phones follow a recorded route, answer calls, offer test files and ask to view the reviewer’s screen.
- They join as ordinary members. The app contains no review mode, so nothing in it is hidden or undocumented.
- They stay online around the clock during a review. A video of under a minute covers each feature if a network blocks them.

```
WHAT IT DOES       Family members share their location by mutual choice
                   and help each other with their phones.
HOW TO TEST        No login. Open this link on the test phone: <invite link>
                   Two demo phones, "Ana" and "Leo", answer day and night.
NEW IN THIS VERSION
  1. Screen viewing. People > Ana > Get help > Share my screen.
     The system picker opens. Ana's name and a Stop button stay visible.
  2. <one numbered entry per new function, with its path>
BACKGROUND MODES   location: trips and live view. audio: streams and calls the user
                   started. voip, push-to-talk: calls only. bluetooth: trip mode only.
                   screen-capture (iOS 27): sharing that the user started.
                   remote-notification, fetch, processing: sync and clean-up.
CRITICAL ALERTS    SOS, crash, missed escort, ring my phone. Nothing else.
REMOTE SESSIONS    Never start without a tap on the phone being viewed.
OTHER PLATFORMS    Family members may use Android phones. We ask to name Android
                   in the help texts (2.3.10).
DATA               No accounts and no user database. Content is end-to-end
                   encrypted, and we cannot read it.
VIDEOS             <one link per sensitive function>
CONTACT            <name, phone, time zone>
```

**Privacy forms.** Recommended answers, to be checked by a lawyer. When in doubt, declare: a form that says too little can get an app removed.

| Data | Google’s data safety form | Apple’s privacy details |
| --- | --- | --- |
| Positions, files, messages, medical card | Not collected, because they are [end-to-end encrypted](https://support.google.com/googleplay/android-developer/answer/10787469) | Not collected: the company [cannot access them](https://developer.apple.com/app-store/app-privacy-details/) |
| Inbox keys and times on a relay you run | Collected: device or other IDs, for app functions | Collected: Device ID, for app functions, not linked to identity |
| Push handle at the gateway | Collected: device or other IDs, for app functions. Not “ephemeral”, because the abuse counter remembers the handle for an hour | Collected: Device ID, for the same reason, not linked to identity |
| Crash reports the owner sends | Collected, optional | Collected: crash data |
| Alerts sent through Telegram | Collected, optional: precise location and messages. Not “shared”, because the owner links the bot [after a disclosure](https://support.google.com/googleplay/android-developer/answer/10787469) | Collected, to be safe: precise location, other user content |

Both forms also ask about accounts and deletion. The app has no accounts, and “Delete my identity” inside it is the deletion path.

### 7.5 Law that a store approval does not cover

A store approval is not a legal opinion. A lawyer should check these points in every launch country; this table is engineering input, not legal advice.

| Topic | Risk | Built in | Still to decide |
| --- | --- | --- | --- |
| Listening and calls | Many places require everyone in a conversation to agree to a recording or an outside listener. [US states differ](https://justia.com/50-state-surveys/recording-phone-calls-and-conversations). | Viewers cannot record; the only recording is the owner’s own SOS clip. A tone, a banner, and the advice to tell people nearby | Where Monitor mode must stay off |
| Following an adult | Secret tracking is a crime in many countries, and a partner can be pressed to “consent”. | Pause and leave without approval, “Who can see me”, weekly summary, no hidden mode | Abuse contact, safety page, review by a domestic-violence organisation |
| Personal data | Location and health details fall under laws such as the GDPR and Brazil’s LGPD. Whoever runs the gateway and a relay handles IP addresses and keys. | No content, no logs, 9 days at most on a relay | Impact assessment, and what you answer to official requests |
| Children and teens | Brazil’s [Digital ECA](https://www.gov.br/anpd/pt-br/assuntos/eca-digital/eca-digital-english), in force since March 17, 2026, covers services that minors are likely to use. Stating one’s own age is not enough there. | No child mode, age range from the stores, sharing off until chosen | Age check and defaults before launching in Brazil |
| Other people’s words | Mirrored notifications contain messages from people who never agreed. | The owner’s own second phone only, by default | Wording in the privacy policy |
| Licences | Changes to MPL-2.0 files must be published. | An automatic licence check, no GPL or AGPL in the tree | Notices page in the app |

### 7.6 If the answer is still no

Every sensitive feature can be left out without breaking the rest. Only background location has no substitute.

| Refused | Ships instead | What users lose |
| --- | --- | --- |
| Background location, either store | Sharing with the app open, check-ins, escorts. Rework the disclosure and send it again. | Arrival alerts, trips and positions of closed phones |
| Location push, iPhone | Positions every 500 m, silent pushes | A fresh position from a phone at rest |
| Critical alerts, iPhone | AlarmKit alarm and a time-sensitive alert | A loud ring before the app gets to run |
| SafetyKit, iPhone | Our own crash detector | Apple’s own detection |
| Screen viewing, iPhone | Marked-up stills, and the app’s own screens | Live view of other apps |
| Control add-on, Play | Viewing, drawing and voice. Control stays in the direct build. | Remote taps |
| Notification access, Play | Share sheet; mirroring in the direct build | Mirrored notifications |
| Broad photo access, Play | Items and folders the owner selects | The whole library |
| App installs, Play | The file lands in Downloads | Installing with one tap |
| List of apps, Play | An app joins the mirror list when it first notifies | Sending an installed app |
| Full-screen alerts, Play | A loud notification; the owner can allow full screen in settings | Calls over the lock screen |
| Monitor mode, either store | Camera and sound only while someone holds each phone | A spare phone as a monitor |

1. **Change the app, not only the answer.** Reply in the same thread with the rule number, the changed screen and a new video.
2. **Never send the same package again unchanged.** Repeated refusals can cost the developer account.
3. **Release one sensitive feature at a time.** A refusal then has one cause.
4. **Keep a branch with the last approved permissions.** A security fix must never wait for a disputed feature.
5. **Appeal once, with facts,** to Apple’s App Review Board or through Play Console.
6. **Never detect a reviewer,** and never switch a feature on after approval. Both stores treat that as deception.
