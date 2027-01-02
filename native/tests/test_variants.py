"""The folders of the other variant: what can be reached, what is copied, and what never happens there."""
import os
from pathlib import Path
import sys
import tempfile
import time
from unittest import TestCase, mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from start import shared_folders
from host.files import variants_service as v


class Variants(TestCase):
    def test_app_selection_and_personal_folder_share_one_copy(self):
        from host.apps import shared_apps
        from types import SimpleNamespace
        bundle=self.home/"Applications/Sample.app"
        binary=bundle/"Contents/MacOS/Sample"
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"sample")
        binary.chmod(0o755)
        (bundle/"outside").symlink_to(self.home/".ssh")
        app=SimpleNamespace(launcher="local.app.Sample",argv=["/usr/bin/pacific","open",str(bundle)])
        linux=self.home/".local/lib/Example/Run"
        linux.parent.mkdir(parents=True)
        linux.write_bytes(b"tool")
        other=SimpleNamespace(launcher="local.app.Example",native=True,argv=[str(linux)])
        with mock.patch.object(shared_apps,"scan",return_value={"one":app,"two":other}):
            self.ask("mode","read")
            self.ask("take","more","Desktop","","Documents")
            self.copied("take","last","Desktop","Applications","one","two")
            root=self.own/"Desktop"
            self.assertEqual((root/"Documents/Letter.txt").read_text(),"Dear all")
            self.assertEqual((root/"Sample.app/Contents/MacOS/Sample").stat().st_mode&0o777,0o700)
            self.assertEqual((root/"Example/Run").read_bytes(),b"tool")
            self.assertFalse((root/"Sample.app/outside").exists())
            self.assertEqual(binary.read_bytes(),b"sample")
            self.copied("take","last","Desktop","Applications","one")
            self.assertEqual(len(list(root.glob("Sample*"))),2)
            (self.own/"Applications/Opt").mkdir(parents=True)
            self.copied("take","last","Applications/Opt","Applications","one")
            self.assertEqual((self.own/"Applications/Opt/Sample.app/Contents/MacOS/Sample").read_bytes(),b"sample")
            for key in ("unknown","../one","Sample.app"):
                self.copied("take","last","Desktop","Applications",key)
                self.assertFalse(self.c.job.made)
            self.ask("mode","off")
            self.ask("take","last","Desktop","Applications","one")
            self.assertFalse(self.c.job.made)

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home, self.run = Path(folder.name)/"home", Path(folder.name)/"run"
        self.own = self.home/".local/share/pacific-native"
        for place in (self.home, self.own):
            for name in v.NAMES:
                (place/name).mkdir(parents=True)
        self.run.mkdir()
        (self.home/".ssh").mkdir()
        (self.home/".ssh/id").write_text("secret")
        (self.home/"Projects").mkdir()
        (self.home/"Documents/Letter.txt").write_text("Dear all")
        self.c = shared_folders(self.home, there=True)
        self.c.open(self.run)
        self.addCleanup(self.c.finish)
        self.ask("mode", "write")

    def ask(self, *words):
        return self.rows(self.c.handle("\t".join(words).encode(), lambda: False))

    @staticmethod
    def rows(text):
        found = {}
        for line in text.splitlines():
            key, *row = line.split("\t")
            found.setdefault(key, []).append(row)
        return found

    def names(self, path):
        answer = self.ask("list", path)
        rows = [line.split("\t") for line in (self.run/"list").read_text().splitlines()]
        return [row[1] for row in rows], answer["folder"][0]

    def copied(self, *words):
        self.ask(*words)
        self.c.job.thread.join(5)
        return self.rows(self.c.status())

    def test_finder_account_folders_and_legacy_clients(self):
        (self.home/"Lab Notes").mkdir()
        (self.home/"Applications").mkdir()
        (self.home/"Private").symlink_to(self.home/".ssh")
        (self.home/"Loose.txt").write_text("outside folders")
        (self.home/"Projects/Work").mkdir()
        (self.home/"Projects/Work/report.txt").write_text("early")
        r = self.ask("mode","read","home")
        self.assertEqual(r["home"],[[str(self.home)]])
        self.assertEqual(self.names("")[0],sorted((*v.NAMES,"Lab Notes","Projects")))
        self.assertEqual(self.names("Projects")[0],["Work"])
        self.assertEqual(self.ask("look","Projects/Work/report.txt")["look"][0][-1],"")
        self.assertEqual(self.c.other.list("")[0], [row for row in self.c.finder.list("")[0] if row[1] in v.NAMES])
        with self.assertRaises(v.Problem):
            self.c.other.file("Projects/Work/report.txt")
        self.ask("mode","off","home")
        self.assertFalse(self.names("Projects")[0])
        self.assertFalse(list((self.run/"look").iterdir()))
        self.ask("mode","write")
        self.assertEqual(self.names("")[0],sorted(v.NAMES))

    def test_finder_create_edit_rename_and_copy(self):
        self.ask("mode","write","home")
        self.assertFalse(self.ask("mkdir","Lab Notes")["edited"][0][-1])
        self.assertFalse(self.ask("mkdir","Projects/Day 1")["edited"][0][-1])
        self.assertTrue(self.ask("mkdir","Projects/Day 1")["edited"][0][-1])
        path="Projects/Day 1/data.txt"
        for body,ok in [(b"start",True),(b"other",False)]:
            (self.own/v.HANDOVER).write_bytes(b"0\n"+body)
            self.assertEqual(self.ask("create",path)["saved"][0][-1]=="",ok)
            self.assertEqual((self.home/path).read_text(),"start")
        self.assertEqual(self.save("start","modified",path),"")
        self.assertEqual(self.save("start","stale",path),v.CHANGED)
        self.assertEqual(self.ask("rename",path,"today.txt")["edited"][0][-1],"")
        self.assertFalse((self.home/path).exists())
        for result in ("today.txt","today 2.txt"):
            self.assertEqual(self.copied("copy","last","Lab Notes","Projects/Day 1","today.txt")["made"],[[result]])
            self.assertEqual((self.home/"Lab Notes"/result).read_text(),"modified")
        self.assertTrue(self.ask("rename","Lab Notes/today.txt","today 2.txt")["edited"][0][-1])
        self.assertFalse(self.ask("rename","Projects/Day 1","Archive")["edited"][0][-1])
        self.assertEqual(self.copied("take","last","Documents","Projects/Archive","today.txt")["made"],[["today.txt"]])
        self.assertEqual(self.copied("give","last","Projects","Documents","today.txt")["made"],[["today.txt"]])
        self.assertNotIn("made",self.copied("copy","last","Projects/Archive","","Projects"))
        self.assertEqual((self.home/"Projects/today.txt").read_text(),"modified")

    def test_shared_trash_batch_and_restore(self):
        self.ask("mode","write","home")
        trash=self.own/"Trash"
        trash.mkdir()
        pairs=[]
        for i in range(15):
            name=f"Report {i}.csv"
            (self.home/"Downloads"/name).write_text(str(i))
            pairs+=["Downloads/"+name,name]
        def act(direction):return self.ask("trash",direction,*pairs)["trash"][0][1:]
        self.assertEqual(act("out"),["15",""])
        self.assertFalse(list((self.home/"Downloads").iterdir()))
        self.assertEqual(len(list(trash.iterdir())),15)
        conflict=self.home/pairs[-2]
        conflict.write_text("replacement")
        self.assertEqual(act("back")[0],"0")
        self.assertEqual(conflict.read_text(),"replacement")
        self.assertEqual(len(list(trash.iterdir())),15)
        conflict.unlink()
        self.assertEqual(act("back"),["15",""])
        real=v.rename
        def interrupted(fd,old,new,target):
            if old=="Report 8.csv" and os.path.samestat(os.fstat(target),trash.stat()):raise OSError(5,"test")
            return real(fd,old,new,target)
        with mock.patch.object(v,"rename",side_effect=interrupted):
            self.assertEqual(act("out")[0],"0")
        for i,file in enumerate(pairs[::2]):self.assertEqual((self.home/file).read_text(),str(i))
        self.assertFalse(list(trash.iterdir()))

    def test_shared_trash_refusals(self):
        trash=self.own/"Trash"
        trash.mkdir()
        def refused(*pairs):
            result=self.ask("trash","out",*pairs)["trash"][0]
            self.assertEqual(result[1],"0")
            self.assertTrue(result[2])
        for mode in ("off","read","write"):
            self.ask("mode",mode,"home" if mode!="write" else "")
            refused("Documents/Letter.txt","Letter.txt")
        self.ask("mode","write","home")
        (self.home/"Downloads/alias").symlink_to(self.home/"Documents/Letter.txt")
        for path in ("Documents","Downloads/alias","Documents/../Documents/Letter.txt","/Documents/Letter.txt",".ssh/id","Applications/Test"):
            refused(path,"new")
        for slot in ("..","../bad","x/y","","bad\x00"):refused("Documents/Letter.txt",slot)
        (trash/"Letter.txt").write_text("taken")
        refused("Documents/Letter.txt","Letter.txt")
        self.assertEqual((trash/"Letter.txt").read_text(),"taken")
        self.assertEqual((self.home/"Documents/Letter.txt").read_text(),"Dear all")
        folder=self.home/"Downloads/Reports"
        folder.mkdir()
        (folder/".hidden").touch()
        refused("Downloads/Reports","Reports")
        (folder/".hidden").unlink()
        (folder/"Table.csv").write_text("test")
        for verb in ("out","back"):
            self.assertEqual(self.ask("trash",verb,"Downloads/Reports","Reports")["trash"][0][1:],["1",""])
        self.assertEqual((folder/"Table.csv").read_text(),"test")

    def test_account_scope_stops_at_links_and_read_only(self):
        folder=self.home/"Projects"
        (folder/"Alias").symlink_to(self.home/".ssh")
        (folder/"Original.txt").write_text("keep")
        os.link(self.home/".ssh/id",folder/"Second.txt")
        self.ask("mode","write","home")
        self.assertEqual(self.names("Projects")[0],["Original.txt"])
        for path in ("Projects/../Bad","/Bad",".ssh/Bad","Projects/.hidden","Applications/Bad","Projects/Alias/Bad","Projects//Bad"):
            self.assertTrue(self.ask("mkdir",path)["edited"][0][-1],path)
        for path in ("Projects/Alias","Projects/Second.txt","Projects","Projects/../.ssh/id"):
            self.assertTrue(self.ask("rename",path,"Bad")["edited"][0][-1],path)
        self.assertFalse((self.home/".ssh/Bad").exists())
        for mode in ("read","off"):
            self.ask("mode",mode,"home")
            for args in (("mkdir","Projects/New"),("rename","Projects/Original.txt","Bad")):
                self.assertTrue(self.ask(*args)["edited"][0][-1])
            self.assertTrue(self.save("keep","new","Projects/Original.txt"))
            (self.own/v.HANDOVER).write_bytes(b"0\nnew")
            self.assertTrue(self.ask("create","Projects/test.txt")["saved"][0][-1])
            self.ask("copy","last","Projects","Documents","Letter.txt")
            self.assertFalse(self.c.job.made)
            self.assertFalse((folder/"New").exists() or (folder/"test.txt").exists())
            self.assertEqual((folder/"Original.txt").read_text(),"keep")

    def test_only_the_personal_folders_are_there(self):
        self.assertEqual(self.names("")[0], sorted(v.NAMES))
        for path in (".ssh", "Projects", "Documents/..", "Documents/../.ssh", "/etc", "Documents//", ".", "Documents/./x"):
            names, (shown, problem, left, reach) = self.names(path)
            self.assertEqual((names, shown, problem), ([], "", v.REFUSED), path)

    def test_links_hidden_files_and_second_names_are_left_out(self):
        docs = self.home/"Documents"
        (docs/"Out").symlink_to(self.home/".ssh")
        (docs/"id.txt").symlink_to(self.home/".ssh/id")
        os.link(self.home/".ssh/id", docs/"Second.txt")
        (docs/".hidden.txt").write_text("x")
        os.mkfifo(docs/"Pipe.txt")
        (docs/"Tab\there.txt").write_text("x")
        names, (_, problem, left, _) = self.names("Documents")
        self.assertEqual((names, problem, left), (["Letter.txt"], "", "5"))
        self.assertEqual(self.names("Documents/Out")[0], [])
        for name in ("id.txt", "Second.txt", ".hidden.txt", "Pipe.txt", "Out/id"):
            row = self.ask("look", "Documents/"+name)["look"][0]
            self.assertEqual(row[2], "", name)
            self.assertTrue(row[3], name)
            answer = self.copied("take", "last", "Documents", "Documents", name)
            self.assertNotIn("made", answer, name)
        self.assertEqual(list((self.own/"Documents").iterdir()), [])
        self.assertEqual(list((self.run/"look").iterdir()), [])

    def test_a_folder_of_the_six_that_is_a_link_stays_closed(self):
        (self.home/"Music").rmdir()
        (self.home/"Music").symlink_to(self.home/".ssh")
        self.assertNotIn("Music", self.names("")[0])
        self.assertEqual(self.names("Music")[0], [])

    def test_thumbnail_is_separate_from_quick_look_and_stops_with_sharing(self):
        from PIL import Image
        image=self.home/"Downloads/Photo.jpg"
        Image.new("RGB",(600,400),"teal").save(image,comment=b"not for preview")
        (image.parent/"Alias.jpg").symlink_to(image)
        self.ask("mode","read")
        self.ask("look","Documents/Letter.txt")
        before=list((self.run/"look").iterdir())
        for number,path in (("../1","Downloads/Photo.jpg"),("1","Downloads/Alias.jpg"),("1","Documents/Letter.txt")):
            self.ask("thumb",number,path)
        self.assertFalse(self.c.thumbs)
        self.ask("thumb","1","Downloads/Photo.jpg")
        file=self.run/"thumb-1.jpg"
        with Image.open(file) as small:self.assertEqual(small.size,(180,120))
        self.assertNotIn(b"not for preview",file.read_bytes())
        self.assertEqual(list((self.run/"look").iterdir()),before)
        self.ask("mode","off")
        self.assertFalse(file.exists())
        self.ask("thumb","2","Downloads/Photo.jpg")
        self.assertFalse(self.c.thumbs)

    def test_permissions_and_read_only_previews(self):
        folder=self.home/"Documents/Review"
        folder.mkdir(mode=0o700)
        self.names("Documents")
        rows=[line.split("\t") for line in (self.run/"list").read_text().splitlines()]
        row=next(r for r in rows if r[1]=="Review")
        self.assertEqual(row[4:],["1",str(0o700)])
        for name in ("Review.sh","Inventory.tsv","Report.CSV","Export.tab","Stock.psv","List.dsv"):
            p=folder/name
            p.write_text("sample\tdata\n")
            relative=str(p.relative_to(self.home))
            row=self.ask("look",relative)["look"][0]
            self.assertEqual(row[-1],"")
            self.assertEqual((self.run/"look"/row[2]).read_text(),p.read_text())
            self.assertTrue(self.ask("save",relative)["saved"][0][-1])
            self.assertEqual(p.read_text(),"sample\tdata\n")
        self.ask("mode","off")
        self.assertTrue(self.ask("look",relative)["look"][0][-1])

    def test_table_save_checks_permissions_and_original(self):
        for ext in v.TABLES:
            path="Documents/Data"+ext.upper()
            file=self.home/path
            file.write_text("Name,Age\nTuna,4")
            new="Name,Age\nTuna,5"
            file.chmod(0o700)
            self.assertEqual(self.save(file.read_text(),new,path),v.LOCKED)
            file.chmod(0o600)
            self.ask("mode","read")
            self.assertEqual(self.save(file.read_text(),new,path),v.REFUSED)
            self.ask("mode","write")
            self.assertEqual(self.save("stale",new,path),v.CHANGED)
            self.assertEqual(self.save(file.read_text(),new,path),"")
            self.assertEqual(file.read_text(),new)

    def test_permissions_are_changed_on_the_disk_or_refused(self):
        letter = self.home/"Documents/Letter.txt"
        bits = lambda path: path.stat().st_mode & 0o7777
        permit = lambda path, value: self.ask("permit", path, str(value))["permitted"][0][-1]
        letter.chmod(0o600)
        self.assertEqual((permit("Documents/Letter.txt", 0o640), bits(letter)), ("", 0o640))
        self.names("Documents")
        self.assertIn(["1", str(0o640)], [line.split("\t")[4:] for line in (self.run/"list").read_text().splitlines()])
        (self.home/"Documents/way.txt").symlink_to(self.home/".ssh/id")
        os.link(self.home/".ssh/id", self.home/"Documents/second.txt")
        secret = bits(self.home/".ssh/id")
        for path in ("Documents/way.txt", "Documents/second.txt", ".ssh/id", "Documents/../.ssh/id", ".ssh", "Projects", "Documents/none", ""):
            self.assertTrue(permit(path, 0o666), path)
        self.assertEqual(bits(self.home/".ssh/id"), secret)
        for value in ("0", str(0o066), str(0o1777), "-1", "x"):
            self.assertTrue(permit("Documents/Letter.txt", value), value)
        folder = self.home/"Documents/Team"
        folder.mkdir()
        folder.chmod(0o2700)
        self.assertEqual((permit("Documents/Team", 0o750), bits(folder)), ("", 0o2750))
        with mock.patch.object(v.os, "listxattr", return_value=["system.posix_acl_access"]):
            self.assertIn("setfacl", permit("Documents/Letter.txt", 0o600))
        with mock.patch.object(v.os, "chmod"):      # a disk that says yes and does nothing
            self.assertIn("doesn’t keep", permit("Documents/Letter.txt", 0o600))
        with mock.patch.object(v.os, "getuid", return_value=os.getuid()+1):
            self.assertIn("Another account", permit("Documents/Letter.txt", 0o600))
        self.assertEqual(bits(letter), 0o640)
        self.ask("mode", "read")
        self.assertEqual((permit("Documents/Letter.txt", 0o600), bits(letter)), (v.REFUSED, 0o640))

    def test_a_closed_folder_above_is_told(self):
        for path, value in ((self.home, 0o755), (self.home/"Documents", 0o755)):
            path.chmod(value)
        self.assertEqual(self.names("Documents")[1][-1], str(0o11))
        (self.home/"Documents").chmod(0o750)
        self.assertEqual(self.names("Documents")[1][-1], str(0o10))
        self.home.chmod(0o700)
        self.assertEqual(self.names("Documents")[1][-1], "0")

    def test_sony_raw_quick_look_uses_a_private_jpeg(self):
        from datetime import datetime
        from io import BytesIO
        from PIL import Image
        from test_camera_service import raw
        preview = BytesIO()
        Image.new("RGB", (900, 600), (200, 40, 40)).save(preview, "JPEG", comment=b"private")
        data = raw(datetime(2026, 12, 20), preview.getvalue(), turn=6)
        for command, base, name in (("look", self.home, "Pictures/Pair.ARW"), ("raw", self.own, "Pictures/Pair.arw")):
            path = base/name
            with path.open("wb") as file:
                file.write(data)
                file.truncate(55 << 20)
            before = path.stat()
            row = self.ask(command, name)["look"][0]
            self.assertEqual(row[-1], "")
            self.assertTrue(row[2].endswith(".jpg"))
            with Image.open(self.run/"look"/row[2]) as image:
                self.assertEqual((image.format, image.size), ("JPEG", (600, 900)))
                self.assertNotIn("comment", image.info)
            self.assertEqual(path.stat().st_mtime_ns, before.st_mtime_ns)
            with path.open("rb") as file:
                self.assertEqual(file.read(len(data)), data)
            self.ask("mode", "off")
            self.assertFalse(list((self.run/"look").iterdir()))
            self.assertTrue(self.ask("look", "Pictures/Pair.ARW")["look"][0][-1])
        self.assertTrue(self.ask("raw", "Documents/Letter.txt")["look"][0][-1])
        (self.own/"Pictures/Link.arw").symlink_to(self.home/"Pictures/Pair.ARW")
        self.assertTrue(self.ask("raw", "Pictures/Link.arw")["look"][0][-1])
        (self.own/"Pictures/Bad.arw").write_bytes(b"damaged")
        self.assertIn("Sony RAW", self.ask("raw", "Pictures/Bad.arw")["look"][0][-1])

    def test_a_look_is_a_private_copy(self):
        row = self.ask("look", "Documents/Letter.txt")["look"][0]
        self.assertEqual(row, ["1", "Documents/Letter.txt", "1.txt", ""])
        self.assertEqual((self.run/"look/1.txt").read_text(), "Dear all")
        (self.home/"Documents/Big.txt").write_bytes(b"x"*(v.TEXT+1))
        self.assertIn("too large", self.ask("look", "Documents/Big.txt")["look"][0][3])
        (self.home/"Documents/Film.mkv").write_bytes(b"x")
        self.assertTrue(self.ask("look", "Documents/Film.mkv")["look"][0][3])
        self.assertEqual(list((self.run/"look").iterdir()), [], "only the last one is kept")

    def test_take_copies_a_folder_without_what_is_hidden(self):
        folder = self.home/"Pictures/Trip"
        (folder/"Day 1").mkdir(parents=True)
        (folder/"Day 1/a.png").write_bytes(b"\x89PNG"*400000)
        (folder/".git").mkdir()
        (folder/"link").symlink_to(self.home/".ssh")
        os.utime(folder/"Day 1/a.png", (1000, 1000))
        answer = self.copied("take", "last", "Pictures", "Pictures", "Trip")
        self.assertEqual(answer["made"], [["Trip"]])
        self.assertEqual(answer["job"][0][1:4], ["done", "1600000", "1600000"])
        self.assertIn("2 hidden", answer["job"][0][4])
        new = self.own/"Pictures/Trip"
        self.assertEqual(sorted(str(p.relative_to(new)) for p in new.rglob("*")), ["Day 1", "Day 1/a.png"])
        self.assertEqual((new/"Day 1/a.png").read_bytes(), (folder/"Day 1/a.png").read_bytes())
        self.assertEqual((new/"Day 1/a.png").stat().st_mtime, 1000)
        self.assertEqual((new/"Day 1/a.png").stat().st_mode & 0o777, 0o600)

    def save(self, old, new, path="Documents/Letter.txt"):
        (self.own/v.HANDOVER).write_bytes(b"%d\n" % len(old.encode())+old.encode()+new.encode())
        return self.ask("save", path)["saved"][0][1]

    def test_a_text_is_saved_into_the_file_itself(self):
        letter = self.home/"Documents/Letter.txt"
        letter.chmod(0o640)
        self.assertEqual(self.save("Dear all", "Dear ü\nall\n"), "")
        self.assertEqual((letter.read_text(), letter.stat().st_mode & 0o777), ("Dear ü\nall\n", 0o640))
        self.assertEqual([p.name for p in (self.home/"Documents").iterdir()], ["Letter.txt"])
        self.assertFalse((self.own/v.HANDOVER).exists())
        self.assertEqual(self.save("Dear ü\nall\n", ""), "")
        self.assertEqual(letter.read_text(), "")

    def test_a_save_never_loses_what_another_program_wrote(self):
        letter = self.home/"Documents/Letter.txt"
        letter.write_text("From elsewhere")
        self.assertEqual(self.save("Dear all", "Mine"), v.CHANGED)
        letter.write_text("Dear alX")
        self.assertEqual(self.save("Dear all", "Mine"), v.CHANGED)
        self.assertEqual(letter.read_text(), "Dear alX")
        letter.unlink()
        self.assertEqual(self.save("Dear all", "Mine"), v.MISSING)
        self.assertEqual(list((self.home/"Documents").iterdir()), [])

    def test_what_can_not_be_saved(self):
        docs, letter = self.home/"Documents", self.home/"Documents/Letter.txt"
        (docs/"link.txt").symlink_to(self.home/".ssh/id")
        os.link(self.home/".ssh/id", docs/"second.txt")
        (docs/"run.sh").write_text("secret")
        for name in ("Documents/link.txt", "Documents/second.txt", "Documents/run.sh", ".ssh/id", "Letter.txt", "Documents/../.ssh/id"):
            self.assertTrue(self.save("secret", "x", name), name)
        self.assertEqual((self.home/".ssh/id").read_text(), "secret")
        self.assertEqual((docs/"run.sh").read_text(), "secret")
        letter.chmod(0o400)
        self.assertEqual(self.save("Dear all", "x"), v.LOCKED)
        letter.chmod(0o600)
        self.assertTrue(self.save("Dear all", "x"*(v.TEXT+1)))
        (self.own/v.HANDOVER).write_bytes(b"99\nDear all")
        self.assertTrue(self.ask("save", "Documents/Letter.txt")["saved"][0][1])
        self.assertTrue(self.ask("save", "Documents/Letter.txt")["saved"][0][1], "without a text")
        for mode in ("read", "off"):
            self.ask("mode", mode)
            self.assertEqual(self.save("Dear all", "x"), v.REFUSED)
        self.assertEqual(letter.read_text(), "Dear all")

    def test_a_new_file_is_told_once(self):
        self.assertIsNone(self.c.timeout())
        self.ask("list", "Documents")
        self.assertEqual(self.c.timeout(), v.EVERY)
        self.assertIsNone(self.c.handle(b"timeout", lambda: False))
        (self.home/"Documents/New.txt").write_text("x")
        self.assertEqual(self.rows(self.c.handle(b"timeout", lambda: False))["changed"], [["Documents"]])
        self.assertIsNone(self.c.handle(b"timeout", lambda: False))
        self.assertNotIn("changed", self.ask("list", "Documents"))
        for n in range(v.WATCHED+4):
            (self.home/f"Music/{n}").mkdir()
            self.ask("list", f"Music/{n}")
        self.assertEqual(len(self.c.watched), v.WATCHED)
        self.assertIn("Documents", self.c.watched)
        self.ask("mode", "off")
        self.assertIsNone(self.c.timeout())

    def test_give_never_replaces(self):
        (self.own/"Documents/Letter.txt").write_text("from Native")
        for expected in ("Letter 2.txt", "Letter 3.txt"):
            answer = self.copied("give", "last", "Documents", "Documents", "Letter.txt")
            self.assertEqual(answer["made"], [[expected]])
            self.assertEqual((self.home/"Documents"/expected).read_text(), "from Native")
        self.assertEqual((self.home/"Documents/Letter.txt").read_text(), "Dear all")
        self.assertEqual(sorted(p.name for p in (self.home/"Documents").iterdir()), ["Letter 2.txt", "Letter 3.txt", "Letter.txt"])

    def test_an_empty_folder_with_the_name_stays(self):
        (self.own/"Documents/Box").mkdir()
        (self.own/"Documents/Box/in.txt").write_text("x")
        (self.home/"Documents/Box").mkdir()
        self.assertEqual(self.copied("give", "last", "Documents", "Documents", "Box")["made"], [["Box 2"]])
        self.assertEqual(list((self.home/"Documents/Box").iterdir()), [])

    def test_what_is_given_must_be_natives_and_go_to_the_six(self):
        (self.own/"Preferences.txt").write_text("private")
        (self.own/"Documents/a.txt").write_text("a")
        for target, source, name in (("Documents", "", "Preferences.txt"), ("Documents", "Preferences", "a"), (".ssh", "Documents", "a.txt"),
                                     ("Projects", "Documents", "a.txt"), ("Documents/..", "Documents", "a.txt"), ("Documents", "Documents", "../Preferences.txt")):
            answer = self.copied("give", "last", target, source, name)
            self.assertNotIn("made", answer, (target, source, name))
            self.assertTrue(answer["job"][0][4])
        self.assertEqual([p.name for p in (self.home/"Documents").iterdir()], ["Letter.txt"])

    def test_the_switch(self):
        (self.own/"Documents/a.txt").write_text("a")
        self.ask("mode", "read")
        self.ask("give", "last", "Documents", "Documents", "a.txt")
        self.assertFalse((self.home/"Documents/a.txt").exists())
        self.assertEqual(self.copied("take", "last", "Documents", "Documents", "Letter.txt")["made"], [["Letter.txt"]])
        self.ask("look", "Documents/Letter.txt")
        self.ask("mode", "off")
        self.assertEqual(list((self.run/"look").iterdir()), [])
        self.assertEqual(self.names("Documents")[0], [])
        self.assertEqual(self.ask("look", "Documents/Letter.txt")["look"][0][2], "")
        self.ask("take", "last", "Desktop", "Documents", "Letter.txt")
        self.assertFalse((self.own/"Desktop/Letter.txt").exists())
        self.assertEqual(self.ask("mode", "everything")["state"][0][1], "off")

    def test_it_is_off_until_native_speaks(self):
        c = v.Controller(self.home, there=True)
        self.assertEqual(self.rows(c.status())["state"], [["0", "off", "1"]])

    def test_names_can_come_in_several_requests(self):
        for name in ("a.txt", "b.txt"):
            (self.home/"Desktop"/name).write_text(name)
        self.assertNotIn("job", self.ask("take", "more", "Desktop", "Desktop", "a.txt"))
        answer = self.copied("take", "last", "Desktop", "Desktop", "b.txt")
        self.assertEqual(answer["made"], [["a.txt"], ["b.txt"]])

    def test_a_copy_that_is_stopped_or_fails_leaves_nothing(self):
        (self.own/"Documents/Big.txt").write_bytes(b"x"*(3*v.PIECE))
        whole = os.write

        def slow(fd, data):
            self.c.job.stopped.set()
            return whole(fd, data)
        with mock.patch.object(v.os, "write", slow):
            self.assertNotIn("made", self.copied("give", "last", "Documents", "Documents", "Big.txt"))
        with mock.patch.object(v.os, "write", side_effect=OSError(28, "full")):
            answer = self.copied("give", "last", "Documents", "Documents", "Big.txt")
        self.assertIn(v.SPACE, answer["job"][0][4])
        self.assertEqual([p.name for p in (self.home/"Documents").iterdir()], ["Letter.txt"])

    def test_changed_input_never_publishes_a_short_or_mixed_copy(self):
        for action in ("truncate", "grow", "edit", "replace", "sibling", "destination"):
            with self.subTest(action=action), tempfile.TemporaryDirectory() as location:
                root = Path(location)
                folder = root/"Documents/Box"
                target = root/"Desktop"
                folder.mkdir(parents=True)
                target.mkdir()
                source = folder/"Big.txt"
                source.write_bytes(b"x"*(3*v.PIECE))
                place = v.Place(root, v.OWN, (0o600, 0o700))

                def mutate():
                    if not job.running or job.done != v.PIECE:
                        return
                    if action == "truncate":
                        source.write_bytes(b"")
                    elif action == "grow":
                        with source.open("ab") as f:
                            f.write(b"extra")
                    elif action == "edit":
                        source.write_bytes(b"y"*(3*v.PIECE))
                        os.utime(source, (1, 1))
                    elif action == "replace":
                        new = root/"elsewhere"
                        new.write_bytes(source.read_bytes())
                        new.replace(source)
                    elif action == "sibling":
                        (folder/"New.txt").touch()
                    else:
                        target.rename(root/"Old")
                        target.mkdir()

                job = v.Copy(place, place, "Desktop", [("Documents", "Box")], mutate)
                job.run()
                self.assertIn(v.CHANGED, job.note)
                self.assertLessEqual(job.done, job.total)
                self.assertEqual(job.made, [])
                self.assertEqual(list(target.iterdir()), [])
                if (root/"Old").exists():
                    self.assertEqual(list((root/"Old").iterdir()), [])

    def test_writeback_failure_cleans_staging_and_preserves_prior_items(self):
        (self.own/"Documents/One").write_bytes(b"first")
        (self.own/"Documents/Two").write_bytes(b"second")
        sync = os.fsync
        def fail_second(fd):
            if os.fstat(fd).st_size == 6:
                raise OSError(28, "full")
            sync(fd)
        with mock.patch.object(v.os, "fsync", fail_second):
            reply = self.copied("give", "last", "Desktop", "Documents", "One", "Two")
        self.assertEqual(reply.get("made"), [["One"]])
        self.assertIn(v.SPACE, reply["job"][0][4])
        self.assertEqual([p.name for p in (self.home/"Desktop").iterdir()], ["One"])
        self.assertEqual((self.home/"Desktop/One").read_bytes(), b"first")

    def test_late_directory_failure_reports_the_committed_file(self):
        sync = os.fsync
        def fail_directory(fd):
            if v.stat.S_ISDIR(os.fstat(fd).st_mode):
                raise OSError(5, "I/O")
            sync(fd)
        with mock.patch.object(v.os, "fsync", fail_directory):
            reply = self.copied("take", "last", "Desktop", "Documents", "Letter.txt")
        self.assertEqual(reply.get("made"), [["Letter.txt"]])
        self.assertIn("Keep the original", reply["job"][0][4])
        self.assertEqual((self.own/"Desktop/Letter.txt").read_text(), "Dear all")

    def test_staging_collision_does_not_erase_someone_elses_file(self):
        collision = self.own/"Desktop/.copy-fixed"
        collision.write_text("keep")
        with mock.patch.object(v.secrets, "token_hex", return_value="fixed"):
            answer = self.copied("take", "last", "Desktop", "Documents", "Letter.txt")
        self.assertNotIn("made", answer)
        self.assertEqual(collision.read_text(), "keep")

    def test_damaged_requests_change_nothing(self):
        for packet in (b"", b"\xff", b"list", b"delete\tDocuments/Letter.txt", b"give\tlast\tDocuments", b"take\tnow\tDocuments\tDocuments\tLetter.txt"):
            self.assertIn("state", self.rows(self.c.handle(packet, lambda: False)))
        self.assertEqual((self.home/"Documents/Letter.txt").read_text(), "Dear all")
        self.assertIsNone(self.c.handle(b"timeout", lambda: False))

    def test_a_large_folder_gives_a_bounded_list(self):
        with mock.patch.object(v, "ROWS", 10):
            for n in range(15):
                (self.home/"Downloads"/f"{n:02}.txt").touch()
            names, (_, _, left, _) = self.names("Downloads")
        self.assertEqual((len(names), left), (10, "5"))

    def test_long_names_keep_their_ending(self):
        name = "é"*108+".txt"
        self.assertTrue(v.valid(name))
        new = v.numbered(name, 2, False)
        self.assertTrue(v.valid(new) and new.endswith(" 2.txt"))

    def test_through_the_channel(self):
        """The same as Native does it: a line into the pipe, and the answer appears as a file."""
        from host.core import settings_channel
        c, command = v.Controller(self.home, there=True), ["--"]
        with settings_channel.channel(command, "variants", c):
            place = Path(command[command.index("/run/variants")-1])
            for n, words in enumerate(("mode\tread", "list\tDocuments"), 1):
                fd = os.open(place/"request", os.O_WRONLY | os.O_NONBLOCK)
                os.write(fd, words.encode())
                os.close(fd)
                until = time.monotonic()+5
                while time.monotonic() < until and not (place/"status").exists() or f"state\t{n}\t" not in (place/"status").read_text():
                    time.sleep(.02)
            self.assertIn("Letter.txt", (place/"list").read_text())
        self.assertFalse(place.exists())
