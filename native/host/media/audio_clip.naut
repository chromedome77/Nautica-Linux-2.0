"""Recorder's edit format is 48 kHz stereo S16LE. Only the offline decoder handles arbitrary input."""
import asyncio
from io import BytesIO
import struct
import subprocess
import wave

from host.media import media_service

MS = 192
LIMIT = 300_000 * MS
WAV, OGG, NATIVE = "audio/wav", "audio/ogg", "application/vnd.pacific.uti;id=org.pacific.audio-clip"
FORMATS = {"com.microsoft.waveform-audio":WAV, "org.xiph.ogg-audio":OGG, "public.mp3":"audio/mpeg",
           "org.xiph.flac":"audio/flac", "org.pacific.audio-clip":NATIVE}
TYPES = (*FORMATS.values(),"audio/x-wav","audio/wave","audio/vnd.wave","audio/x-flac")
HEADER = b"PacificAudio\x01"


def wav(pcm):
    if not 0 < len(pcm) <= LIMIT or len(pcm)%4:
        raise ValueError
    out = BytesIO()
    with wave.open(out,"wb") as file:
        file.setparams((2,2,48000,0,"NONE",""))
        file.writeframes(pcm)
    return out.getvalue()


def canonical(data):
    return (44 < len(data) <= LIMIT+44 and not len(data)%4 and data[:4]==b"RIFF"
            and data[8:40]==b"WAVEfmt "+struct.pack("<IHHIIHH",16,1,2,48000,192000,4,16)+b"data"
            and int.from_bytes(data[40:44],"little")==len(data)-44)


def convert(data, compress=False):
    command=media_service.decoder(pipe=True)+["-nostdin","-threads","2"]
    if compress:command+=["-f","wav"]
    command+=["-i","pipe:0","-map","0:a:0","-vn","-sn","-dn","-ar","48000","-ac","2","-t","300.01"]
    command+=["-c:a","libopus","-b:a","96k","-f","ogg"] if compress else ["-f","s16le"]
    command.append("pipe:1")
    result=subprocess.run(command,input=data,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                          env={"PATH":"/usr/bin"},timeout=12,check=True)
    if not 0 < len(result.stdout) <= LIMIT:
        raise ValueError("length")
    return result.stdout


def decode(mime,data):
    if mime not in TYPES or not data:
        raise ValueError
    if mime==NATIVE:
        if not data.startswith(HEADER) or (len(data)-len(HEADER))%4:
            raise ValueError
        pcm=data[len(HEADER):]
    elif canonical(data):
        pcm=data[44:]
    else:
        pcm=convert(data)
    if not MS <= len(pcm) <= LIMIT:
        raise ValueError
    return pcm[:len(pcm)//MS*MS]


def providers(forms):
    """Unrequested compressed and private formats cost no extra audio copies."""
    data=forms.get(WAV)
    if not isinstance(data,bytes) or not canonical(data):
        return forms
    encoded=None
    async def ogg():
        nonlocal encoded
        if encoded is None:
            encoded=asyncio.create_task(asyncio.to_thread(convert,data,True))
        return await encoded
    async def native():
        return HEADER+data[44:]
    return {OGG:ogg,NATIVE:native,"audio/x-wav":data,**forms}
