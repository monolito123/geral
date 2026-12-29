"""Writes tokens, proofs and safety numbers made by the Python reference. The Rust core must read them byte for byte.
Run: python token/make_vectors.py > core/vectors/token.json"""
import hashlib, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import token_ref as t
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization

seq = iter(range(1, 200))
t.os = type("fixed", (), {"urandom": staticmethod(lambda n: bytes([next(seq)]) * n), "path": os.path})   # repeatable ids
target, helper = Ed25519PrivateKey.from_private_bytes(b"\x11" * 32), Ed25519PrivateKey.from_private_bytes(b"\x22" * 32)
hw = ec.derive_private_key(0x3333, ec.SECP256R1())
now, sid, chal = 1_798_500_000, b"\x44" * 16, b"\x55" * 32
bind = hashlib.sha256(b"circle/1 dtls\0" + b"T" * 32 + b"H" * 32).digest()
once = t.issue(target, t.raw(helper), {"screen.view": {4: 30}, "annotate": {}}, 1, now, 600)
std = t.issue(target, t.raw(helper), {"file.read": {1: [b"DCIM"], 2: True, 3: 2_000_000_000}}, 1, now, 90 * 86400, trusted=True, hw=hw)
a, b = t.raw(target), t.raw(helper)
json.dump({
    "target_sk": "11" * 32, "helper_sk": "22" * 32, "now_s": now, "session_id": sid.hex(), "challenge": chal.hex(), "binding": bind.hex(),
    "hw_pk": hw.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint).hex(),
    "once": once.hex(), "trusted": std.hex(),
    "proof": t.prove(helper, once, chal, sid, bind).hex(), "code": "493027", "code_mac": t.code_mac("493027", once, chal, sid, bind).hex(),
    "safety_number": t.safety_number(a, t.ident(b"user", a), b, t.ident(b"user", b)),
}, sys.stdout, indent=1)
print()
