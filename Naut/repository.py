"""Signed, versioned GitHub Releases transport. No network code runs as root."""
import configparser, hashlib, json, os, re, subprocess, tempfile, time
from pathlib import Path as P
from urllib.request import urlopen, HTTPRedirectHandler, build_opener, ProxyHandler
from urllib.parse import urlsplit
ROOT=P(__file__).resolve().parent
CACHE=P.home()/'.local/share/naut/repository'
LOCAL='6a5bd758604e155af6e1bf6ffe5b1ba29c304d15b213768813f70ea20ffcd871'
def require(ok,reason):
    if not ok:raise ValueError(reason)
def digest(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def config():
    c=configparser.ConfigParser(interpolation=None)
    c.read(ROOT/'repo.conf')
    return c['nautica']
def endpoint(c):
    require(re.fullmatch('[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+',c['repository']) and re.fullmatch('[a-z0-9-]+',c['channel']),'Invalid repository config')
    return 'https://github.com/'+c['repository']+'/releases/download/naut-'+c['channel']
class Restricted(HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        u=urlsplit(newurl)
        require(u.scheme=='https' and u.netloc in ('github.com','release-assets.githubusercontent.com','objects.githubusercontent.com'),'Refused redirect')
        return super().redirect_request(req,fp,code,msg,headers,newurl)
def fetch(url,path,limit):
    with build_opener(ProxyHandler({}),Restricted()).open(url,timeout=30) as response,path.open('xb') as f:
        while data:=response.read(262144):
            limit-=len(data)
            require(limit>=0,'Download exceeded size limit')
            f.write(data)
def keys(c):
    pair=[c[x+'_key'].strip() for x in ('release','review')]
    require(all(re.fullmatch(r'ssh-ed25519 [A-Za-z0-9+/]+=*',x) for x in pair) and pair[0].split()[1].rstrip('=')!=pair[1].split()[1].rstrip('='),'Pin two different Ed25519 public keys in repo.conf (without comments)')
    return pair
def verify(folder,c):
    raw=(folder/'catalog.json').read_bytes()
    with tempfile.TemporaryDirectory() as tmp:
        for role,key in zip(('release','review'),keys(c)):
            allow=P(tmp)/'allowed'
            allow.write_text(role+' '+key+'\n')
            subprocess.run(['/usr/bin/ssh-keygen','-q','-Y','verify','-f',allow,'-I',role,'-n','naut-'+role,'-s',folder/(role+'.sig')],input=raw,check=True)
    data=json.loads(raw)
    require(data['repository']==c['repository'] and data['channel']==c['channel'],'Wrong repository or channel')
    now=time.time()
    require(data['issued']<=now<data['expires']<=data['issued']+31*86400,'Expired or invalid catalog time')
    require(type(data['sequence']) is int and data['sequence']>0,'Bad sequence')
    return data
def sync():
    c=config()
    require(c.getboolean('enabled'),'Remote disabled. Publish signed assets and pin both keys first. Local packages remain available.')
    keys(c)
    CACHE.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
        folder=P(tmp)
        for name in ['catalog.json','release.sig','review.sig']:
            fetch(endpoint(c)+'/'+name,folder/name,4194304 if name=='catalog.json' else 4096)
        data=verify(folder,c)
        n=data['sequence']
        previous=latest()
        require(n>=previous,'Rejected rollback')
        if n==previous:
            require(digest(folder/'catalog.json')==digest(CACHE/str(n)/'catalog.json'),'Catalog changed without new sequence')
        else:folder.rename(CACHE/str(n))
        print('Verified catalog',n)
def latest():
    return max([int(p.name) for p in CACHE.glob('*') if p.name.isdecimal()]+[0])
def catalog():
    c=config()
    if c.getboolean('enabled'):
        require(latest(),'Run naut -Sy to verify a signed release first')
        return verify(CACHE/str(latest()),c),True
    path=ROOT/'catalog.json'
    raw=path.read_bytes()
    require(hashlib.sha256(raw).hexdigest()==LOCAL,'Local catalog checksum mismatch')
    return json.loads(raw),False
def archive(key,meta,remote):
    require(re.fullmatch('[a-z0-9-]+',key),'Bad package name')
    name=key+'.tar.zst'
    path=ROOT/'Packages'/name
    if remote:
        path=CACHE/meta['sha256']
        require(re.fullmatch('[0-9a-f]{64}',meta['sha256']),'Invalid digest')
        if not path.exists():
            with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
                dest=P(tmp)/name
                fetch(endpoint(config())+'/'+name,dest,meta['compressed'])
                require(digest(dest)==meta['sha256'],'Downloaded package mismatch')
                dest.replace(path)
    require(path.is_file(),'Missing archive '+name+' in '+str(path.parent))
    require(path.stat().st_size==meta['compressed'] and digest(path)==meta['sha256'],'Package mismatch: '+key)
    return path
