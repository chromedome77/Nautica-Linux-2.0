"""Offline glTF to Tidepool forest and rock LODs. Inputs pinned by SHA-256."""
import hashlib,json,struct,sys
from pathlib import Path
import numpy as np
import meshoptimizer as opt

src=Path(sys.argv[1])
out=Path(__file__).resolve().parents[1]/"Assets"
for name,(url,sha,dest) in json.loads(Path(__file__).with_name("sources.json").read_text()).items():
    path=src/name
    if not path.is_file():
        from urllib.request import Request,urlopen
        with urlopen(Request(url,headers={"User-Agent":"Tidepool/1.1 asset bake"}),timeout=180) as response:
            path.write_bytes(response.read())
    with path.open("rb") as f:
        if hashlib.file_digest(f,"sha256").hexdigest()!=sha:raise ValueError(name)
    if dest:(out/dest).write_bytes(path.read_bytes())

def read(name):
    doc=json.loads(next(src.glob(name+"_*.gltf")).read_text())
    raw=np.memmap(src/(name+".bin"),mode="r")
    def array(i):
        a=doc["accessors"][i]
        v=doc["bufferViews"][a["bufferView"]]
        assert "byteStride" not in v
        dtype=np.dtype({5126:"<f4",5123:"<u2",5125:"<u4"}[a["componentType"]])
        return np.frombuffer(raw,dtype,v["byteLength"]//dtype.itemsize,
                             v.get("byteOffset",0)+a.get("byteOffset",0)).reshape(a["count"],-1)
    for mesh in doc["meshes"][:2 if name=="fir_tree_01" else None]:
        yield {p["material"]:(*(array(p["attributes"][k]) for k in ("POSITION","NORMAL","TEXCOORD_0")),
                             array(p["indices"]).reshape(-1,3)) for p in mesh["primitives"]}

def norm(v):
    return v/np.maximum(1e-8,np.linalg.norm(v,axis=-1,keepdims=True))

def simplify(data,material,limit,scale):
    p,n,uv,t=data
    idx=t.ravel().astype(np.uint32)
    if len(t)>limit:
        dest=np.empty_like(idx)
        count=opt.simplify(dest,idx,p,target_index_count=limit*3,target_error=.12)
        idx=dest[:count]
    ids,local=np.unique(idx,return_inverse=True)
    return np.column_stack((p[ids]*scale,n[ids],uv[ids],np.full(len(ids),material))),local.ravel()

def group(parts):
    total=0
    tris=[]
    for v,i in parts:
        tris.append(i+total)
        total+=len(v)
    return np.vstack([v for v,i in parts]),np.concatenate(tris)

def cards(bottom,top,side,normal,uv,material):
    pos=np.stack([bottom-side,bottom+side,top+side,top-side],axis=1)
    verts=np.concatenate([pos,np.repeat(normal[:,None,:],4,axis=1),uv,np.full((*pos.shape[:2],1),material)],axis=2)
    return verts.reshape(-1,9),(4*np.arange(len(pos))[:,None]+np.array([0,1,2,0,2,3])).ravel()

# Recover connected twig axes from the exporter’s separate wood and needle UV islands.
def sprays(data,scale):
    p,n,uv,t=data
    wood=t[uv[t[:,0],0]<.14]
    breaks=np.flatnonzero(np.maximum.accumulate(wood.max(axis=1))[:-1] <
                          np.minimum.accumulate(wood.min(axis=1)[::-1])[::-1][1:])+1
    spans=[]
    for piece in np.split(wood,breaks):
        ids=np.unique(piece)
        q=p[ids]
        axis=q[np.argmin(uv[ids,1])]-q[np.argmax(uv[ids,1])]
        if np.linalg.norm(axis)>.12:spans.append([q.mean(0),axis])
    center,axis=np.array(spans).transpose(1,0,2)
    rng=np.random.default_rng(1091)
    sides=norm(np.cross(axis,rng.normal(size=axis.shape)))
    def layer(step,size):
        c,d,s=[v[::step] for v in (center,axis,sides)]
        normal=norm(c*[1,0,1]+norm(d)*.47+[0,.33,0])
        pick=rng.uniform(size=len(c))>.5
        bounds=np.where(pick[:,None],[.637,.837,.958,.452],[.305,.779,.645,.405])
        uv=bounds[:,[0,1,2,1,2,3,0,3]].reshape(-1,4,2)
        half=norm(d)*np.maximum(.13,np.linalg.norm(d,axis=1,keepdims=True)*.57)*size
        side=s*np.linalg.norm(half,axis=1,keepdims=True)*.78
        return cards((c-half)*scale,(c+half)*scale,side*scale,normal,uv,1)
    return layer(1,1.13),layer(5,1.97)

atlas=np.zeros((1024,1024,4),np.uint8)
def distant(parts,scale,row):
    planes=[]
    for col in range(4):
        a=np.pi*col/4
        right=np.array([np.cos(a),0,np.sin(a)])
        front=np.cross(right,[0,1,0])
        depth=np.full((512,256),-2.,np.float32)
        pic=atlas[row*512:row*512+512,col*256:col*256+256]
        for mat,(p,n,uv,t) in parts.items():
            # Orthographic splats of the original vertices, including each needle.
            x=np.int32(128+(p[:,0]*right[0]+p[:,2]*right[2])*(scale*482))
            y=np.int32(500-p[:,1]*(scale*482))
            z=(p[:,0]*front[0]+p[:,2]*front[2])*scale
            ok=(x>1)&(x<254)&(y>1)&(y<510)
            x,y,z=x[ok],y[ok],z[ok]
            np.maximum.at(depth,(y,x),z)
            visible=z>=depth[y,x]-.00001
            light=np.clip(.55+2.65*z[visible]+.19*n[ok,1][visible],.4,1.28)
            rgb=np.array([62,91,53]) if mat==2 else np.array([81,63,46])
            pic[y[visible],x[visible],:3]=np.uint8(light[:,None]*rgb)
            pic[y[visible],x[visible],3]=255
        x0,x1=(col*256+2)/1024,(col*256+254)/1024
        y0,y1=(row*512+2)/1024,(row*512+510)/1024
        planes.append(cards(np.array([[0,-10/482,0]]),np.array([[0,498/482,0]]),right[None,:]*126/482,
                     front[None,:],np.array([[[x0,y1],[x1,y1],[x1,y0],[x0,y0]]]),2))
    return group(planes)

meshes=[]
for i,m in enumerate(read("fir_tree_01")):
    if i>1:break
    scale=1/m[2][0][:,1].max()
    high,mid=sprays(m[2],scale)
    def tree(sprigs,limit):
        return group([sprigs]+[simplify(data,0,limit if k!=3 else limit//3,scale) for k,data in m.items() if k!=2])
    meshes.append([tree(high,3400),tree(mid,640),distant(m,scale,i)])
atlas.tofile(out/"fir.rgba")
for m in read("rock_moss_set_01"):
    scale=1/np.ptp(m[0][0],axis=0).max()
    meshes.append([simplify(m[0],3,n,scale) for n in [20000,1350,136]])
for m in read("fern_02"):
    meshes.append([simplify(m[0],4,n,1) for n in [2600,510,112]])
with (out/"grove.mesh").open("wb") as f:
    f.write(b"TPG1")
    assert len(meshes)==12
    for lods in meshes:
        print([len(i)//3 for v,i in lods])
        for v,i in lods:
            assert len(i)%3==0 and i.max()<len(v) and np.isfinite(v).all()
            f.write(struct.pack("<II",len(v),len(i)))
            v.astype("<f4").tofile(f)
            i.astype("<u4").tofile(f)
