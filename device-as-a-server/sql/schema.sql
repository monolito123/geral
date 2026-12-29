-- circle/1 local database, schema version 1.
-- Ids are 16-byte BLOBs. Times are Unix milliseconds. Coordinates are degrees x 1e7.

------------------------------------------------------------------ A. Identity and circle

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

CREATE TABLE epoch_secret (                                      -- every secret received for an epoch
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  entry_hash    BLOB    NOT NULL CHECK (length(entry_hash) = 32),-- the log entry that opened the epoch
  issuer_dev    BLOB    NOT NULL,                                -- the entry's author wins, then the lowest id
  secret        BLOB    NOT NULL CHECK (length(secret) = 32),
  received_at   INTEGER NOT NULL,
  PRIMARY KEY (circle_id, entry_hash, issuer_dev)
) STRICT, WITHOUT ROWID;

CREATE TABLE invite (                                            -- open invitations of this phone
  secret        BLOB    PRIMARY KEY CHECK (length(secret) = 32),
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  role          TEXT    NOT NULL CHECK (role IN ('admin','member','minor')),
  in_person     INTEGER NOT NULL,
  own_phone     INTEGER NOT NULL DEFAULT 0,                      -- for a further phone of the inviter
  expires_at    INTEGER NOT NULL,
  used_by       BLOB                                             -- the device that joined; NULL = still open
) STRICT, WITHOUT ROWID;

CREATE TABLE member (
  circle_id     BLOB    NOT NULL REFERENCES circle ON DELETE CASCADE,
  user_id       BLOB    NOT NULL CHECK (length(user_id) = 16),
  user_pk       BLOB    NOT NULL CHECK (length(user_pk) = 32),
  display_name  TEXT    NOT NULL,
  role          TEXT    NOT NULL CHECK (role IN ('admin','member','minor')),
  verified_at   INTEGER,                                         -- safety number compared in person
  sharing       TEXT    NOT NULL DEFAULT 'precise' CHECK (sharing IN ('precise','city','paused')),
  sharing_until INTEGER,
  bot_where     INTEGER NOT NULL DEFAULT 0 CHECK (bot_where IN (0,1)),  -- the Telegram bot may show the position
  blocked_at    INTEGER,                                         -- by the owner of this phone
  removed_at    INTEGER,
  PRIMARY KEY (circle_id, user_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE quiet_time (                                        -- when a person saw no exact position:
  user_id       BLOB    NOT NULL CHECK (length(user_id) = 16),   -- history of these hours never reaches them
  from_at       INTEGER NOT NULL,
  to_at         INTEGER,                                         -- NULL = still running
  PRIMARY KEY (user_id, from_at)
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
  kind          TEXT    NOT NULL CHECK (kind IN ('lan','relay','inbox_pk','push_handle',
                                               'one_time_key','fallback_key','ratchet_pk')),
  value         BLOB    NOT NULL,
  endpoint      INTEGER NOT NULL DEFAULT 0 CHECK (endpoint IN (0,1,2)),  -- app, location ext, notif ext
  prio          INTEGER NOT NULL DEFAULT 0,
  valid_until   INTEGER,
  last_ok_at    INTEGER,
  PRIMARY KEY (device_id, kind, value)
) STRICT, WITHOUT ROWID;

------------------------------------------------------------------ B. Session keys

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

CREATE TABLE relay_key (                                         -- own secp256k1 keys, renewed weekly
  pk            BLOB    PRIMARY KEY CHECK (length(pk) = 32),
  use           TEXT    NOT NULL CHECK (use IN ('inbox','seal')),
  sk            BLOB    NOT NULL CHECK (length(sk) = 32),
  created_at    INTEGER NOT NULL,
  retired_at    INTEGER                                          -- read until the last mail to it has expired
) STRICT, WITHOUT ROWID;
CREATE UNIQUE INDEX relay_key_live ON relay_key(use) WHERE retired_at IS NULL;

------------------------------------------------------------------ C. Permissions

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

CREATE TABLE held_token (                                        -- what others allow this phone to do
  grant_id      BLOB    PRIMARY KEY CHECK (length(grant_id) = 16),
  issuer_dev    BLOB    NOT NULL REFERENCES peer_device ON DELETE CASCADE,
  token         BLOB    NOT NULL,
  expires_at    INTEGER NOT NULL
) STRICT, WITHOUT ROWID;

------------------------------------------------------------------ D. Location, trips, places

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

------------------------------------------------------------------ E. Device health, driving, emergencies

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

CREATE TABLE sos_clip (                                          -- the sound around an SOS, in pieces
  sos_id        BLOB    NOT NULL REFERENCES sos_incident ON DELETE CASCADE,
  idx           INTEGER NOT NULL,
  total         INTEGER NOT NULL,
  data          BLOB    NOT NULL CHECK (length(data) <= 4096),
  PRIMARY KEY (sos_id, idx)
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
  CHECK ((dest_lat_e7 IS NULL) = (dest_lon_e7 IS NULL))          -- no destination: only a tap ends it
) STRICT, WITHOUT ROWID;
CREATE INDEX escort_due ON escort(due_at) WHERE state IN ('running','extended','overdue');

CREATE TABLE ice_card (                                          -- medical and emergency card
  user_id       BLOB    PRIMARY KEY CHECK (length(user_id) = 16),
  version       INTEGER NOT NULL,
  body          BLOB    NOT NULL,                                -- protobuf IceCard
  sig           BLOB    NOT NULL CHECK (length(sig) = 64),
  updated_at    INTEGER NOT NULL
) STRICT, WITHOUT ROWID;

------------------------------------------------------------------ F. Files, media, transfers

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
  error         TEXT,
  group_id      BLOB    CHECK (group_id IS NULL OR length(group_id) = 16),  -- files that were sent together
  folder        TEXT    NOT NULL DEFAULT '',                     -- place inside the destination, without '..'
  group_files   INTEGER NOT NULL DEFAULT 1,
  asked         INTEGER NOT NULL DEFAULT 0                       -- 1 = made by the other side, with a permission
) STRICT, WITHOUT ROWID;

CREATE TABLE transfer_block (                                    -- expected hash of each block
  transfer_id   BLOB    NOT NULL REFERENCES transfer ON DELETE CASCADE,
  idx           INTEGER NOT NULL,
  sha256        BLOB    NOT NULL CHECK (length(sha256) = 32),
  PRIMARY KEY (transfer_id, idx)
) STRICT, WITHOUT ROWID;

------------------------------------------------------------------ G. Messaging queues and sync

CREATE TABLE outbox (
  msg_id        BLOB    PRIMARY KEY CHECK (length(msg_id) = 16), -- UUIDv7, also the dedupe key
  to_dev        BLOB    REFERENCES peer_device ON DELETE CASCADE,
  to_circle     BLOB    REFERENCES circle ON DELETE CASCADE,
  kind          INTEGER NOT NULL,                                -- field number in Envelope.body
  prio          INTEGER NOT NULL CHECK (prio BETWEEN 0 AND 3),   -- 0 SOS, 1 control, 2 normal, 3 bulk
  body          BLOB,                                            -- plaintext until first send
  frame         BLOB,                                            -- ciphertext, resent byte for byte
  merge_key     TEXT,                                            -- newest unsent message wins
  wake          INTEGER NOT NULL DEFAULT 0 CHECK (wake BETWEEN 0 AND 5),  -- push class if the phone sleeps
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

CREATE TABLE carried_frame (                                     -- sealed messages of others, carried over BLE
  frame_hash    BLOB    PRIMARY KEY CHECK (length(frame_hash) = 32),
  to_dev        BLOB    NOT NULL,
  frame         BLOB    NOT NULL CHECK (length(frame) <= 4096),
  hops          INTEGER NOT NULL CHECK (hops BETWEEN 0 AND 3),
  expires_at    INTEGER NOT NULL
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

------------------------------------------------------------------ H. Clipboard, notifications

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

------------------------------------------------------------------ I. Remote sessions and the audit log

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

------------------------------------------------------------------ J. Retention

CREATE TABLE retention (
  data_class    TEXT    PRIMARY KEY CHECK (data_class IN ('location','alerts','clipboard','previews')),
  keep_days     INTEGER NOT NULL,
  CHECK (data_class <> 'location' OR keep_days IN (7, 30, 90))
) STRICT, WITHOUT ROWID;
INSERT INTO retention VALUES ('location', 30), ('alerts', 30), ('clipboard', 1), ('previews', 30);

CREATE TABLE setting (                                           -- small choices of the owner, as JSON
  key           TEXT    PRIMARY KEY,
  value         TEXT    NOT NULL CHECK (json_valid(value))
) STRICT, WITHOUT ROWID;

PRAGMA user_version = 1;
