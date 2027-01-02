"""Compare time to RGB in Player's format on CPU and on an NVIDIA card with CUDA-enabled FFmpeg.
Only synthetic inputs. No media library access or graphics devices in the production decoder.
"""
from pathlib import Path
import random,statistics,subprocess as sp,tempfile,time

methods={
    "CPU 2":(["-threads","2"],"fps=24,scale=960:540"),
    "CPU 4":(["-threads","4"],"fps=24,scale=960:540"),
    "NVDEC":(["-hwaccel","cuda","-hwaccel_output_format","cuda"],"scale_cuda=960:540,hwdownload,format=nv12,fps=24")
}
frame=960*540*3
with tempfile.TemporaryDirectory() as tmp:
    study=Path(tmp)/"study.mp4"
    for size in ("1920x1080","3840x2160"):
        sp.run(["ffmpeg","-nostdin","-v","error","-y","-f","lavfi","-i","testsrc2=s="+size+":r=24:d=4",
                "-c:v","libx264","-preset","ultrafast","-threads","4","-g","24",study],check=True)
        rows={k:[] for k in methods}
        for i in range(5):
            order=list(methods)
            random.Random(i).shuffle(order)
            for key in order:
                acc,scale=methods[key]
                start=time.perf_counter()
                with sp.Popen(["ffmpeg","-v","error","-nostdin",*acc,"-filter_threads","1","-i",study,"-an",
                        "-vf",scale,"-pix_fmt","rgb24","-f","rawvideo","pipe:1"],stdout=sp.PIPE) as proc:
                    n=len(proc.stdout.read(frame))
                    first=time.perf_counter()
                    while block:=proc.stdout.read(262144):n+=len(block)
                    assert proc.wait()==0 and n==96*frame,key
                    rows[key].append(((first-start)*1000,(time.perf_counter()-start)*1000))
        for key,values in rows.items():
            print(size,key,"median ms first / all frames",*[round(statistics.median(t),2) for t in zip(*values)])
