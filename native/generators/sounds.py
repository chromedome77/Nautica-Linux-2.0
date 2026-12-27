"""Make Pacific's interface sounds at build time. All of them are calculated here; none is a recording."""
from pathlib import Path
import sys
import wave

import numpy as np

RATE = 48000
rng = np.random.default_rng(1984)


def silence(seconds):
    return np.zeros(int(RATE*seconds))


def tone(pitch, seconds, decay, partials=((1, 1),), attack=0.003):
    """A struck note. Higher partials fade sooner, as they do in wood and metal."""
    t = np.arange(int(RATE*seconds))/RATE
    out = sum(level*np.sin(2*np.pi*pitch*ratio*t)*np.exp(-t*decay*(0.6+0.4*ratio)) for ratio, level in partials)
    return out*np.minimum(1, t/attack)


def noise(seconds, low, high):
    """Noise between two frequencies."""
    n = int(RATE*seconds)
    spectrum = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1/RATE)
    spectrum *= 1/(1+(low/np.maximum(f, 1))**4)/(1+(f/high)**4)
    out = np.fft.irfft(spectrum, n)
    return out/np.abs(out).max()


def glide(start, end, seconds, decay, bend=30):
    t = np.arange(int(RATE*seconds))/RATE
    pitch = end+(start-end)*np.exp(-t*bend)
    return np.sin(2*np.pi*np.cumsum(pitch)/RATE)*np.exp(-t*decay)*np.minimum(1, t/0.002)


def mix(*parts):
    """Sounds that start at the given seconds, with a level."""
    out = np.zeros(max(int(RATE*at)+len(sound) for at, _, sound in parts))
    for at, level, sound in parts:
        i = int(RATE*at)
        out[i:i+len(sound)] += level*sound
    return out


def swell(seconds, top):
    """Rises until `top`, a part of the length, then falls."""
    x = np.linspace(0, 1, int(RATE*seconds))
    return np.where(x < top, (x/top)**2, ((1-x)/(1-top))**2)


WOOD = ((1, 1), (3.93, 0.32), (9.2, 0.07))
GLASS = ((1, 1), (2.76, 0.42), (5.4, 0.2), (8.9, 0.08))
BELL = ((1, 1), (2, 0.5), (3.01, 0.24), (4.2, 0.1))


def trash():
    """Paper that is crumpled: many short crackles over a rustle."""
    out = noise(0.42, 1400, 7000)*swell(0.42, 0.25)*0.28
    for at in np.sort(rng.uniform(0.01, 0.36, 26)):
        length = rng.uniform(0.004, 0.014)
        crackle = noise(length, rng.uniform(900, 2600), 9000)*np.exp(-np.linspace(0, 5, int(RATE*length)))
        i = int(RATE*at)
        out[i:i+len(crackle)] += crackle*rng.uniform(0.3, 1)*(1-at/0.5)
    return out


def shutter():
    def click(low, high, decay):
        n = noise(0.06, low, high)
        return n*np.exp(-np.arange(len(n))/RATE*decay)
    return mix((0, 0.9, click(1500, 9000, 160)), (0.012, 0.5, click(400, 3000, 120)),
               (0.085, 1, click(1100, 7000, 130)), (0.098, 0.4, glide(240, 150, 0.06, 70)))


SOUNDS = {
    # Alerts, to choose from
    "pebble": lambda: mix((0, 1, glide(1150, 620, 0.22, 26, 60)), (0, 0.25, tone(2480, 0.06, 90))),
    "marimba": lambda: mix((0, 1, tone(523.3, 0.6, 9, WOOD)), (0.09, 0.8, tone(392, 0.6, 9, WOOD))),
    "lagoon": lambda: mix((0, 1, glide(330, 560, 0.16, 16, 22)), (0.1, 0.8, glide(470, 830, 0.2, 18, 26))),
    "crystal": lambda: tone(1568, 1.1, 5.5, GLASS),
    "harbor": lambda: tone(311.1, 1.2, 4.2, BELL, 0.012),
    "cricket": lambda: mix(*((i*0.045, 1-i*0.18, tone(3100, 0.03, 90, ((1, 1), (2, 0.2)))) for i in range(4))),
    # Interface
    "trash": trash,
    "shutter": shutter,
    "poof": lambda: noise(0.34, 160, 1500)*swell(0.34, 0.12),
    "drop": lambda: mix((0, 1, glide(420, 190, 0.12, 38, 50)), (0, 0.2, noise(0.02, 900, 5000)*swell(0.02, 0.1))),
    "done": lambda: mix((0, 0.8, tone(659.3, 0.7, 7, WOOD)), (0.11, 1, tone(987.8, 0.9, 6, WOOD))),
    "notice": lambda: mix((0, 0.8, tone(880, 0.6, 8, BELL)), (0.075, 0.9, tone(1174.7, 0.8, 7, BELL))),
    "volume": lambda: mix((0, 1, glide(760, 520, 0.09, 45, 60))),
}
# How loud each may get, as a part of full scale.
PEAKS = {"trash": 0.68, "shutter": 0.76, "poof": 0.76, "cricket": 0.5, "crystal": 0.6, "drop": 0.8}


def render(name):
    sound = SOUNDS[name]()
    fade = min(len(sound), int(RATE*0.012))
    sound[-fade:] *= np.linspace(1, 0, fade)
    sound *= PEAKS.get(name, 0.72)/np.abs(sound).max()
    # A little width: the right side hears it a fraction of a millisecond later.
    late = np.concatenate((np.zeros(12), sound))
    pair = np.stack((np.concatenate((sound, np.zeros(12))), 0.94*late+0.06*np.concatenate((sound, np.zeros(12)))), 1)
    return (pair*32767).round().astype("<i2")


def main(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for name in SOUNDS:
        with wave.open(str(folder/(name+".wav")), "wb") as out:
            out.setnchannels(2)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(render(name).tobytes())


if __name__ == "__main__":
    main(Path(sys.argv[1]))
