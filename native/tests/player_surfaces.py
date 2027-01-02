"""NVIDIA integration check, private synthetic files only. Pass a package or native directory."""
import os,select,shutil,socket,subprocess,sys,tempfile,time
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,sys.argv[1])
import naut
from host.media import media_service as m, video_surface as v


def movie(path,width,height):
    subprocess.run(["ffmpeg","-v","error","-nostdin","-f","lavfi","-i",f"testsrc2=s={width}x{height}:r=30:d=7",
        "-f","lavfi","-i","anullsrc=r=48000:d=7","-pix_fmt","yuv420p","-c:v","libx264","-colorspace","bt709",
        "-threads","6","-preset","ultrafast","-g","30","-c:a","aac",path],check=True)


def receive(client,accept=True):
    assert select.select([client],[],[],2)[0],"no GPU frame"
    data,fds,flags,_=socket.recv_fds(client,v.FRAME.size,2,socket.MSG_CMSG_CLOEXEC)
    try:
        pts=v.validate(data,fds,flags)
        assert v.FRAME.unpack(data)[1:3]==(3840,2160)
        assert not (root/"frame").exists() or (root/"frame").stat().st_size<=m.SIZE
        client.sendall(data[-4:] if accept else bytes(4))
        return pts
    finally:
        for fd in fds:os.close(fd)


def cpu():
    start=time.monotonic()
    while time.monotonic()-start<2:
        status=player.handle(b"timeout")
        if status and status.endswith("\tvideo\n") and (n:=int(status.split("\t")[3]))>0:
            assert (root/("video"+str(n%3))).stat().st_size==m.SIZE
            return
        time.sleep(.002)
    raise AssertionError("CPU frame timeout")


with tempfile.TemporaryDirectory(dir="/dev/shm") as folder,patch.dict(os.environ,HOME=folder,PACIFIC_TEST="1"):
    root=Path(folder)
    videos=root/".local/share/pacific-native/Videos"
    videos.mkdir(parents=True)
    movie(videos/"Study.mp4",3840,2160)
    movie(videos/"Small.mp4",960,540)
    player=m.Controller()
    player.open(root)
    assert player.surfaces,"Requires a render device and VA-API driver"
    try:
        with socket.socket(socket.AF_UNIX,socket.SOCK_SEQPACKET) as client:
            client.connect(str(root/"surfaces"))
            t=time.monotonic()
            assert player.handle(b"playVideo\tVideos/Study.mp4").startswith("playing")
            cpu()
            print("CPU first frame ms",round((time.monotonic()-t)*1000,1))
            assert player.playing.hardware
            pts=receive(client)
            print("First DMA-BUF ms",round((time.monotonic()-t)*1000,1))
            times=[pts]+[receive(client) for i in range(35)]
            assert all(a<b for a,b in zip(times,times[1:])),times
            assert player.handle(b"timeout").endswith("\tsurface\n")
            print("GPU frames",len(times),"media seconds",round(times[-1]-times[0],3))
            assert player.handle(b"pause").startswith("paused")
            time.sleep(.15)
            assert player.handle(b"resume").startswith("playing")
            assert receive(client)>times[-1]
            receive(client,False)
            cpu()
            assert player.playing.hardware is None
            print("Rejected surface returned to CPU")
            assert player.handle(b"pause").startswith("paused")
            assert player.handle(b"seek\t1800").startswith("paused\t1800\t")
            cpu()
            assert player.handle(b"resume").startswith("playing")
            assert receive(client)>=1.8
            assert player.handle(b"stop")=="stopped\n"
            assert not list(root.glob("video*"))
        with socket.socket(socket.AF_UNIX,socket.SOCK_SEQPACKET) as client:
            client.connect(str(root/"surfaces"))
            assert player.handle(b"playVideo\tVideos/Small.mp4").startswith("playing")
            assert not player.playing.hardware
            cpu()
            player.handle(b"stop")
        assert player.handle(b"play\tVideos/Study.mp4").startswith("playing")
        assert not player.playing.hardware
        cpu()
        print("Small source, CPU-only client, paused seek, resume and cleanup passed")
    finally:
        player.close()
        player.finish()
