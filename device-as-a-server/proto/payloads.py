import os, random, json, uuid, time
import circle_pb2 as c
random.seed(3)
def env(**kw):
    e = c.Envelope(msg_id=os.urandom(16), circle_id=os.urandom(16), sent_ms=1798500000000, ttl_s=604800)
    for k, v in kw.items(): getattr(e, k).CopyFrom(v)
    return e.SerializeToString()
def batch(n):
    b = c.LocationBatch(device_id=os.urandom(16), first_seq=120345, t0_ms=1798500000000, battery=71, source=17, keep_days=30)
    for i in range(n):
        b.dt_s.append(0 if i == 0 else random.randint(10, 60)); b.dlat_e7.append(-235505200 if i == 0 else random.randint(-2500, 2500))
        b.dlon_e7.append(-466333090 if i == 0 else random.randint(-2500, 2500)); b.acc_dm.append(random.randint(40, 300))
        b.speed_cms.append(random.randint(0, 2500)); b.activity.append(random.randint(1, 5))
    return b
out = {}
out["last position (1 fix)"] = env(location=batch(1))
out["history batch (32 fixes)"] = env(location=batch(32))
out["history batch (128 fixes)"] = env(location=batch(128))
out["place arrival"] = env(place_event=c.PlaceEvent(place_id=os.urandom(16), arrived=True, at_ms=1798500000000))
out["device health"] = env(health=c.DeviceHealth(battery=71, empty_in_min=540, net=6, gps_on=True, loc_perm=2, loc_precise=True, notif_ok=True, battery_exempt=True, app_version="1.0.0", os_version="Android 17"))
out["SOS open"] = env(sos=c.Sos(sos_id=os.urandom(16), phase=0, cause=0, step=1, where=batch(1), battery=71, ice_version=3))
out["session request"] = env(session_request=c.SessionRequest(session_id=os.urandom(16), scopes=["screen.view","annotate","voice.call"], reason="Help with the bank card reader", nonce=os.urandom(16)))
out["session grant"] = env(session_grant=c.SessionGrant(session_id=os.urandom(16), token=os.urandom(318), challenge=os.urandom(32)))
for k in ("data", "trimmed", "full"):
    out[f"SDP offer ({k})"] = env(signal=c.Signal(session_id=os.urandom(16), offer=open(f"sdp_{k}.bin","rb").read()))
out["ICE candidate"] = env(signal=c.Signal(session_id=os.urandom(16), candidate="candidate:842163049 1 udp 1677729535 203.0.113.45 46154 typ srflx raddr 0.0.0.0 rport 0 generation 0 ufrag Qx7K network-cost 999"))
out["notification"] = env(notif=c.NotifMirror(key=os.urandom(8), app="com.whatsapp", title="Ana", text="Are you on your way? Dinner is almost ready.", at_ms=1798500000000, actions=["Reply","Mark as read"], can_reply=True))
out["SOS audio piece (4 KB)"] = env(sos_clip=c.SosClip(sos_id=os.urandom(16), index=3, count=15, opus=os.urandom(4096)))
out["group key"] = env(group_key=c.GroupKey(session_id=os.urandom(32), session_key=os.urandom(229), epoch=7))
json.dump({k: v.hex() for k, v in out.items()}, open("payloads.json","w"), indent=0)
for k, v in out.items(): print(f"{len(v):6d}  {k}")
