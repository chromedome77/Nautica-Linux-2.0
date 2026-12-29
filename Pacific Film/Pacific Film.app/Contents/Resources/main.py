"""Pacific Film: films the showcase of Pacific-Native again, by itself, from the instructions in scenes.py."""
import os, signal, subprocess, sys
from pathlib import Path
from pacifickit.ui import *
HERE = Path(__file__).resolve().parent
TO = Path.home()/"Videos/Pacific-Native Showcase"
TAKES = Path.home()/".cache/pacific-film"
running = []


def film(*options):
    env = {**os.environ,"FILM_TO":str(TO),"FILM_OUT":str(TAKES)}
    p = subprocess.Popen([sys.executable,str(HERE/"film/film.py"),*options],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,start_new_session=True)
    running[:] = [p]
    text = p.communicate()[0].strip().splitlines(); running.clear()
    failed = [line for line in text if "FAILED" in line]
    return "Stopped." if p.returncode < 0 else failed[0] if failed else "Finished. The new film is in Videos." if p.returncode == 0 else (text or ["It could not start."])[-1]


class Content(View):
    busy = State(False)
    words = State("")

    def begin(self, words, *options):
        self.set(busy=True, words=words)
        background(lambda: film(*options), lambda result: self.set(busy=False, words=result))

    def stop(self):
        for p in running: os.killpg(p.pid,signal.SIGTERM)

    def play(self):
        subprocess.Popen(["/usr/bin/pacific-browser",(TO/"index.html").as_uri()],start_new_session=True)

    def body(self):
        return VStack(
            Text("Films the installed Pacific-Native on a hidden desktop. Yours stays free.").lineLimit(1),
            HStack(Button("Film All Scenes", lambda: self.begin("Filming. About 6 minutes.")).disabled(self.busy),
                   Button("Edit Again", lambda: self.begin("Cutting the last takes. About 2 minutes.","--cut")).disabled(self.busy),
                   Button("Stop", self.stop).disabled(not self.busy),
                   Button("Play", self.play).disabled(self.busy or not (TO/"index.html").is_file()), spacing=10),
            Text(self.words).foregroundStyle(Color.secondary).lineLimit(2),
            spacing=16).padding(20)


class Main(App):
    def body(self):
        return [WindowGroup(Content()).defaultSize(540, 170)]


Main.main()
