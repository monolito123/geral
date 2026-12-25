import sys,re,json,urllib.request,concurrent.futures as cf
B="https://sentinel-cogs.s3.us-west-2.amazonaws.com/"
def get(u):
    for k in range(3):
        try: return urllib.request.urlopen(u,timeout=20).read().decode()
        except Exception as e: err=e
    return ""
def ls(p): return re.findall(r"<CommonPrefixes><Prefix>([^<]+)",get(f"{B}?list-type=2&prefix={p}&delimiter=/&max-keys=1000"))
ex=cf.ThreadPoolExecutor(16)
sqs=sys.argv[1].split(",")
ym=[x.split("-") for x in sys.argv[2].split(",")]
def meta(s):
    n=s.rstrip("/").split("/")[-1]; t=get(B+s+n+".json")
    if not t: return None
    p=json.loads(t)["properties"]; d=re.search(r"_(\d{8})_",n).group(1); return d,s.split("/")[3],p.get("eo:cloud_cover",99),p.get("s2:nodata_pixel_percentage",-1),n
jobs=[s for l in ex.map(ls,[f"sentinel-s2-l2a-cogs/{q}/{int(y)}/{int(m)}/" for q in sqs for y,m in ym]) for s in l]
by={}
for r in ex.map(meta,jobs):
    if r: by.setdefault(r[0],{})[r[1]]=min(by.get(r[0],{}).get(r[1],(999,0,"")),(r[2],r[3],r[4]))
out=[(max(v[0] for v in t.values()),d,t) for d,t in by.items() if len(t)==len(sqs)]
for mx,d,t in sorted(out,key=lambda x:x[0])[:8]: print(d,"worst cloud %.2f"%mx,{k:(round(v[0],2),None if v[1] is None else round(v[1]),v[2]) for k,v in t.items()})
