"""Minimal glTF reader/writer on numpy (float32 output, instancing expanded on demand)."""
import json,struct,numpy as np
CT={5120:np.int8,5121:np.uint8,5122:np.int16,5123:np.uint16,5125:np.uint32,5126:np.float32}; NC={"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT4":16}
class G:
    def __init__(s,f):
        b=open(f,'rb').read(); n=struct.unpack('<I',b[12:16])[0]; s.g=json.loads(b[20:20+n]); s.o=20+n+8; s.b=b
    def acc(s,i):
        a=s.g['accessors'][i]; v=s.g['bufferViews'][a['bufferView']]; t=np.dtype(CT[a['componentType']]); c=NC[a['type']]; o=s.o+v.get('byteOffset',0)+a.get('byteOffset',0); st=v.get('byteStride',0) or t.itemsize*c
        r=np.ndarray((a['count'],c),t,s.b,o,(st,t.itemsize)).copy()
        if a.get('normalized') and t!=np.float32: r=np.maximum(r.astype(np.float32)/np.iinfo(t).max,-1)
        return r
    def mat(s,nd):
        if 'matrix' in nd: return np.array(nd['matrix'],np.float64).reshape(4,4).T
        return trs(nd.get('translation',[0,0,0]),nd.get('rotation',[0,0,0,1]),nd.get('scale',[1,1,1]))
    def world(s):
        """yields (node index, mesh index, 4x4 world matrix) with GPU instances expanded"""
        N=s.g['nodes']; out=[]
        def rec(i,M):
            nd=N[i]; W=M@s.mat(nd)
            if 'mesh' in nd:
                e=nd.get('extensions',{}).get('EXT_mesh_gpu_instancing')
                if e:
                    A={k:s.acc(v).astype(np.float64) for k,v in e['attributes'].items()}; c=len(next(iter(A.values())))
                    for k in range(c): out.append((i,nd['mesh'],W@trs(A['TRANSLATION'][k] if 'TRANSLATION' in A else [0,0,0],A['ROTATION'][k] if 'ROTATION' in A else [0,0,0,1],A['SCALE'][k] if 'SCALE' in A else [1,1,1])))
                else: out.append((i,nd['mesh'],W))
            for c in nd.get('children',[]): rec(c,W)
        for r in s.g['scenes'][s.g.get('scene',0)]['nodes']: rec(r,np.eye(4))
        return out
    def prim(s,m):
        for p in s.g['meshes'][m]['primitives']:
            a=p['attributes']; P=s.acc(a['POSITION']).astype(np.float32); uv=s.acc(a['TEXCOORD_0']).astype(np.float32) if 'TEXCOORD_0' in a else np.zeros((len(P),2),np.float32)
            mt=s.g['materials'][p['material']]; tx=(mt.get('pbrMetallicRoughness',{}).get('baseColorTexture') or {}).get('extensions',{}).get('KHR_texture_transform')
            if tx: uv=uv*np.array(tx.get('scale',[1,1]),np.float32)+np.array(tx.get('offset',[0,0]),np.float32)
            nm=s.acc(a['NORMAL']).astype(np.float32); nm/=np.maximum(np.linalg.norm(nm,axis=1,keepdims=True),1e-6)
            yield mt['name'],P,nm,uv,s.acc(p['indices']).ravel().astype(np.int64)
def trs(t,q,sc):
    x,y,z,w=q; R=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]]); M=np.eye(4); M[:3,:3]=R*np.array(sc); M[:3,3]=t; return M
def xf(M,P,N): 
    A=M[:3,:3]; n=N@np.linalg.inv(A); n/=np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-9); return (P@A.T+M[:3,3]).astype(np.float32),n.astype(np.float32)
def save(path,parts,mats,tex=None):
    """parts: list of (material, P, N, UV, idx[, COLOR]) ; mats: name -> dict(base=png,normal=png,cut=.5)"""
    bins=[]; views=[]; accs=[]; o=0
    def add(a,target=None,typ=None,ct=None,mm=False):
        nonlocal o; b=a.tobytes(); pad=(-len(b))%4; views.append(dict(buffer=0,byteOffset=o,byteLength=len(b),**({'target':target} if target else {}))); bins.append(b+b'\0'*pad); o+=len(b)+pad
        if typ: d=dict(bufferView=len(views)-1,componentType=ct,count=len(a),type=typ); 
        if typ and mm: d['min']=a.min(0).tolist(); d['max']=a.max(0).tolist()
        if typ: accs.append(d); return len(accs)-1
        return len(views)-1
    names=[]; images=[]; textures=[]; M=[]; img={}
    def T(f):
        if f not in img: img[f]=len(images); images.append(dict(bufferView=add(np.frombuffer(open(f,'rb').read(),np.uint8)),mimeType='image/png')); textures.append(dict(source=img[f]))
        return dict(index=img[f])
    pr=[]
    for q in parts:
        m,P,N,UV,I=q[:5]
        if m not in names:
            names.append(m); d=mats.get(m,{}); e=dict(name=m,doubleSided=bool(d.get('cut')),pbrMetallicRoughness=dict(metallicFactor=0,roughnessFactor=.9))
            if d.get('base'): e['pbrMetallicRoughness']['baseColorTexture']=T(d['base'])
            if d.get('normal'): e['normalTexture']=T(d['normal'])
            if d.get('cut'): e['alphaMode']='MASK'; e['alphaCutoff']=d['cut']
            M.append(e)
        at=dict(POSITION=add(P.astype(np.float32),34962,'VEC3',5126,True),NORMAL=add(N.astype(np.float32),34962,'VEC3',5126),TEXCOORD_0=add(UV.astype(np.float32),34962,'VEC2',5126))
        if len(q)>5 and q[5] is not None: at['COLOR_0']=add(q[5].astype(np.float32),34962,'VEC4',5126)
        pr.append(dict(attributes=at,indices=add(I.astype(np.uint32).reshape(-1,1),34963,'SCALAR',5125),material=names.index(m)))
    g=dict(asset=dict(version='2.0'),scene=0,scenes=[dict(nodes=[0])],nodes=[dict(mesh=0,name='m')],meshes=[dict(primitives=pr)],materials=M,accessors=accs,bufferViews=views,buffers=[dict(byteLength=o)])
    if images: g['images']=images; g['textures']=textures
    j=json.dumps(g).encode(); j+=b' '*((-len(j))%4); bb=b''.join(bins); open(path,'wb').write(struct.pack('<III',0x46546C67,2,12+8+len(j)+8+len(bb))+struct.pack('<II',len(j),0x4E4F534A)+j+struct.pack('<II',len(bb),0x004E4942)+bb)
def hm(path, parts, meta=None):
    """simple mesh container read by tools/godot/meshes.gd: json header, then per surface P N UV [COLOR] [UV2] INDEX"""
    H=[]; B=[]
    for q in parts:
        m,P,N,UV,I=q[:5]; N=np.where(np.linalg.norm(N,axis=1,keepdims=True)<.5,np.array([0,1,0],np.float32),N); C=q[5] if len(q)>5 else None; U2=q[6] if len(q)>6 else None; I=np.asarray(I).ravel()
        H.append(dict(name=m,nv=len(P),ni=len(I),c=C is not None,u2=U2 is not None,notan=m in ('body','glass') or ('wood' in (meta or {}) and m!='cards'))); B+=[np.asarray(P,np.float32).tobytes(),np.asarray(N,np.float32).tobytes(),np.asarray(UV,np.float32).tobytes()]
        if C is not None: B.append(np.asarray(C,np.float32).tobytes())
        if U2 is not None: B.append(np.asarray(U2,np.float32).tobytes())
        B.append(I.astype(np.int32).tobytes())
    j=json.dumps(dict(surfaces=H,**(meta or {}))).encode(); j+=b' '*((-len(j))%4); open(path,'wb').write(struct.pack('<I',len(j))+j+b''.join(B))
