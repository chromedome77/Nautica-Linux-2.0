"""Private per-user traffic history. The desktop receives only the selected page."""
from pathlib import Path
import fcntl,os,re,sqlite3,time
from host.network.traffic_sources import Sources,Samples,lookup
from host.core.settings_channel import framed

DAY=86400
RANGES=(300,3600,DAY,7*DAY,30*DAY)
FILTERS=("1","reason<>''","kind in ('Blocked','Rejected')","kind='Failed'","kind in ('Connected','Allowed') and reason=''")
BINS=48
SCHEMA="""
CREATE TABLE IF NOT EXISTS events (
    minute INTEGER,ip TEXT,proto TEXT,local INTEGER,remote INTEGER,kind TEXT,n INTEGER,rx INTEGER,tx INTEGER,
    reason TEXT NOT NULL DEFAULT '',PRIMARY KEY(minute,ip,proto,local,remote,kind)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS source ON events(ip,minute);
"""
def private(folder):
    folder.mkdir(parents=True,mode=0o700,exist_ok=True)
    st=folder.lstat()
    if folder.is_symlink() or st.st_uid!=os.getuid() or st.st_mode & 0o077:raise PermissionError

class History:
    def __init__(self,folder=None):
        self.lock=None
        if folder:
            private(folder)
            path=folder/"history.sqlite"
            self.lock=os.open(path,os.O_RDWR|os.O_CREAT|os.O_CLOEXEC|os.O_NOFOLLOW,0o600)
            try:
                st=os.fstat(self.lock)
                if st.st_uid!=os.getuid() or st.st_mode & 0o077 or st.st_nlink!=1:raise PermissionError
                fcntl.flock(self.lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
                self.db=sqlite3.connect(path)
            except BaseException:
                os.close(self.lock)
                raise
        else:self.db=sqlite3.connect(":memory:")
        self.db.execute("pragma secure_delete=on")
        self.db.executescript(SCHEMA)
    def close(self):
        self.db.close()
        if self.lock is not None:os.close(self.lock)

    def record(self,now,observations):
        # Retain no partial minute older than the horizon. Include idle sockets without counting them twice.
        cutoff=now-(30*DAY if self.lock is not None else 600)
        recent=now-600
        with self.db as db:
            db.execute("DELETE FROM events WHERE minute<? OR minute>?",(cutoff,now))
            db.executemany("""INSERT INTO events(minute,ip,proto,local,remote,kind,n,rx,tx) VALUES (?,?,?,?,?,?,?,?,?)
                ON CONFLICT DO UPDATE SET n=n+excluded.n,rx=rx+excluded.rx,tx=tx+excluded.tx""",
                ((r.at//60*60,*r[1:]) for r in observations if cutoff<=r.at//60*60<=now))
            if not any(r.kind in ("Failed","Blocked","Rejected") for r in observations):return
            for rule,reason in (("kind='Failed' GROUP BY ip HAVING sum(n)>=3","Repeated login failures"),
                                ("kind in ('Blocked','Rejected') AND local>0 GROUP BY ip HAVING count(distinct local)>=8","Multiple blocked ports")):
                db.execute(f"""UPDATE events SET reason=? WHERE minute>=? AND reason='' AND kind in ('Failed','Blocked','Rejected')
                    AND ip IN (SELECT ip FROM events WHERE minute>=? AND {rule})""",(reason,recent,recent))

    def report(self,now,period,category,needle,page,size):
        length=RANGES[period]
        start=now-length
        clause="minute>=? AND "+FILTERS[category]
        args=[start]
        if needle:
            if needle.isdecimal():
                clause+=" AND (local=? OR remote=?)"
                args.extend([int(needle)]*2)
            else:
                clause+=" AND (instr(ip,?) OR instr(lower(proto),?))"
                args.extend([needle.lower()]*2)
        bins=5 if period==0 else BINS
        chart=[[0,0,0] for _ in range(bins)]
        for i,total,flagged,volume in self.db.execute(f"""SELECT min({bins-1},(minute-?)*{bins}/?),sum(n),sum(iif(reason='',0,n)),sum(rx+tx)
                FROM events WHERE {clause} GROUP BY 1""",(start,length,*args)):
            chart[i]=[total,flagged,volume]
        sql=f"""SELECT max(minute) as last,ip,proto,local,remote,kind,sum(n),sum(rx),sum(tx),max(reason),count(*) over()
                FROM events WHERE {clause} GROUP BY ip,proto,local,remote,kind ORDER BY last DESC,max(reason) DESC,7 DESC,ip,proto,local,remote,kind LIMIT ? OFFSET ?"""
        rows=list(self.db.execute(sql,(*args,size,page*size)))
        if not rows and page:return self.report(now,period,category,needle,0,size)
        return chart,rows,page

class Controller:
    realtime=True
    def __init__(self,folder=None,source=None):
        self.folder=folder or Path.home()/".local/state/pacific-native/traffic"
        self.test=os.getenv("PACIFIC_TEST")=="1"
        self.source=source or (Samples() if self.test else Sources())
        self.history=None
        self.visible=False
        self.query=(0,0,"",0,6)
        self.next=self.reported=0
        self.status=""
        self.peers=set()
        self.name=""
    def timeout(self):
        if self.history is None:return 0.1 if (self.folder/"history.sqlite").exists() and not self.next else None
        if self.visible or self.history.lock is not None:return max(0.05,self.next-time.monotonic())
        return None
    def close(self):
        if self.history:self.history.close()
        if isinstance(self.source,Sources):self.source=Sources()
        self.history=None
        self.next=0
    @framed
    def handle(self,packet,stopped):
        try:return self.run(packet)
        except (OSError,sqlite3.Error):
            self.close()
            self.next=time.monotonic()+30
            return "error\tHistory unavailable or open in another session\n"
        except (ValueError,UnicodeError):return "error\tInvalid traffic request\n"
    def run(self,packet):
        op,*args=packet.decode("ascii").split("\t")
        path=self.folder/"history.sqlite"
        if self.history is None:
            self.history=History(self.folder if path.exists() else None)
        now=int(time.time())
        clock=time.monotonic()
        if op=="view":
            interval,group,needle,page,size=args
            interval,group,page,size=map(int,(interval,group,page,size))
            if not (0<=interval<len(RANGES) and 0<=group<len(FILTERS) and 0<=page<=1000000 and 1<=size<=50
                and re.fullmatch(r"[A-Za-z0-9:.]{0,64}",needle) and (not needle.isdecimal() or len(needle)<=5)):raise ValueError
            if (interval,group,needle)!=self.query[:3]:page=0
            self.query=(interval,group,needle,page,size)
            self.name=""
            if not self.visible:self.next=0
            self.visible=True
        elif op=="leave":
            self.visible=False
            self.name="";self.peers.clear()
            if self.history.lock is None:self.close()
            return "hidden\n"
        elif op=="record" and self.visible and self.history.lock is None:
            disk=History(self.folder)
            self.history.close()
            self.history=disk
            self.next=0
        elif op=="erase" and self.visible and self.history.lock is not None:
            with self.history.db as db:db.execute("DELETE FROM events")
            path.unlink()
            self.history.close()
            self.history=History()
            self.next=0
            self.name=""
        elif op=="resolve" and self.visible and len(args)==1 and args[0] in self.peers:
            self.name=args[0]+"  ·  "+("sample.example" if self.test else lookup(args[0]))
        elif op!="timeout":raise ValueError
        if clock>=self.next:
            observations,self.status=self.source.sample(now)
            self.history.record(now,observations)
            self.next=time.monotonic()+(2 if self.visible else 15)
        if not self.visible:return None
        # A long historical aggregate can span millions of socket-minutes. Keep the live capture cadence independent.
        if op=="timeout" and self.query[0]>=3 and clock-self.reported<30:return None
        self.reported=clock
        chart,rows,page=self.history.report(now,*self.query)
        self.peers={r[1] for r in rows}
        lines=[("state",int(self.history.lock is not None),self.status,rows[0][-1] if rows else 0,page,self.name,time.strftime("%H:%M:%S")),
               ("chart",*(",".join(map(str,b)) for b in chart))]
        lines.extend(("peer",time.strftime("%b %d %H:%M",time.localtime(r[0])),*r[1:-1]) for r in rows)
        return "".join("\t".join(map(str,line))+"\n" for line in lines)
