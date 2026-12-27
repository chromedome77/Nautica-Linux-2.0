"""Host-side weather reader. Only fixed place IDs ever reach Open-Meteo."""
from host.core.safety import audit, BROKER_EVENTS
import ctypes
import json
import math
import os
from pathlib import Path
import plistlib
import select
import stat
import subprocess
import tempfile
import time
from urllib.parse import urlencode
from urllib.request import build_opener, HTTPRedirectHandler, ProxyHandler

PLACES = (
    ("Garment District", 40.754, -73.992), ("Upper West Side", 40.787, -73.975),
    ("New York", 40.713, -74.006), ("Brooklyn", 40.678, -73.944),
    ("San Francisco", 37.775, -122.419), ("London", 51.507, -0.128),
    ("Tokyo", 35.676, 139.650), ("Paris", 48.857, 2.352),
    ("Berlin", 52.52, 13.405), ("Toronto", 43.65, -79.38),
    ("Sydney", -33.87, 151.21), ("Seattle", 47.61, -122.33),
)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def private(path, limit):
    """The contents of a plain file, or nothing. The session could have put anything else in its place."""
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    try:
        meta=os.fstat(fd)
        if not stat.S_ISREG(meta.st_mode) or meta.st_nlink!=1 or meta.st_size>limit:
            raise ValueError
        return os.read(fd,limit+1)
    finally:
        os.close(fd)


def location_ids(folder):
    values=None
    try:
        values=plistlib.loads(private(folder/"Preferences/org.pacific.weather.plist",262144))["values"].get("weatherPlaces")
    except (OSError,ValueError,KeyError,TypeError,AttributeError,OverflowError,plistlib.InvalidFileException):
        pass
    try:
        if values is None:      # chosen before the places moved into the preferences
            values=private(folder/"Weather.txt",32).decode("ascii").split(",")
        if len(values)!=4 or len(set(values))!=4 or not all(v in {str(i) for i in range(len(PLACES))} for v in values):
            return ()
        return tuple(map(int,values))
    except (OSError,ValueError,TypeError):
        return ()


def normalize(data, ids, now):
    def number(value):
        if type(value) not in (int,float) or not math.isfinite(value) or abs(value)>200:
            raise ValueError("Invalid observation")
        return str(round(value))
    if not isinstance(data,list) or len(data)!=len(ids):
        raise ValueError("Incomplete forecast")
    rows=[]
    for key,item in zip(ids,data):
        current=item["current"]
        hours=item["hourly"]
        start=next(i for i,t in enumerate(hours["time"]) if t>=current["time"])
        row=[str(key),str(int(now)),number(current["temperature_2m"]),number(current["weather_code"]),
             number(item["daily"]["temperature_2m_max"][0]),number(item["daily"]["temperature_2m_min"][0])]
        for i in range(start,start+5):
            hour=int(hours["time"][i][11:13])
            if not 0<=hour<24:
                raise ValueError("Invalid hour")
            row.extend((str(hour),number(hours["temperature_2m"][i]),number(hours["weather_code"][i])))
        rows.append("\t".join(row))
    return "\n".join(rows)+"\n"


def fetch(ids):
    query=urlencode(dict(latitude=",".join(str(PLACES[i][1]) for i in ids),
                         longitude=",".join(str(PLACES[i][2]) for i in ids),
                         current="temperature_2m,weather_code",hourly="temperature_2m,weather_code",
                         daily="temperature_2m_max,temperature_2m_min",temperature_unit="fahrenheit",
                         timezone="auto",forecast_days=2))
    client=build_opener(ProxyHandler({}),NoRedirect())
    with client.open("https://api.open-meteo.com/v1/forecast?"+query,timeout=5) as response:
        return normalize(json.loads(response.read(131072)),ids,time.time())


def supervise(command,folder):
    """Wait for a committed preference change or a forecast deadline. The
    session can only request four known places. It cannot supply a URL."""
    with tempfile.TemporaryDirectory(prefix="pacific-weather-") as root:
        target=Path(root)
        (target/"places").write_text("\n".join(f"{i}\t{p[0]}" for i,p in enumerate(PLACES)))
        command[command.index("--"):command.index("--")]=["--ro-bind",root,"/run/forecast"]
        os.mkfifo(target/"events",0o600)
        events=os.open(target/"events",os.O_RDWR|os.O_CLOEXEC|os.O_NONBLOCK)
        descriptors=tuple(int(command[i+1]) for i,arg in enumerate(command) if arg in ("--ro-bind-fd","--ro-bind-data"))
        try:
            process=subprocess.Popen(command,env={"PATH":"/usr/bin"},pass_fds=descriptors,
                                     stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        except BaseException:
            os.close(events)
            raise
        finally:
            for fd in descriptors:
                os.close(fd)
        libc=ctypes.CDLL(None)
        watch=libc.inotify_init1(os.O_NONBLOCK|os.O_CLOEXEC)
        exit_fd=os.pidfd_open(process.pid)
        try:
            (folder/"Preferences").mkdir(mode=0o700,exist_ok=True)
            if watch<0 or libc.inotify_add_watch(watch,os.fsencode(folder/"Preferences"),0x80|0x200)<0:
                return process.wait()
            previous=()
            next_update=0
            earliest=0
            while process.poll() is None:
                ids=location_ids(folder)
                current=time.monotonic()
                if ids!=previous:
                    previous=ids
                    next_update=earliest
                    (target/"current").unlink(missing_ok=True)
                if ids and current>=next_update:
                    try:
                        output=fetch(ids)
                        next_update=current+1800
                    except (KeyError,IndexError,ValueError,OSError,TypeError,StopIteration,OverflowError):
                        audit("forecast_unavailable")
                        output="error\n"
                        next_update=current+300
                    earliest=current+30
                    (target/"next").write_text(output)
                    os.replace(target/"next",target/"current")
                ready,_,_=select.select([watch,exit_fd,events],[],[],max(0,next_update-time.monotonic()) if ids else None)
                if events in ready:
                    # One fixed event count per code per batch. Ignore unrecognized bytes.
                    for code in set(os.read(events,4096)):
                        event=BROKER_EVENTS.get(bytes([code]))
                        if event: audit(event)
                if watch in ready:
                    os.read(watch,65536)
            return process.returncode
        finally:
            if watch>=0:
                os.close(watch)
            os.close(exit_fd)
            os.close(events)
            if process.poll() is None:
                process.terminate()
                process.wait()
