"""Step 0: read USGS 3DEP elevation and Sentinel-2 L2A reflectance straight from their public S3 buckets.
   usage: fetch.py <region A|B|C> <layer dem|B02|B03|B04|B08|B11>   -> $GEO/raw/<region>_<layer>.npy"""
import os,sys,numpy as np,rasterio
from rasterio.warp import reproject,Resampling
from rasterio.vrt import WarpedVRT
from rasterio.transform import from_origin
P="/vsicurl/https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/13/TIFF/current/{0}/USGS_13_{0}.tif"
S="/vsicurl/https://sentinel-cogs.s3.us-west-2.amazonaws.com/sentinel-s2-l2a-cogs/"
R={
 # epsg, E0, N0(top), px, w, h, dem tiles, s2 scenes
 "A":(32610,573300,5423300,8/0.55,4240,3560,["n49w122"],
   ["10/U/EV/2022/7/S2B_10UEV_20220711_0_L2A/","10/U/FV/2022/7/S2B_10UFV_20220711_0_L2A/","10/U/EU/2022/7/S2B_10UEU_20220711_0_L2A/","10/U/FU/2022/7/S2B_10UFU_20220711_0_L2A/"]),
 "B":(32612,562000,4116000,10.0,3000,2600,["n37w111","n38w111","n37w110","n38w110"],
   ["12/S/WF/2019/6/S2A_12SWF_20190624_1_L2A/","12/S/WG/2019/9/S2A_12SWG_20190902_1_L2A/"]),
 "C":(32613,440000,4188000,8.0,2400,2200,["n38w106"],
   ["13/S/DB/2020/5/S2B_13SDB_20200521_1_L2A/"]),
}
reg,lay=sys.argv[1:3]
epsg,E0,N0,px,w,h,dem,s2=R[reg]
T=from_origin(E0,N0,px,px); out=np.full((h,w),np.nan,np.float32)
srcs=[P.format(t) for t in dem] if lay=="dem" else [S+s+lay+".tif" for s in s2]
for u in srcs:
    try:
        with rasterio.open(u) as d:
            nod=-999999.0 if lay=="dem" else 0
            with WarpedVRT(d,crs=f"EPSG:{epsg}",transform=T,width=w,height=h,resampling=Resampling.cubic if lay=="dem" else Resampling.average if px>=10 else Resampling.cubic,src_nodata=nod,nodata=nod,dtype="float32") as v:
                a=v.read(1)
        ok=(a>-500) if lay=="dem" else (a>0)
        m=ok&np.isnan(out); out[m]=a[m]
        print(reg,lay,u.split("/")[-1],"filled",int(m.sum()))
    except Exception as e: print(reg,lay,u.split("/")[-2:],"skip",str(e)[:90])
print(reg,lay,"nan%%=%.3f min %.1f max %.1f"%(np.isnan(out).mean()*100,np.nanmin(out),np.nanmax(out)))
G=os.environ.get("GEO","/tmp/horizonte-geo"); os.makedirs(G+"/raw",exist_ok=True); np.save(f"{G}/raw/{reg}_{lay}.npy",out)
