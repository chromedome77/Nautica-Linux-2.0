"""A silent recording belongs to one Native login. Only this service chooses its destination."""
import os
from pathlib import Path
import signal
import subprocess
import time


class Recorder:
    def __init__(self):
        self.process=None

    def start(self):
        if self.process is not None:
            return "started"
        root=Path.home()/".local/share/pacific-native/Desktop"
        if root.resolve()!=root:
            return "failed"
        try:
            folder=os.open(root, os.O_DIRECTORY|os.O_NOFOLLOW|os.O_RDONLY)
            try:
                name=time.strftime("Screen Recording %Y-%m-%d at %H.%M.%S")+f" {time.time_ns()%1000000:06d}.mkv"
                fd=os.open(name,os.O_CREAT|os.O_EXCL|os.O_RDWR|os.O_NOFOLLOW,0o600,dir_fd=folder)
            finally:
                os.close(folder)
            try:
                self.process=subprocess.Popen(["/usr/bin/wf-recorder","-y","-m","matroska","-f",f"/proc/self/fd/{fd}"],
                     pass_fds=(fd,),stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                self.fd=fd
            except OSError:
                os.close(fd)
                raise
        except OSError:
            return "failed"
        return "started"

    def stop(self):
        p=self.process
        if p is None:
            return "failed"
        try:
            if p.poll() is None:
                p.send_signal(signal.SIGINT)
                try:
                    p.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    p.kill()
                    p.wait()
            return "saved" if p.returncode==0 and os.fstat(self.fd).st_size>0 else "failed"
        finally:
            os.close(self.fd)
            self.process=None
