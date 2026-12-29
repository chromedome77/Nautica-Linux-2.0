"""Open Native: choose how to start Pacific-Native."""
from pacifickit.ui import *
import launch


class Choice(View):
    def __init__(self, title, words, button, action, busy):
        self.title, self.words, self.button, self.action, self.busy = title, words, button, action, busy

    def body(self):
        return HStack(
            VStack(Text(self.title).bold().lineLimit(1),
                   *[Text(line).foregroundStyle(Color.secondary).lineLimit(1) for line in self.words.split("\n")], alignment="leading", spacing=2),
            Spacer(),
            Button(self.button, self.action).disabled(self.busy), spacing=16)


class Content(View):
    busy = State(False)
    problem = State("")

    def begin(self, full):
        self.set(busy=True, problem="")
        background(lambda: launch.start(full), lambda result: self.set(busy=False, problem=result or ""))

    def leave(self):
        self.set(problem=launch.log_out())

    def body(self):
        return VStack(
            Choice("In a window", "Newest copy, beside your other apps.", "Open", lambda: self.begin(False), self.busy),
            Choice("Full screen", "Newest copy. ⌃⌘F returns it to a window.", "Open Full Screen", lambda: self.begin(True), self.busy),
            Choice("Sign in to it", "Installed version. After logging out, choose\nPacific-Native at the bottom left.", "Log Out…", self.leave, self.busy),
            Text(self.problem or ("Opening…" if self.busy else "")).foregroundStyle(Color.secondary),
            spacing=20).padding(20)


class Main(App):
    def body(self):
        return [WindowGroup(Content()).defaultSize(520, 285)]


Main.main()
