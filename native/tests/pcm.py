"""Compare the packaged PCM kernel with the source-only Player, without an audio server."""
import array
from pathlib import Path
import random
import sys
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import media_service as m

kernel=m.pcm_kernel(Path(sys.argv[1]).resolve().parent)
assert kernel is not None
rng=random.Random(172)
blocks=[rng.randbytes(2*n) for n in (0,1,2,46,47,48,49,95,96,97,930,1918,1920)]
blocks.append(array.array('h',[-32768,32767,-1,1]*480).tobytes())
for volume in (0,1,19,33,50,80,99,100):
    with patch.object(m,"pcm_kernel",return_value=None):
        expected=[m.samples(block,volume) for block in blocks]
    with patch.object(m,"pcm_kernel",return_value=kernel):
        for block,ref in zip(blocks,expected):
            assert m.samples(block,volume)==ref,(volume,len(block))
        try:m.samples(b"x",80)
        except ValueError:pass
        else:raise AssertionError("partial s16 sample")
print("Player PCM and levels match source-only output at full and partial sizes.")

import math
mix=m.mix_kernel(Path(sys.argv[1]).resolve().parent)
assert mix is not None
with patch.object(m,"mix_kernel",return_value=mix):
    flat=m.Mixer((0,0,0,0))
    for vol in (0,40,80,100):
        for block in blocks:
            if len(block)%4==0:assert flat.render(block,vol)==m.samples(block,vol)
    for pan,expected in ((-100,[32700,0]),(100,[0,-32700])):
        mixer=m.Mixer((pan,0,0,0))
        data=mixer.render(array.array("h",[32700,-32700]*480).tobytes(),100)[0]
        assert array.array("h",data).tolist()==expected*480
        assert mixer.peaks==tuple(abs(x)//327 for x in expected)
    for hz,band in [(50,1),(1000,2),(12000,3)]:
        wave=array.array("h",[int(2000*math.sin(i*2*math.pi*hz/48000)) for i in range(4800) for _ in (0,1)])
        for db in (-9,9):
            controls=[0]*4
            controls[band]=db
            mixer=m.Mixer(controls)
            pcm=wave.tobytes()
            result=mixer.render(pcm,100)[0]
            split=m.Mixer(controls)
            assert result==b"".join(split.render(pcm[i:i+1920],100)[0] for i in range(0,len(pcm),1920))
            peak=max(array.array("h",result)[400:])
            assert peak<1300 if db<0 else peak>4000,(hz,db,peak)
    boosted=m.Mixer((0,12,12,12))
    assert array.array("h",boosted.render(blocks[-1],100)[0])[:2].tolist()==[-32768,32767]
print("Player flat equivalence, balance, band response, peak meters, block continuity and saturation passed.")
