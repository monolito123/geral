"""Exercises schema.sql under real SQLCipher. Run: python test_schema.py"""
import hashlib, json, os, random, struct, sys, tempfile, time
import sqlcipher3 as sq

HERE = os.path.dirname(os.path.abspath(__file__))
DDL = open(os.path.join(HERE, "schema.sql")).read()
KEY = os.urandom(32).hex()
DAY = 86_400_000
NOW = 1_798_500_000_000            # fixed clock, 2026-12-28
rid = lambda: os.urandom(16)
passed = 0

def ok(name, cond=True, note=""):
    global passed
    if not cond:
        print("FAIL", name, note); sys.exit(1)
    passed += 1
    print("ok  ", name, note)

def refuses(name, fn, text=""):
    try:
        fn()
    except (sq.IntegrityError, sq.OperationalError, sq.DatabaseError) as e:
        ok(name, text in str(e), f"-> {e}")
        return
    print("FAIL", name, "was accepted"); sys.exit(1)

def open_db(path, key=KEY, header=0, salt=None, new=False, recursive=True):
    c = sq.connect(path, isolation_level=None)
    c.execute(f"PRAGMA key = \"x'{key}{salt or ''}'\"")
    if header:
        c.execute(f"PRAGMA cipher_plaintext_header_size = {header}")
    if new:
        c.execute("PRAGMA auto_vacuum = INCREMENTAL")
    c.execute("PRAGMA journal_mode = WAL")
    c.execute("PRAGMA synchronous = NORMAL")
    c.execute("PRAGMA foreign_keys = ON")
    c.execute(f"PRAGMA recursive_triggers = {'ON' if recursive else 'OFF'}")
    c.execute("PRAGMA secure_delete = ON")
    c.execute("PRAGMA temp_store = MEMORY")
    c.execute("PRAGMA trusted_schema = OFF")
    if new:
        c.executescript(DDL)
    return c

tmp = tempfile.mkdtemp()
path = os.path.join(tmp, "vault.db")
db = open_db(path, new=True)
x = db.execute

# ---------------------------------------------------------------- 1. encryption at rest
x("PRAGMA wal_checkpoint(TRUNCATE)")
head = open(path, "rb").read(16)
ok("file header is ciphertext", b"SQLite format" not in head, head.hex())
def wrong():
    c = sq.connect(path); c.execute(f"PRAGMA key = \"x'{os.urandom(32).hex()}'\""); c.execute("SELECT count(*) FROM circle")
refuses("wrong key cannot open the file", wrong)
p2 = os.path.join(tmp, "group.db"); salt = os.urandom(16).hex()
g = open_db(p2, header=32, salt=salt, new=True); g.execute("PRAGMA wal_checkpoint(TRUNCATE)"); g.close()
ok("iOS app-group mode shows a plain SQLite header", open(p2, "rb").read(15) == b"SQLite format 3")
g = open_db(p2, header=32, salt=salt); ok("and reopens with key + stored salt", g.execute("SELECT count(*) FROM scope_def").fetchone()[0] == 25); g.close()
ok("page MACs verify", x("PRAGMA cipher_integrity_check").fetchall() == [])
ok("integrity_check", x("PRAGMA integrity_check").fetchone()[0] == "ok")

# ---------------------------------------------------------------- 2. fixtures
me, peer, user, circle = rid(), rid(), rid(), rid()
x("INSERT INTO self_device VALUES (1,?,?,?,NULL,?,?,?,?,?,?,1,?)",
  (user, me, os.urandom(32), os.urandom(32), b"box", b"olm", os.urandom(65), "circle.hw", "strongbox", NOW))
x("INSERT INTO circle VALUES (?,?,?,?,?,?,?,NULL)", (circle, "Home", "admin", 1, os.urandom(32), os.urandom(32), NOW))
x("INSERT INTO peer_device(device_id,user_id,label,platform,sign_pk,dh_pk,hw_pk,cert) VALUES (?,?,?,?,?,?,?,?)",
  (peer, rid(), "Tablet", "android", os.urandom(32), os.urandom(32), os.urandom(65), b"cert"))

# ---------------------------------------------------------------- 3. audit log
def canon(prev, seq, at, actor, sess, action, detail):
    out = prev
    for f in (struct.pack(">q", seq), struct.pack(">q", at), actor or b"", sess or b"", action.encode(), detail.encode()):
        out += struct.pack(">I", len(f)) + f
    return hashlib.sha256(out).digest()

def log(c, action, detail, actor=None, sess=None, at=NOW):
    row = c.execute("SELECT seq, hash FROM audit_log ORDER BY seq DESC LIMIT 1").fetchone() or (0, bytes(32))
    seq, prev, d = row[0] + 1, row[1], json.dumps(detail, sort_keys=True, separators=(",", ":"))
    c.execute("INSERT INTO audit_log VALUES (?,?,?,?,?,?,?,?)",
              (seq, at, actor, sess, action, d, prev, canon(prev, seq, at, actor, sess, action, d)))

def verify(c, anchor=None):
    prev, n = bytes(32), 0
    for seq, at, actor, sess, action, d, p, h in c.execute("SELECT * FROM audit_log ORDER BY seq"):
        n += 1
        if seq != n or p != prev or h != canon(prev, seq, at, actor, sess, action, d):
            return f"broken at {n}"
        if anchor and anchor[0] == n and anchor[1] != h:
            return f"does not match the peer's signed head at {n}"
        prev = h
    if anchor and n < anchor[0]:
        return f"truncated: {n} rows, peer holds head {anchor[0]}"
    return "intact"

for i in range(200):
    log(db, "file.read", {"name": f"IMG_{i}.jpg", "bytes": 1000 + i}, actor=peer, sess=b"s" * 16, at=NOW + i)
ok("chain verifies", verify(db) == "intact")
seq, h = x("SELECT seq, hash FROM audit_log ORDER BY seq DESC LIMIT 1").fetchone()
refuses("UPDATE refused", lambda: x("UPDATE audit_log SET detail='{}' WHERE seq=5"), "append-only")
refuses("DELETE refused", lambda: x("DELETE FROM audit_log WHERE seq=5"), "append-only")
refuses("gap refused", lambda: x("INSERT INTO audit_log VALUES (?,?,NULL,NULL,'x','{}',?,?)", (seq + 2, NOW, h, bytes(32))), "gap")
refuses("missing seq refused", lambda: x("INSERT INTO audit_log(at,action,detail,prev_hash,hash) VALUES (?,'x','{}',?,?)", (NOW, h, bytes(32))), "gap")
refuses("wrong prev_hash refused", lambda: x("INSERT INTO audit_log VALUES (?,?,NULL,NULL,'x','{}',?,?)", (seq + 1, NOW, bytes(32), bytes(32))), "broken chain")
for rec in (True, False):
    c = open_db(path, recursive=rec)
    refuses(f"INSERT OR REPLACE refused (recursive_triggers={'on' if rec else 'off'})",
            lambda: c.execute("INSERT OR REPLACE INTO audit_log VALUES (5,?,NULL,NULL,'x','{}',?,?)", (NOW, bytes(32), bytes(32))), "gap")
    c.close()
# An attacker who holds the key can drop triggers and rebuild the chain. Only the peer-held head catches it.
anchor = (seq, h)
import shutil
x("PRAGMA wal_checkpoint(TRUNCATE)"); evil = os.path.join(tmp, "evil.db"); shutil.copy(path, evil)
e = open_db(evil)
rows = e.execute("SELECT * FROM audit_log ORDER BY seq").fetchall()
for t in ("audit_no_delete", "audit_no_update"): e.execute(f"DROP TRIGGER {t}")
e.execute("DELETE FROM audit_log")
for r in rows[:4] + rows[5:]:
    log(e, r[4], json.loads(r[5]), r[2], r[3], r[1])
ok("rebuilt chain looks intact on its own", verify(e) == "intact")
ok("peer-held signed head exposes it", verify(e, anchor) != "intact", "-> " + verify(e, anchor)); e.close()

# ---------------------------------------------------------------- 4. permissions
ok("sensitive scopes ship disabled", x("SELECT count(*) FROM scope_def WHERE tier >= 2 AND enabled = 1").fetchone()[0] == 0)
refuses("sensitive scope needs a dated opt-in", lambda: x("UPDATE scope_def SET enabled=1 WHERE scope='screen.view'"), "CHECK")
refuses("tier 3 can never skip the tap", lambda: x("UPDATE scope_def SET tap_to_start=0 WHERE scope='cam.view'"), "CHECK")
def grant(scope, mode="once", ttl=600_000, uses=1, epoch=1):
    gid = rid()
    x("BEGIN")
    try:
        x("INSERT INTO capability_grant VALUES (?,?,?,?,?,?,?,?,?,?,?,NULL)", (gid, me, peer, me, mode, b"cose", NOW, NOW + ttl, epoch, uses, NOW))
        x("INSERT INTO capability_scope VALUES (?,?,NULL)", (gid, scope)); x("COMMIT")
    except Exception:
        x("ROLLBACK"); raise
    return gid
live = lambda gid, now=NOW + 1: x("SELECT count(*) FROM capability_live WHERE grant_id=? AND ? BETWEEN not_before AND expires_at", (gid, now)).fetchone()[0]
gid = grant("screen.view")
ok("grant for a disabled scope is dead", live(gid) == 0)
x("UPDATE scope_def SET enabled=1, enabled_at=? WHERE scope='screen.view'", (NOW,))
ok("grant is live once the owner enables the scope", live(gid) == 1)
ok("grant dies at expiry", live(gid, NOW + 600_001) == 0)
n = rid()
x("INSERT INTO capability_use VALUES (?,?,?,?)", (n, gid, rid(), NOW))
ok("one-time grant is spent after one use", live(gid) == 0)
refuses("second use refused", lambda: x("INSERT INTO capability_use VALUES (?,?,?,?)", (rid(), gid, rid(), NOW)), "used up")
gid = grant("screen.view", uses=3)
refuses("replayed nonce refused", lambda: x("INSERT INTO capability_use VALUES (?,?,?,?)", (n, gid, rid(), NOW)), "UNIQUE")
ok("and the refused replay costs no use", x("SELECT uses_left FROM capability_grant WHERE grant_id=?", (gid,)).fetchone()[0] == 3)
refuses("one-time grant cannot last over an hour", lambda: grant("screen.view", ttl=3_600_001), "CHECK")
refuses("trusted grant cannot outlive the scope limit", lambda: grant("screen.view", mode="trusted", ttl=91 * DAY, uses=None), "outlives")
t1 = grant("screen.view", mode="trusted", ttl=30 * DAY, uses=None)
ok("trusted grant live", live(t1) == 1)
x("UPDATE self_device SET revoke_epoch = revoke_epoch + 1")
ok("KILL ALL (epoch bump) voids every grant at once", live(t1) == 0 and live(gid) == 0)
t2 = grant("screen.view", mode="trusted", ttl=30 * DAY, uses=None, epoch=2)
x("UPDATE peer_device SET revoked_at=? WHERE device_id=?", (NOW, peer)); ok("revoked peer loses its grants", live(t2) == 0)
x("UPDATE peer_device SET revoked_at=NULL WHERE device_id=?", (peer,))

# ---------------------------------------------------------------- 5. queues
def queue(kind, prio, merge=None, body=b"p"):
    m = rid()
    x("""INSERT INTO outbox(msg_id,to_dev,kind,prio,body,merge_key,next_try_at,expires_at,created_at) VALUES (?,?,?,?,?,?,?,?,?)
         ON CONFLICT(coalesce(to_dev, to_circle), merge_key) WHERE merge_key IS NOT NULL AND state='queued' AND frame IS NULL
         DO UPDATE SET body=excluded.body, created_at=excluded.created_at""", (m, peer, kind, prio, body, merge, NOW, NOW + DAY, NOW))
    return m
for i in range(50): queue(20, 2, "last-pos", b"pos%d" % i)
queue(60, 0); queue(30, 3)
ok("50 unsent positions collapse into the newest", x("SELECT count(*), max(body) FROM outbox WHERE merge_key='last-pos'").fetchone() == (1, b"pos49"))
ok("SOS leaves first", [r[0] for r in x("SELECT prio FROM outbox WHERE state='queued' ORDER BY prio, next_try_at")] == [0, 2, 3])
x("UPDATE outbox SET frame=x'c0', body=NULL WHERE merge_key='last-pos'"); queue(20, 2, "last-pos")
ok("a sealed frame is never overwritten", x("SELECT count(*) FROM outbox WHERE merge_key='last-pos'").fetchone()[0] == 2)
refuses("row cannot hold plaintext and ciphertext", lambda: x("UPDATE outbox SET body=x'00' WHERE frame IS NOT NULL"), "CHECK")
plan = " | ".join(r[3] for r in x("EXPLAIN QUERY PLAN SELECT msg_id FROM outbox WHERE state='queued' AND next_try_at<=? ORDER BY prio, next_try_at LIMIT 20", (NOW,)))
ok("due query uses its index, no sort", "outbox_due" in plan and "TEMP B-TREE" not in plan, "-> " + plan)

# ---------------------------------------------------------------- 6. other rules
refuses("credential on the clipboard for over a minute", lambda: x("INSERT INTO clip_item VALUES (?,?,'secret','pw',?,?)", (rid(), peer, NOW, NOW + 60_001)), "CHECK")
x("INSERT INTO notif_rule VALUES ('com.bank','never',1,?)", (NOW,))
refuses("protected package cannot be unblocked", lambda: x("UPDATE notif_rule SET mode='mirror' WHERE package='com.bank'"), "protected list")
refuses("nor deleted", lambda: x("DELETE FROM notif_rule WHERE package='com.bank'"), "protected list")
refuses("nor replaced", lambda: x("INSERT OR REPLACE INTO notif_rule VALUES ('com.bank','mirror',0,?)", (NOW,)), "protected list")
refuses("retention other than 7, 30 or 90 days", lambda: x("UPDATE retention SET keep_days=365 WHERE data_class='location'"), "CHECK")
s1 = rid(); x("INSERT INTO sos_incident(sos_id,device_id,cause,opened_at) VALUES (?,?,'hold',?)", (s1, me, NOW))
refuses("second open SOS from the same phone", lambda: x("INSERT INTO sos_incident(sos_id,device_id,cause,opened_at) VALUES (?,?,'hold',?)", (rid(), me, NOW)), "UNIQUE")

# ---------------------------------------------------------------- 7. media search
x("INSERT INTO media_root VALUES (1,?,'photo','external','Camera',NULL)", (peer,))
x("BEGIN")
words = ["Férias", "praia", "Anna", "recibo", "IMG", "video", "escola", "passaporte"]
random.seed(1)
x_many = [(1, str(i), f"{random.choice(words)}_{i}.jpg", random.choice(["DCIM/Camera", "Download", "WhatsApp"]), "image/jpeg", random.randint(10**5, 10**7), NOW - i * 60_000, NOW - i * 60_000) for i in range(50_000)]
db.executemany("INSERT INTO media_item(root_id,os_id,name,folder,mime,bytes,taken_at,modified_at) VALUES (?,?,?,?,?,?,?,?)", x_many); x("COMMIT")
t = time.perf_counter(); n = len(x("SELECT rowid FROM media_fts WHERE media_fts MATCH 'ferias*' LIMIT 200").fetchall()); dt = (time.perf_counter() - t) * 1000
ok("accent-free search over 50,000 files", n == 200, f"{dt:.1f} ms")
x("UPDATE media_item SET name='renomeado.jpg' WHERE os_id='7'"); ok("search follows a rename", len(x("SELECT 1 FROM media_fts WHERE media_fts MATCH 'renomeado'").fetchall()) == 1)
plan = " | ".join(r[3] for r in x("EXPLAIN QUERY PLAN SELECT * FROM media_item WHERE root_id=1 ORDER BY coalesce(taken_at, modified_at) DESC LIMIT 60"))
ok("newest-first page uses its index", "media_item_recent" in plan and "TEMP B-TREE" not in plan)

# ---------------------------------------------------------------- 8. ninety days of history for five phones
devs = [me] + [rid() for _ in range(4)]
x("PRAGMA wal_checkpoint(TRUNCATE)"); before = os.path.getsize(path)
rows, per_day = [], 700
for d in devs:
    lat, lon = -235_500_000, -466_300_000
    for i in range(90 * per_day):
        lat += random.randint(-900, 900); lon += random.randint(-900, 900)
        ts = NOW - 90 * DAY + i * (DAY // per_day)
        rows.append((d, i, ts, lat, lon, random.randint(30, 400), None, random.randint(0, 3000), random.randint(0, 35999), random.randint(1, 5), 17, 80, None, ts + 90 * DAY))
t = time.perf_counter(); x("BEGIN"); db.executemany("INSERT INTO location_point VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)", rows); x("COMMIT")
ins = time.perf_counter() - t; x("PRAGMA wal_checkpoint(TRUNCATE)"); size = os.path.getsize(path) - before
print(f"      {len(rows):,} points, {size/1e6:.1f} MB, {size/len(rows):.0f} bytes each, {len(rows)/ins:,.0f} inserts/s")
t = time.perf_counter(); n = len(x("SELECT t,lat_e7,lon_e7,activity FROM location_point WHERE device_id=? AND t BETWEEN ? AND ? ORDER BY t", (devs[2], NOW - 30 * DAY, NOW - 29 * DAY)).fetchall()); dt = (time.perf_counter() - t) * 1000
ok("one day of one person's timeline", 690 <= n <= 710, f"{n} points in {dt:.1f} ms")
plan = " | ".join(r[3] for r in x("EXPLAIN QUERY PLAN SELECT t FROM location_point WHERE device_id=? AND t BETWEEN 1 AND 2 ORDER BY t", (me,)))
ok("timeline query uses its index", "location_time" in plan and "TEMP B-TREE" not in plan)
t = time.perf_counter(); gone = 0; batches = 0
while True:
    c = x("DELETE FROM location_point WHERE (device_id, seq) IN (SELECT device_id, seq FROM location_point WHERE purge_at < ? LIMIT 5000)", (NOW + 7 * DAY,))
    if c.rowcount <= 0: break
    gone += c.rowcount; batches += 1
dt = time.perf_counter() - t
left = x("SELECT count(*) FROM location_point WHERE purge_at < ?", (NOW + 7 * DAY,)).fetchone()[0]
due = sum(1 for r in rows if r[13] < NOW + 7 * DAY)
ok("pruning one week in 5,000-row batches", left == 0 and gone == due, f"{gone:,} rows, {batches} batches, {dt*1000:.0f} ms")
x("PRAGMA incremental_vacuum"); ok("foreign keys clean", x("PRAGMA foreign_key_check").fetchall() == [])
x("PRAGMA wal_checkpoint(TRUNCATE)"); a = x("PRAGMA page_count").fetchone()[0] - x("PRAGMA freelist_count").fetchone()[0]
x("BEGIN")
for i in range(20_000): log(db, "file.read", {"name": f"IMG_{i}.jpg", "bytes": i}, actor=peer, sess=b"s" * 16)
x("COMMIT"); b = x("PRAGMA page_count").fetchone()[0] - x("PRAGMA freelist_count").fetchone()[0]
t = time.perf_counter(); v = verify(db); dt = (time.perf_counter() - t) * 1000
ok("20,200-entry audit chain verifies", v == "intact", f"{(b-a)*4096/20000:.0f} bytes per entry, {dt:.0f} ms in Python")
print(f"\n{passed} checks passed on SQLCipher {x('PRAGMA cipher_version').fetchone()[0]}, SQLite {x('SELECT sqlite_version()').fetchone()[0]}")
