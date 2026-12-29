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
