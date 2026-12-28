"""Reference for circle/1 capability tokens: issue, prove, and the target's checks in order. Run it to test."""
import hashlib, hmac, os, re, sys, time
import cbor2, pycddl
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature, encode_dss_signature

SCOPES, EPOCH, MODE, HWSIG = -65537, -65538, -65539, -65537
raw = lambda k: k.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
cb = lambda o: cbor2.dumps(o, canonical=True)
ident = lambda kind, pk: hashlib.sha256(b"circle/1 " + kind + b"\0" + pk).digest()[:16]
PROT = cb({1: -19})
sig_input = lambda payload: cb(["Signature1", PROT, b"", payload])
_cddl = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "capability.cddl")).read()
OUTER = pycddl.Schema(_cddl)                                                   # a checker starts at the first rule
CLAIMS = pycddl.Schema(_cddl[_cddl.index("claims = {"):])

def issue(me, holder_pk, scopes, epoch, now, ttl, trusted=False, hw=None):
    my_id, payload = ident(b"device", raw(me)), None
    payload = cb({1: my_id, 2: ident(b"device", holder_pk), 3: my_id, 4: now + ttl, 5: now, 7: os.urandom(16),
                  8: {1: {1: 1, -1: 6, -2: holder_pk}}, SCOPES: scopes, EPOCH: epoch, MODE: int(trusted)})
    m, un = sig_input(payload), {}
    if hw:
        r, s = decode_dss_signature(hw.sign(m, ec.ECDSA(hashes.SHA256()))); un = {HWSIG: r.to_bytes(32, "big") + s.to_bytes(32, "big")}
    return cb(cbor2.CBORTag(18, [PROT, un, payload, me.sign(m)]))

def transcript(token, challenge, session_id, binding):
    return b"circle/1 open\0" + hashlib.sha256(token).digest() + challenge + session_id + binding

def prove(holder, token, challenge, session_id, binding):
    return holder.sign(transcript(token, challenge, session_id, binding))

def code_mac(code, token, challenge, session_id, binding):
    return hmac.digest(code.encode(), transcript(token, challenge, session_id, binding), "sha256")

class Refused(Exception): pass

class Target:
    """The phone being accessed. It issues every token and is the only judge."""
    TIER = {"loc.live": 0, "clip.push": 1, "file.read": 2, "vault.wipe": 2, "screen.view": 3, "annotate": 1, "cam.view": 3}
    def __init__(s, key, hw): s.key, s.hw, s.epoch, s.enabled, s.revoked, s.uses, s.open = key, hw, 1, set(), set(), {}, {}
    def challenge(s, session_id, now, code=None):
        c = os.urandom(32); s.open[session_id] = [c, now, code, 3]; return c
    def session_open(s, token, proof, mac, session_id, peer_pk, binding, wanted, now):
        def need(ok, why):
            if not ok: raise Refused(why)
        need(len(token) <= 4096, "too large")
        try: OUTER.validate_cbor(token); t = cbor2.loads(token); CLAIMS.validate_cbor(t.value[2])
        except (pycddl.ValidationError, cbor2.CBORDecodeError): raise Refused("format")
        need(t.value[0] == PROT, "algorithm"); need(cb(t) == token and cb(cbor2.loads(t.value[2])) == t.value[2], "not canonical")
        prot, un, payload, sig = t.value; c = cbor2.loads(payload); m = sig_input(payload)
        need(not set(un) - {HWSIG}, "format")                                             #   nothing unknown is tolerated
        try: s.key.public_key().verify(sig, m)                                            # 1 I signed it
        except InvalidSignature: raise Refused("signature")
        me = ident(b"device", raw(s.key)); need(c[1] == c[3] == me, "audience")           # 2 for this phone
        need(c[8][1][-2] == peer_pk and c[2] == ident(b"device", peer_pk), "holder")      # 3 held by the linked peer
        need(c[5] - 120 <= now < c[4], "expired")                                         # 4 in time
        need(c[EPOCH] == s.epoch and c[7] not in s.revoked, "revoked")                    # 5 still valid
        need(wanted and set(wanted) <= set(c[SCOPES]) and set(wanted) <= s.enabled, "scope")   # 6 inside the grant, switched on
        if c[MODE] == 1 and any(s.TIER[x] >= 2 for x in c[SCOPES]):                       # 7 sensitive standing grants: hardware
            need(HWSIG in un, "hardware signature")
            r, z = int.from_bytes(un[HWSIG][:32], "big"), int.from_bytes(un[HWSIG][32:], "big")
            try: s.hw.public_key().verify(encode_dss_signature(r, z), m, ec.ECDSA(hashes.SHA256()))
            except InvalidSignature: raise Refused("hardware signature")
        o = s.open.get(session_id); need(o and now - o[1] <= 120, "challenge")            # 8 fresh challenge
        try: Ed25519PublicKey.from_public_bytes(peer_pk).verify(proof, transcript(token, o[0], session_id, binding))
        except InvalidSignature: raise Refused("proof")                                   # 9 same key, session, channel
        if c[MODE] == 0:                                                                  # 10 the code read aloud
            need(c[7] not in s.uses, "used")
            if not (mac and o[2] and hmac.compare_digest(mac, code_mac(o[2], token, o[0], session_id, binding))):
                o[3] -= 1
                if o[3] == 0: del s.open[session_id]
                raise Refused("code")
            s.uses[c[7]] = session_id
        del s.open[session_id]                                                            # 11 challenge is spent
        return sorted(wanted)                                                             # 12 then audit, banner, tap

def safety_number(a_pk, a_id, b_pk, b_id):
    def half(pk, uid):
        h = b"\0\1" + pk + uid
        for _ in range(5200): h = hashlib.sha512(h + pk).digest()
        return " ".join(f"{int.from_bytes(h[i:i + 5], 'big') % 100000:05d}" for i in range(0, 30, 5))
    return "  ".join(sorted([half(a_pk, a_id), half(b_pk, b_id)]))

if __name__ == "__main__":
    n = 0
    def ok(name, cond, note=""):
        global n
        print(("ok   " if cond else "FAIL ") + name, note); n += bool(cond)
        if not cond: sys.exit(1)
    now = 1_798_500_000
    target_key, helper, thief = (Ed25519PrivateKey.generate() for _ in range(3)); hw, hw2 = (ec.generate_private_key(ec.SECP256R1()) for _ in range(2))
    T = Target(target_key, hw); T.enabled = {"screen.view", "annotate", "file.read"}
    fp = lambda a, b: hashlib.sha256(b"circle/1 dtls\0" + a + b).digest()
    link, other = fp(b"T" * 32, b"H" * 32), fp(b"T" * 32, b"X" * 32)
    def attempt(token=None, key=helper, peer=helper, code="493027", say="493027", wanted=("screen.view", "annotate"), when=now + 5, bind=link, seen=link, chal=None, sid=None):
        sid = sid or os.urandom(16); real = T.challenge(sid, now, code)
        tk = token or issue(target_key, raw(helper), {"screen.view": {4: 30}, "annotate": {}}, T.epoch, now, 600)
        ch = chal or real
        return T.session_open(tk, prove(key, tk, ch, sid, bind), code_mac(say, tk, ch, sid, bind), sid, raw(peer), seen, wanted, when)
    def refuse(name, why, **kw):
        try: attempt(**kw); ok(name, False, "accepted!")
        except Refused as e: ok(name, str(e) == why, f"({e})")
    once = issue(target_key, raw(helper), {"screen.view": {4: 30}, "annotate": {}}, 1, now, 600)
    ok("one-time grant opens a session", attempt(token=once) == ["annotate", "screen.view"], f"token {len(once)} bytes")
    refuse("the same one-time grant again", "used", token=once)
    refuse("stolen token, thief's own link", "holder", key=thief, peer=thief)
    refuse("right peer, proof from another key", "proof", key=thief)
    refuse("proof bound to another channel (relay in the middle)", "proof", bind=other)
    refuse("proof for an older challenge", "proof", chal=os.urandom(32))
    refuse("after expiry", "expired", when=now + 601)
    refuse("scope that was not granted", "scope", wanted=("screen.view", "file.read"))
    refuse("wrong code", "code", say="000000")
    sid = os.urandom(16); T.challenge(sid, now, "493027"); tk = issue(target_key, raw(helper), {"screen.view": {}}, 1, now, 600); res = []
    for g in ("111111", "222222", "333333", "493027"):
        c = T.open.get(sid, [bytes(32)])[0]
        try: T.session_open(tk, prove(helper, tk, c, sid, link), code_mac(g, tk, c, sid, link), sid, raw(helper), link, ("screen.view",), now + 5); res.append("open")
        except Refused as e: res.append(str(e))
    ok("three wrong codes burn the request, even for the right code", res == ["code"] * 3 + ["challenge"], str(res))
    forged = issue(thief, raw(thief), {"screen.view": {}}, 1, now, 600)
    refuse("token signed by someone else", "signature", token=forged, key=thief, peer=thief)
    bad = bytearray(once); bad[bad.index(b"annotate")] ^= 1
    refuse("one changed bit", "signature", token=bytes(bad))
    T.enabled.discard("screen.view"); refuse("owner switched the feature off", "scope"); T.enabled.add("screen.view")
    std = issue(target_key, raw(helper), {"file.read": {1: [b"DCIM"], 2: True, 3: 2_000_000_000}}, 1, now, 90 * 86400, trusted=True, hw=hw)
    ok("trusted grant opens without a code", attempt(token=std, wanted=("file.read",), say="") == ["file.read"], f"token {len(std)} bytes")
    ok("and works again", attempt(token=std, wanted=("file.read",), say="") == ["file.read"])
    nohw = issue(target_key, raw(helper), {"file.read": {}}, 1, now, 90 * 86400, trusted=True)
    refuse("trusted sensitive grant minted without the hardware key", "hardware signature", token=nohw, wanted=("file.read",))
    fakehw = issue(target_key, raw(helper), {"file.read": {}}, 1, now, 90 * 86400, trusted=True, hw=hw2)
    refuse("or with another hardware key", "hardware signature", token=fakehw, wanted=("file.read",))
    T.epoch = 2; refuse("revoke-all makes every older token worthless", "revoked", token=std, wanted=("file.read",))
    extra = cbor2.loads(once); junk = cb(cbor2.CBORTag(18, [extra.value[0], {99: 1}, extra.value[2], extra.value[3]]))
    refuse("unknown header fields", "format", token=junk)
    a, b = Ed25519PrivateKey.from_private_bytes(b"\1" * 32), Ed25519PrivateKey.from_private_bytes(b"\2" * 32)
    A, B = (raw(a), ident(b"user", raw(a))), (raw(b), ident(b"user", raw(b)))
    t = time.time(); sn = safety_number(*A, *B); dt = time.time() - t
    ok("safety number is the same from both sides, 60 digits", sn == safety_number(*B, *A) and len(re.sub(r"\D", "", sn)) == 60, f"\n       {sn}   {dt * 1000:.0f} ms")
    print(f"\n{n} checks passed")
    if "-v" in sys.argv: print("once   ", once.hex()); print("trusted", std.hex())
