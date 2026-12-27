"""Session-scoped GitHub Manager. No command, flags or executable come from the view."""
from pathlib import Path
import json,os,re,secrets,stat,subprocess,tempfile,time
from host.core.safety import bounded_file,output

class Problem(Exception):pass
BASE={"PATH":"/usr/bin","LANG":"C.UTF-8","GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null",
      "GIT_TERMINAL_PROMPT":"0","GIT_LITERAL_PATHSPECS":"1","GIT_OPTIONAL_LOCKS":"0","GIT_NO_REPLACE_OBJECTS":"1"}
PAGES=("changes","history","branches","issues","pulls","runs","cloud")
SLUG=r"[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,99}"

def clean(s,n=180):return " ".join(str(s or "").split())[:n]
def secret():return secrets.token_hex(16)

def identity(p):
    st=p.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=os.getuid():raise Problem("Choose your own project folder.")
    return st.st_dev,st.st_ino

def directory(home,path):
    p=Path(path)
    if path.startswith("~/"):p=home/path[2:]
    if not p.is_absolute() or ".." in p.parts:raise Problem("Enter an absolute project path or start with ~/")
    resolved=p.resolve(strict=True)
    if resolved==home or not resolved.is_relative_to(home) or any(part.startswith(".") or not part.isprintable() for part in resolved.relative_to(home).parts):
        raise Problem("Choose a visible project folder inside your home.")
    identity(resolved)
    return resolved

def metadata(home,root):
    dot=root/".git"
    if dot.is_symlink():raise Problem("A symbolic link cannot grant access to Git metadata.")
    if dot.is_dir():common=git=dot
    else:
        value=bounded_file(dot,4096).decode().strip()
        if not value.startswith("gitdir: "):raise Problem("This folder has no Git repository.")
        git=(root/value[8:]).resolve(strict=True)
        common=git.parent.parent
        if not common.is_relative_to(home) or common.name!=".git" or git.parent.name!="worktrees":raise Problem("Unsupported worktree.")
        if bounded_file(git/"commondir",100).strip()!=b"../.." or Path(bounded_file(git/"gitdir",4096).decode().strip()).resolve()!=dot:
            raise Problem("The worktree record has changed.")
    return common,(identity(root),identity(git),identity(common))

def github(url):
    m=re.fullmatch(r"(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)("+SLUG+r")",url)
    if not m:raise Problem("Use an origin on github.com without embedded credentials.")
    return m[1].removesuffix(".git")

class Project:
    def __init__(self,home,root):
        self.home=home
        self.root=root
        self.common,self.signature=metadata(home,root)
        self.write=False

    def check(self):
        if directory(self.home,str(self.root))!=self.root or metadata(self.home,self.root)!=(self.common,self.signature):
            raise Problem("The repository moved. Open it again.")

    def git(self,*argv,change=False,exchange=None):
        self.check()
        if change and not self.write:raise Problem("This repository is read only.")
        bind="--bind" if change else "--ro-bind"
        args=["/usr/bin/bwrap","--unshare-all","--unshare-user","--disable-userns","--die-with-parent","--new-session","--cap-drop","ALL",
              "--ro-bind","/usr","/usr","--symlink","usr/lib","/lib64","--symlink","usr/lib","/lib","--symlink","usr/bin","/bin",
              "--proc","/proc","--dev","/dev","--tmpfs","/tmp",bind,str(self.root),str(self.root),"--chdir",str(self.root)]
        if self.common!=self.root/".git":args += [bind,str(self.common),str(self.common)]
        if exchange:args+=["--bind" if argv[0]=="bundle" else "--ro-bind",str(exchange),"/transfer"]
        args+=["--","/usr/bin/git","--no-pager","-c","core.hooksPath=/dev/null","-c","core.fsmonitor=false",
               "-c","core.untrackedCache=false","-c","color.ui=false","-c","submodule.recurse=false","-c","core.pager=cat",
               "-c","protocol.allow=never"]
        if exchange:args+=["-c","protocol.file.allow=always"]
        env=BASE|{"HOME":"/tmp"}
        if argv[0]=="commit":
            global_sign=subprocess.run(["/usr/bin/git","config","--global","--no-includes","--bool","--get","commit.gpgsign"],
                                       cwd="/",capture_output=True,env={"HOME":str(self.home),"PATH":"/usr/bin"},timeout=3)
            if global_sign.returncode not in (0,1) or global_sign.stdout.strip()==b"true" or self.git("config","--bool","--default","false","--get","commit.gpgsign").strip()!="false":
                raise Problem("Signing is configured. Commit in Terminal to preserve it.")
            for field in ("name","email"):
                value=subprocess.run(["/usr/bin/git","config","--global","--no-includes","--get","user."+field],cwd="/",capture_output=True,
                                     env={"HOME":str(self.home),"PATH":"/usr/bin"},timeout=3).stdout.strip().decode()
                if value and value.isprintable() and len(value)<=256:env["GIT_AUTHOR_"+field.upper()]=env["GIT_COMMITTER_"+field.upper()]=value
        try:return output(args+list(argv),env=env,timeout=24,limit=2000000).decode("utf-8")
        except (OSError,ValueError,subprocess.SubprocessError):
            raise Problem("Git couldn’t complete that operation. Check repository state, identity and access.")

    def branch(self):
        return self.git("branch","--show-current").strip()
    def changes(self):
        return self.git("status","--porcelain=v1","-z","--no-renames","--untracked-files=all")
    def head(self):
        return self.git("log","-1","--format=%H").strip()
    def remote(self,push=False):
        return github(self.git("remote","get-url",*(["--push"] if push else []),"origin").strip())

    def sync(self,which,slug,branch,head):
        if not self.write or self.head()!=head or self.branch()!=branch or self.remote(which=="push")!=slug:
            raise Problem("Branch, commit or destination changed. Review again.")
        if not re.fullmatch("[0-9a-f]{40}",head) or not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9._/-]*",branch):
            raise Problem("This branch requires Git in Terminal.")
        url="https://github.com/"+slug+".git"
        ref="refs/heads/"+branch
        # Host transport sees a fresh bare directory, never project configuration, hooks or worktree files.
        with tempfile.TemporaryDirectory() as tmp:
            def transfer(*parts):
                return output(["/usr/bin/git","-C",tmp,"-c","credential.helper=!/usr/bin/gh auth git-credential",
                               "-c","core.hooksPath=/dev/null","-c","protocol.allow=never","-c","protocol.https.allow=always",*parts],
                              timeout=70,env=online(self.home),limit=100000)
            transfer("init","--bare","--template=")
            if which=="push":
                with tempfile.TemporaryDirectory() as exchange:
                    self.git("bundle","create","/transfer/out.bundle",ref,exchange=exchange)
                    bundle=Path(exchange)/"out.bundle"
                    info=bundle.lstat()
                    if not stat.S_ISREG(info.st_mode) or info.st_nlink!=1:raise Problem("Invalid Git export.")
                    transfer("-c","protocol.file.allow=always","fetch","--no-tags",str(bundle),ref+":"+ref)
                if transfer("rev-parse",ref).decode().strip()!=head:raise Problem("Branch changed. Review again.")
                transfer("push",url,ref+":"+ref)
            else:
                transfer("fetch","--no-tags",url,ref+":"+ref)
                if self.head()!=head or self.branch()!=branch or self.changes():raise Problem("Commit or set aside your changes first.")
                self.git("fetch","--no-tags","/transfer",ref,exchange=tmp,change=True)
                self.git("merge","--ff-only","FETCH_HEAD",change=True)

def online(home):
    return BASE|{"HOME":str(home),"GH_PROMPT_DISABLED":"1","GH_NO_UPDATE_NOTIFIER":"1",
                 **{k:os.environ[k] for k in ("XDG_RUNTIME_DIR","DBUS_SESSION_BUS_ADDRESS") if k in os.environ}}

class Controller:
    def __init__(self,home=None):
        self.home=home or Path.home()
        self.close()
    def close(self):
        self.project=None;self.pending=None;self.items={};self.page="start";self.folder=None
    def confirm(self,title,detail,action,run):
        token=secret()
        self.pending=token,time.monotonic()+90,run
        return dict(ticket=token,question=title,detail=detail,action=action)
    def view(self,page,rows,note=""):
        self.page=page
        self.items={}
        result=[]
        for label,detail,mark,item in rows[:250]:
            key=secret()
            self.items[key]=item
            result.append(dict(key=key,label=clean(label,260),detail=clean(detail),mark=clean(mark,30)))
        p=self.project
        return dict(page=page,rows=result,name=p.root.name if p else "",branch=p.branch() or "Detached HEAD" if p else "",
                    write=p.write if p else False,note="First 250 items shown" if len(rows)>250 else note)
    def browse(self,folder):
        folder=directory(self.home,str(folder)) if folder!=self.home else folder
        self.folder=folder
        rows=[]
        if folder!=self.home:
            rows.append(("Parent folder",folder.parent.name,"Up",folder.parent))
        for path in sorted(folder.iterdir(),key=lambda x:x.name.casefold()):
            if path.name.startswith(".") or not path.name.isprintable():continue
            try:resolved=directory(self.home,str(path))
            except (OSError,ValueError,Problem):continue
            rows.append((path.name,"Project folder" if (resolved/".git").exists() else "Folder","Review" if (resolved/".git").exists() else "Browse",resolved))
            if len(rows)>250:break
        return self.view("browse",rows,"~"+str(folder)[len(str(self.home)):])
    def request(self,root):
        p=Project(self.home,root)
        def grant():
            p.check()
            p.branch()
            self.project=p
            return self.load("changes")
        return self.confirm("Open read-only?","~/"+str(root.relative_to(self.home))+"\nAllow Git to read this folder and its Git metadata until you disconnect or close the window.","Open",grant)
    def cloud(self,*args):
        try:return json.loads(output(["/usr/bin/gh",*args],env=online(self.home)|{"GH_HOST":"github.com"},timeout=22,limit=1500000))
        except (OSError,ValueError,subprocess.SubprocessError):raise Problem("Check GitHub CLI sign-in, connection and permissions.")
    def load(self,page,note=""):
        p=self.project
        rows=[]
        if page=="cloud":
            for row in self.cloud("repo","list","--limit","100","--json","nameWithOwner,description,visibility,url"):
                rows.append((row["nameWithOwner"],row["description"],row["visibility"],row))
        elif not p:raise Problem("Open a project first.")
        elif page=="changes":
            for raw in p.changes().split("\0"):
                if not raw:continue
                state,name=raw[:2],raw[3:]
                if not name.isprintable():raise Problem("A file name requires Terminal.")
                mark="New" if state=="??" else "Staged" if state[1]==" " else "Staged + edited" if state[0]!=" " else "Deleted" if state[1]=="D" else "Edited"
                rows.append((name,"Select to inspect changes",mark,(name,state)))
            if not rows and not note:note="Working tree clean"
        elif page=="history":
            for line in p.git("log","-100","--format=%H%x09%ar%x09%an%x09%s").splitlines():
                oid,age,author,title=line.split("\t",3)
                rows.append((title,author+" · "+age,oid[:8],oid))
        elif page=="branches":
            for line in p.git("branch","--format=%(HEAD)%09%(refname:short)%09%(upstream:short)%09%(upstream:track)").splitlines():
                star,name,remote,track=line.split("\t",3)
                rows.append((name,(remote or "Local branch")+" "+track,"Current" if star=="*" else "Switch" if p.write else "Read only",name))
        else:
            tool,fields={"issues":("issue","title,updatedAt,number,url"),"pulls":("pr","title,headRefName,number,url"),
                         "runs":("run","displayTitle,headBranch,status,conclusion,url")}[page]
            for r in self.cloud(tool,"list","--repo",p.remote(),"--limit","100","--json",fields):
                rows.append((r.get("title") or r.get("displayTitle"),r.get("updatedAt") or r.get("headRefName") or r.get("headBranch"),
                             r.get("number") or r.get("conclusion") or r.get("status"),r))
        return self.view(page,rows,note)
    def dispatch(self,action,value):
        pending,self.pending=self.pending,None
        if action=="close":self.close();return dict(page="closed")
        if action=="approve":
            if not pending or pending[0]!=value or time.monotonic()>pending[1]:raise Problem("Confirmation expired. Review again.")
            return pending[2]()
        if action in PAGES:return self.load(action)
        if action=="browse":
            root=self.home/"Projects"
            return self.browse(root if root.is_dir() else self.home)
        if action=="refresh" and self.page=="browse":return self.browse(self.folder)
        if action=="open":return self.request(directory(self.home,value))
        item=self.items.get(value)
        if action=="pick" and self.page=="browse" and item:
            return self.request(item) if (item/".git").exists() else self.browse(item)
        if action=="link" and self.page in ("cloud","issues","pulls","runs") and item:
            url=item["url"]
            if re.fullmatch(r"https://github\.com/[A-Za-z0-9._/-]+",url):return dict(link=url)
            raise Problem("Only GitHub links are supported.")
        if action=="clone" and self.page=="cloud" and item:
            slug=item["nameWithOwner"]
            if not re.fullmatch(SLUG,slug):raise ValueError
            def clone():
                base=self.home/"Projects"
                base.mkdir(mode=0o700,exist_ok=True)
                if base.is_symlink():raise PermissionError
                dest=base/slug.split("/")[1]
                dest.mkdir(mode=0o700)
                output(["/usr/bin/git","-c","credential.helper=!/usr/bin/gh auth git-credential","-c","core.hooksPath=/dev/null",
                        "clone","--template=","--","https://github.com/"+slug+".git",str(dest)],env=online(self.home),timeout=90)
                return self.request(dest)
            return self.confirm("Clone "+slug+"?","Create a new folder in Projects. Existing folders will be left alone.","Clone",clone)
        p=self.project
        if not p:raise Problem("Open a project first.")
        p.check()
        if action=="write":
            def grant():
                p.check();p.write=True
                return self.load("changes","Write access enabled for this session")
            return self.confirm("Allow changes?","~/"+str(p.root.relative_to(self.home))+"\nAllow writes to this trusted folder and its Git metadata, including shared worktree metadata. Hooks are disabled. Review commits and transfers separately.","Allow Writes",grant)
        if action=="readonly":p.write=False;return self.load("changes")
        if action=="inspect" and item:
            flags=["--no-ext-diff","--no-textconv"]
            if self.page=="changes":
                path,state=item
                raw="New file. Stage it to review the patch before committing." if state=="??" else p.git("diff",*flags,"--cached","--",path)+p.git("diff",*flags,"--",path)
            elif self.page=="history" and re.fullmatch("[0-9a-f]{40,64}",item):
                raw=p.git("show",*flags,"--stat","-p",item)
            else:raise ValueError
            return dict(text=raw[:60000]+("\n[Preview truncated]" if len(raw)>60000 else "") if raw else "No text changes.")
        if not p.write:raise Problem("Allow writes to this repository first.")
        def change(*args):
            p.git(*args,change=True)
            return self.load("changes","Repository updated")
        if action in ("stage","unstage") and self.page=="changes" and item:
            path,state=item
            if action=="stage":return change("add","--",path)
            return change("reset","--",path)
        if action=="commit" and value.strip() and value.isprintable() and len(value)<=500:
            def index():
                return p.git("diff","--cached","--raw","--no-abbrev","--no-renames","-z")
            before=index(),p.branch()
            names=p.git("diff","--cached","--name-only").splitlines()
            if not before[0]:raise Problem("Stage at least one change first.")
            def commit():
                if before!=(index(),p.branch()):raise Problem("Staged files or branch changed. Review again.")
                return change("commit","-m",value)
            return self.confirm("Commit all "+str(len(names))+" staged files?",value+"\n"+"\n".join(names)[:450]+"\nUnsigned commit. Hooks are disabled here.","Commit",commit)
        if action in ("switch","create"):
            name=item if action=="switch" and self.page=="branches" else value if action=="create" else ""
            if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9._/-]{0,160}",name):raise Problem("Check the branch name.")
            def switch():
                if p.changes():raise Problem("Commit or set aside your local changes first.")
                return change("switch","-c",name) if action=="create" else change("switch","--",name)
            return self.confirm("Create and switch branch?" if action=="create" else "Switch branch?",name,"Switch",switch)
        if action in ("push","pull"):
            branch=p.branch()
            if not branch:raise Problem("Choose a branch first.")
            slug,head=p.remote(action=="push"),p.head()
            def sync():
                p.sync(action,slug,branch,head)
                return self.load("changes",action.title()+" completed")
            return self.confirm(action.title()+" "+branch+"?",slug+" · "+head[:10]+"\nSame branch on GitHub. Fast-forward only.",action.title(),sync)
        raise Problem("Refresh the view and try again.")

    def handle(self,packet,stopped):
        q=json.loads(packet)
        try:
            if set(q)!={"id","action","value"} or not isinstance(q["value"],str) or stopped():raise ValueError
            data=self.dispatch(q["action"],q["value"])
        except Problem as e:data=dict(error=str(e))
        except (OSError,ValueError,KeyError,TypeError,RuntimeError,subprocess.SubprocessError):
            data=dict(error="Couldn’t complete this operation. Check the selected folder, branch and permissions.")
        return json.dumps(dict(id=q["id"],**data),ensure_ascii=False)
