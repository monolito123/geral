"""Runs the core/platform boundary for real, with Python standing in for Kotlin and Swift."""
import asyncio, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "out", "python"))
import circle_api as c

class Phone(c.Platform):
    def __init__(self, decision=c.Decision.ALLOW, unlocked=True, finger=True):
        self.log, self.decision, self.unlocked, self.finger = [], decision, unlocked, finger
    def unwrap_key(self, wrapped):
        if not self.unlocked: raise c.PlatformError.Locked()
        self.log.append("unwrap"); return bytes(32)
    async def co_sign(self, reason, message):
        await asyncio.sleep(0)
        if not self.finger: raise c.PlatformError.Cancelled()
        self.log.append(f"biometric:{reason}"); return bytes(64)
    async def ask_owner(self, request):
        await asyncio.sleep(0); self.log.append(f"ask:{request.peer_name}"); return self.decision
    def show_banner(self, banner): self.log.append(f"banner:{banner.peer_name if banner else None}")
    def set_tracking(self, mode): self.log.append(f"tracking:{mode.name}")
    def wake_me_at(self, at_ms): self.log.append(f"wake:{at_ms}")
    async def open_file(self, handle): return os.open(handle.decode(), os.O_RDONLY)

n = 0
def ok(name, cond):
    global n; assert cond, name; n += 1; print("ok  ", name)

async def main():
    req = c.ConsentRequest(peer_name="Ana", verified=True, scopes=["screen.view"], reason="help", minutes=10)
    p = Phone(); core = await c.Core.open("/data", b"wrapped", p)
    ok("core opens with the key the phone unwrapped", p.log == ["unwrap"])
    ok("tap, then biometrics, then banner, then live", await core.accept_session(req) and p.log[1:] == ["ask:Ana", "biometric:Allow Ana", "banner:Ana"])
    core.on_fix(c.Fix(t_ms=1, lat_e7=0, lon_e7=0, acc_dm=50, speed_cms=1500))
    ok("the core decides the tracking mode", p.log[-1] == "tracking:DRIVING")
    ok("STOP ALL ends the session and removes the banner", core.stop_all() == 1 and p.log[-1] == "banner:None")
    d = Phone(decision=c.Decision.DENY); core2 = await c.Core.open("/data", b"wrapped", d)
    ok("a refusal shows no banner and asks for no fingerprint", not await core2.accept_session(req) and d.log == ["unwrap", "ask:Ana"])
    f = Phone(finger=False); core3 = await c.Core.open("/data", b"wrapped", f)
    try: await core3.accept_session(req); ok("cancelled fingerprint", False)
    except c.CoreError.NotAllowed as e: ok("a cancelled fingerprint stops the session", e.scope == "screen.view" and not any(x.startswith("banner") for x in f.log))
    try: await c.Core.open("/data", b"wrapped", Phone(unlocked=False)); ok("locked", False)
    except c.CoreError.Locked: ok("before first unlock the core reports Locked", True)
    r = await core.on_push(b"x", 30000); ok("push handler returns a typed alert", r.title == "Ana" and not r.critical)
    t = await core.timeline(bytes(16), 1, 2); ok("timeline crosses as typed items", t[0].place == "Home")
    import hashlib, tempfile
    data = os.urandom((1 << 20) + 777)
    with tempfile.NamedTemporaryFile() as fh:
        fh.write(data); fh.flush()
        ok("the core reads a block through the phone's file descriptor", await core.serve_block(fh.name.encode(), 1) == hashlib.sha256(data[1 << 20:]).digest())
    print(f"\n{n} checks passed")
asyncio.run(main())
