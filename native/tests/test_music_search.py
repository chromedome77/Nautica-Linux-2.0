from pathlib import Path
import sys,tempfile,unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import music_search as music


class Music(unittest.TestCase):
    def test_search_and_preview(self):
        key="abc12345_X-"
        row={"videoId":key,"title":{"runs":[{"text":"A\tname\nwith\x1ebreaks"}]},"ownerText":{"simpleText":"Studio"}}
        data={"contents":[{"videoRenderer":r} for r in [row,row,dict(row,videoId="../bad")]]}
        specs={"videoDetails":{"videoId":key},"streamingData":{"adaptiveFormats":[
            {"mimeType":'audio/webm; codecs="opus"',"bitrate":160000,"audioSampleRate":"48000"},
            {"mimeType":'video/mp4; codecs="avc1.4d"',"height":1080,"fps":30}]}}
        with tempfile.TemporaryDirectory() as tmp,patch.object(music,"initial",side_effect=[data,specs]),patch.object(music,"fetch",return_value=b"\xff\xd8\xff") as request:
            c=music.Controller()
            c.open(Path(tmp))
            self.assertEqual(c.handle(b"1\tsearch\tStudio"),"1\tlist\n"+key+"\tA name with breaks\tStudio\t\t\t\n")
            self.assertEqual(c.handle(b"2\tpreview\totherITEM12"),"2\tfailed\n")
            request.assert_not_called()
            self.assertEqual(c.handle(b"3\tpreview\tabc12345_X-"),f"3\tdetail\t{key}\tOpus · 160 kb/s · 48 kHz\t1080p · 30 fps · H.264\t{key}\n")
            self.assertEqual(request.call_args.args[:2],("i.ytimg.com","/vi/"+key+"/mqdefault.jpg"))
            self.assertIsNone(c.handle(b"4\tclear\t"))
            self.assertFalse(list(Path(tmp).iterdir()) or c.items)

    def test_failure(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(music,"fetch",side_effect=OSError):
            c=music.Controller()
            c.open(Path(tmp))
            self.assertEqual(c.handle(b"5\tsearch\tStudy"),"5\tfailed\n")
            self.assertEqual(music.formats({}),("",""))


if __name__=="__main__":unittest.main()
