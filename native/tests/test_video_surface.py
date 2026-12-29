import json
import os
from pathlib import Path
import socket
import struct
import sys
import unittest
from unittest.mock import Mock,call,patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import media_service as media,video_surface as surface


VIDEO=dict(codec_type="video",width=2560,height=1440,codec_name="h264",pix_fmt="yuv420p")
RENDER=Path("/dev/dri/renderD129")


class Selection(unittest.TestCase):
    def test_opt_out_skips_device_discovery(self):
        with patch.dict(os.environ,PACIFIC_VIDEO_CPU="1"),patch.object(Path,"glob") as scan:
            self.assertIsNone(surface.device())
            scan.assert_not_called()

    @patch.dict(os.environ,PACIFIC_VIDEO_CPU="0")
    def test_only_accessible_nvidia_render_node_with_driver(self):
        nodes=[RENDER.with_name(f"renderD{i}") for i in range(126,130)]
        with (patch.object(Path,"glob",autospec=True,return_value=nodes[::-1]) as scan,
              patch.object(Path,"is_char_device",autospec=True,side_effect=lambda p:p!=nodes[0]),
              patch.object(os,"access",side_effect=lambda p,mode:p!=nodes[1] and mode==os.R_OK|os.W_OK),
              patch.object(Path,"read_text",autospec=True) as vendor,
              patch.object(Path,"is_file",autospec=True) as driver):
            vendor.side_effect=[OSError(),"0x10de\n"]
            driver.return_value=True
            self.assertEqual(surface.device(),RENDER)
            scan.assert_called_once_with(Path("/dev/dri"),"renderD[0-9]*")
            self.assertEqual(vendor.call_args_list,[call(Path("/sys/class/drm")/node.name/"device/vendor") for node in nodes[2:]])
            driver.assert_called_once_with(Path("/usr/lib/dri/nvidia_drv_video.so"))
            vendor.side_effect=None
            vendor.return_value="0x8086"
            self.assertIsNone(surface.device())
            vendor.return_value="0x10de"
            driver.return_value=False
            self.assertIsNone(surface.device())

    def test_progressive_square_pixel_video(self):
        for codec in ("h264","hevc","vp9","av1"):
            with self.subTest(codec=codec):
                self.assertTrue(surface.eligible(dict(VIDEO,codec_name=codec),3))
        self.assertTrue(surface.eligible(dict(VIDEO,width=4096,height=2160,pix_fmt="yuvj420p",
                field_order="progressive",sample_aspect_ratio="1:1"),10))

    def test_cpu_fallback(self):
        self.assertFalse(surface.eligible(VIDEO,2.999))
        for changes in (dict(width=1920,height=1080),dict(width=4098),dict(height=4098),
                        dict(width=2561),dict(height=1441),dict(width="2560"),dict(height=None),
                        dict(codec_name="mpeg4"),dict(pix_fmt="yuv420p10le"),dict(pix_fmt="yuv422p"),
                        dict(sample_aspect_ratio="4:3"),dict(field_order="tt"),
                        dict(side_data_list=[{"rotation":90}])):
            with self.subTest(changes=changes):
                self.assertFalse(surface.eligible(VIDEO|changes,10))

    @patch.object(media,"executable",return_value="/usr/bin/bwrap")
    @patch.object(media.subprocess,"check_output")
    def test_probe_ignores_cover_art_and_requires_one_video_track(self,probe,executable):
        cover=dict(VIDEO,disposition={"attached_pic":1})
        audio=dict(codec_type="audio",channels=2)
        for tracks,eligible in (([cover,audio],False),([cover,audio,VIDEO],True),([VIDEO,VIDEO],False)):
            with self.subTest(tracks=tracks):
                probe.return_value=json.dumps(dict(streams=tracks,format=dict(duration="8.25"))).encode()
                info={}
                _,duration,_=media.probe(42,info)
                self.assertEqual(surface.eligible(info,duration),eligible)

    @patch.object(media,"executable",return_value="/usr/bin/bwrap")
    def test_worker_keeps_decoder_sandbox(self,executable):
        sandbox=media.isolate()
        worker=Path("/package/pacific-video")
        with patch.object(Path,"exists",return_value=False):
            args=surface.command(sandbox.copy(),worker,RENDER,1.2346)
        self.assertEqual(args[:len(sandbox)],sandbox)
        for flag in ("--unshare-net","--clearenv","--disable-userns","--cap-drop"):
            self.assertIn(flag,sandbox)
        self.assertEqual(args[-4:],["--","/video",str(RENDER),"1235"])
        extra=args[len(sandbox):-4]
        self.assertEqual(extra[3:5],["--tmpfs","/tmp"])
        del extra[3:5]
        self.assertCountEqual([tuple(extra[i:i+3]) for i in range(0,len(extra),3)],[
            ("--dev-bind",str(RENDER),str(RENDER)),("--ro-bind",str(worker),"/video"),
            ("--setenv","LIBVA_DRIVER_NAME","nvidia"),("--setenv","NVD_BACKEND","direct"),
            *(("--ro-bind",p,p) for p in ("/sys/devices/system/cpu","/sys/devices/system/node","/sys/module/nvidia_uvm"))])


class Frame(unittest.TestCase):
    # The worker sends sixteen little-endian words. The last row need not include alignment padding.
    words=(1250,2560,1440,1,0,2688,0,0,0,2688,128,0,0,0,0,0)
    packet=struct.pack("<16I",*words)
    fds=[51,52]

    def setUp(self):
        self.link=self.enterContext(patch.object(os,"readlink",return_value="/dmabuf:video"))
        self.sizes={51:1439*2688+2560,52:128+719*2688+2560}
        self.enterContext(patch.object(os,"fstat",side_effect=lambda fd:Mock(st_size=self.sizes[fd])))

    def test_planes_must_fit_even_the_last_visible_byte(self):
        self.assertEqual(surface.validate(self.packet,self.fds,0),1.25)
        for fd in self.fds:
            with self.subTest(fd=fd),patch.dict(self.sizes,{fd:self.sizes[fd]-1}):
                self.assertRaises(ValueError,surface.validate,self.packet,self.fds,0)

    def test_each_descriptor_must_be_a_dma_buffer(self):
        for target in ("/tmp/file","pipe:[12]","socket:[12]","/memfd:video (deleted)","/dmabuf-fake"):
            for index in (0,1):
                with self.subTest(target=target,index=index):
                    links=["/dmabuf:video"]*2
                    links[index]=target
                    self.link.side_effect=links
                    self.assertRaises(ValueError,surface.validate,self.packet,self.fds,0)

    def test_exact_header_and_descriptor_count_before_use(self):
        for body in (b"",self.packet[:-1],self.packet+b"x"):
            self.assertRaises(ValueError,surface.validate,body,self.fds,0)
        for fds in ([],[51],[51,52,53]):
            self.assertRaises(ValueError,surface.validate,self.packet,fds,0)
        for flag in (socket.MSG_CTRUNC,socket.MSG_TRUNC):
            self.assertRaises(ValueError,surface.validate,self.packet,self.fds,flag)
        self.link.assert_not_called()

    def test_invalid_shape_color_and_plane_layout(self):
        for index,value in ((1,0),(1,2559),(2,1439),(2,4098),(3,2),(4,2),
                            (5,2559),(9,2559),(5,65537),(6,128*1024**2+1),(10,128*1024**2+1)):
            with self.subTest(index=index,value=value):
                words=list(self.words)
                words[index]=value
                self.assertRaises(ValueError,surface.validate,struct.pack("<16I",*words),self.fds,0)

    def test_rejected_packet_releases_both_descriptors_without_presentation(self):
        decoder=surface.Decoder.__new__(surface.Decoder)
        decoder.socket=Mock()
        decoder.display=Mock()
        player=Mock()
        player.cancel.is_set.return_value=False
        with patch.object(socket,"recv_fds",return_value=(self.packet[:-1],self.fds,0,None)),patch.object(os,"close") as close:
            self.assertRaises(ValueError,decoder.play,player,0,Mock())
            self.assertEqual(close.call_args_list,[call(fd) for fd in self.fds])
        decoder.display.present.assert_not_called()
        decoder.socket.sendall.assert_not_called()
