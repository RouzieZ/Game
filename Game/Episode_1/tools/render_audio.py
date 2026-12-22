"""Rebuild the original score and Foley. Optional: numpy, scipy, soundfile."""
from pathlib import Path

import numpy as np
from scipy import signal
import soundfile as sf

ROOT = Path(__file__).resolve().parents[1] / "audio"
RATE = 32000
TAU = np.pi * 2
rng = np.random.default_rng(413)


def timebase(duration):
    return np.arange(round(duration * RATE)) / RATE


def noise(t, low, high):
    filt = signal.butter(2, (low, high), btype="bandpass", fs=RATE, output="sos")
    band = signal.sosfilt(filt, rng.standard_normal(t.size))
    return band / np.std(band)


def freq(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def place(track, offset, voice, pan=0.0):
    # Wrap sustained notes and reverb tails over the loop boundary.
    start = round(offset * RATE) % len(track)
    left = min(len(track) - start, len(voice))
    gain = np.sqrt([1 - pan, 1 + pan])
    track[start:start+left] += voice[:left, None] * gain
    if left < len(voice):
        track[:len(voice)-left] += voice[left:, None] * gain


def felt(note):
    t = timebase(6)
    f = freq(note)
    y = sum(np.sin(TAU*f*k*t) * a * np.exp(-t*d)
            for k, a, d in ((1, 1, .95), (1.002, .32, .88), (2.003, .42, 2.3),
                            (3.009, .18, 3.8), (4.013, .12, 4.7), (6.1, .025, 8)))
    return (1 - np.exp(-t*220)) * (y + .025*noise(t, 600, 3200)*np.exp(-t*65))


def pad(note, duration):
    t = timebase(duration)
    vibrato = .032*np.sin(TAU*.31*t + rng.uniform(0, TAU))
    phase = TAU*freq(note)*t + vibrato
    chord = sum(np.sin(phase*ratio + rng.uniform(0, TAU)) * gain for ratio, gain in
                ((1, 1), (.997, .6), (1.004, .4), (2, .22), (3, .09)))
    return chord * np.sin(np.pi*t/duration)**1.6


def thump(t):
    return (1 - np.exp(-t*120)) * np.sin(TAU*(51*t - 1.45*np.exp(-t*27))) * np.exp(-t*6)


# Sixteen 4/4 bars per loop. The short-short-short, long-short signal recurs
# across the episode in different registers and harmonies.
HARMONY = {
    "school": [(38, 57, 65), (34, 53, 62), (41, 60, 64), (36, 55, 62),
               (38, 57, 65), (43, 58, 65), (34, 53, 60), (33, 52, 62)],
    "escape": [(38, 57, 63), (38, 56, 62), (34, 53, 64), (33, 52, 58),
               (38, 57, 65), (36, 55, 63), (31, 50, 58), (33, 52, 61)],
    "shelter": [(34, 53, 62), (41, 57, 60), (36, 55, 64), (38, 53, 60),
                (34, 53, 62), (43, 58, 62), (36, 52, 60), (41, 57, 67)],
    "signal": [(38, 53, 60), (36, 55, 62), (34, 57, 65), (31, 53, 62),
               (38, 53, 64), (41, 57, 67), (36, 55, 62), (33, 52, 61)],
    "dawn": [(41, 57, 60), (36, 55, 64), (38, 53, 62), (34, 53, 60),
             (41, 57, 67), (45, 60, 64), (34, 53, 62), (36, 55, 60)]
}
MELODY = {
    "school": [74, 69, 65, 64, 62, 69, 72, 67, 64, 62, 65, 69, 70, 65, 64, 61],
    "escape": [62, 63, 57, 56, 53, 58, 52, 49, 62, 69, 63, 60, 58, 53, 52, 61],
    "shelter": [65, 69, 74, 72, 67, 64, 65, 62, 60, 62, 65, 70, 67, 64, 60, 57],
    "signal": [69, 65, 64, 67, 74, 69, 70, 65, 64, 62, 69, 72, 67, 64, 61, 57],
    "dawn": [69, 72, 76, 79, 77, 74, 72, 65, 69, 67, 64, 60, 62, 65, 67, 72]
}


def score(name, bpm):
    beat = 60 / bpm
    mix = np.zeros((round(beat*64*RATE), 2), dtype="float32")
    for bar, (bass, mid, top) in enumerate(HARMONY[name]):
        pos = bar*8*beat
        for note, level, pan in [(bass, .44, 0), (mid, .23, -.42), (top, .16, .44)]:
            place(mix, pos - beat*2, level*pad(note, beat*12), pan)
        lead, answer = MELODY[name][bar*2:bar*2+2]
        phrase = [(0, lead), (3.5, answer)]
        if bar in (0, 4):
            phrase = [(0, lead), (.75, lead-12), (1.5, lead),
                      (4, answer), (5, mid)]
        elif bar in (2, 6):
            phrase += [(5.5, top), (6.5, mid)]
        elif bar == 7:
            phrase = [(1, lead)]
        for offset, note in phrase:
            place(mix, pos + beat*offset + rng.uniform(-.03, .03),
                  felt(note)*rng.uniform(.24, .38), rng.uniform(-.38, .38))
        if name in ("escape", "signal"):
            for i in range(8):
                volume = .46 if name == "escape" else .19
                if i % 2 == 0:
                    place(mix, pos+i*beat, thump(timebase(1.2))*volume)
                if bar not in (3, 7):
                    place(mix, pos+(i+.5)*beat, .095*felt([bass+12, mid, top, mid][i % 4]),
                          .35 if i % 2 else -.35)
        if name == "dawn":
            for i, note in enumerate((bass+12, mid, top, mid+12)):
                place(mix, pos+beat*(2*i+.5), .13*felt(note), -.25)
    for i, delay in enumerate((.107, .173, .289, .421, .61, .83, 1.17)):
        mix += .15 * .87**i * np.roll(mix[:, ::-1], round(delay*RATE), axis=0)
    # A quiet stereo rain bed behind the music.
    for ch in range(2):
        t = timebase(beat*64)
        rain = .008*noise(t, 520, 4600) + .014*noise(t, 130, 580)
        mix[:, ch] += rain * (.68 + .32*np.cos(TAU*4*t/(beat*64)))
    mix = .063 * mix / np.sqrt(np.mean(mix**2))
    # libsndfile's Vorbis encoder can exhaust the Windows stack on a whole track.
    with sf.SoundFile(ROOT / "music" / (name+".ogg"), mode="w", samplerate=RATE,
                      channels=2, subtype="VORBIS") as track:
        for start in range(0, len(mix), 4096):
            track.write(mix[start:start+4096])
    print(name, round(len(mix)/RATE, 1), "s", np.max(np.abs(mix)))


def effect(name, samples, peak=.45):
    # A short fade on both ends avoids transients when a cue is retriggered.
    samples[:40] *= np.linspace(0, 1, 40)
    samples[-500:] *= np.linspace(1, 0, 500)
    sf.write(ROOT / "sfx" / (name+".wav"), samples*peak/max(abs(samples)), RATE,
             subtype="PCM_16")


def foley():
    t = timebase(.17)
    effect("click", (.5*noise(t, 900, 2600) + np.sin(TAU*610*t))*np.exp(-t*57), .14)
    t = timebase(2.9)
    bell = sum(np.sin(TAU*hz*t)*np.exp(-t*decay)*level for hz, decay, level in
               [(587, 1.8, .8), (881, 1.9, .45), (1189, 2.8, .32), (1610, 3.1, .2)])
    effect("bell", bell + np.roll(bell, round(RATE*.56))*.68, .28)
    t = timebase(1.55)
    chime = felt(76)[:len(t)] + np.roll(felt(81)[:len(t)], int(RATE*.16))*.8
    effect("item", chime*np.exp(-t*2), .21)
    for name, offsets in [("knock", (0, .23, .46, 1.18, 1.43)),
                          ("steps", (0, .54, 1.01, 1.5)), ("impact", (0, .45, .87))]:
        t = timebase(2.45)
        out = np.zeros_like(t)
        for i, offset in enumerate(offsets):
            x = np.maximum(0, t-offset)
            hit = np.sin(TAU*(112+i*7)*x)*np.exp(-x*31) + .68*noise(x, 100, 370)*np.exp(-x*33)
            if name == "steps":
                hit = .5*hit + noise(t, 750, 3600)*np.exp(-((x-.095)/.048)**2)*.16
            elif name == "impact":
                hit += thump(x) + noise(x, 1100, 5200)*np.exp(-x*8)*(.45 if i==2 else .04)
            out += (x>0)*hit*(1-np.exp(-x*800))*rng.uniform(.72, 1)
        effect(name, out, .26 if name=="steps" else .49)
    t = timebase(2.6)
    radio = noise(t, 500, 3000)*.35 + .38*np.sin(TAU*(798*t+.4*np.sin(7*t)))
    effect("radio", radio*(.5+.5*np.cos(11*t))**2*np.exp(-t*.55), .25)
    t = timebase(1.4)
    effect("phone", (np.sin(TAU*135*t)+.47*np.sin(TAU*270*t)) *
           sum(np.exp(-((t-at)/.105)**6) for at in (.16, .58, .98)), .18)
    t = timebase(4.4)
    effect("rain", (noise(t, 430, 7700)+noise(t, 80, 340)) * np.sin(np.pi*t/4.4), .21)
    t = timebase(4)
    effect("train", sum(np.sin(TAU*h*(t+.001*np.sin(t*7))) for h in (233, 294, 349, 468))
           * np.sin(np.pi*t/4)**2 + .32*noise(t, 75, 360)*np.sin(np.pi*t/4), .19)
    t = timebase(1)
    effect("bag", noise(t, 370, 3400) * (1+.45*np.cos(150*t)) *
           np.exp(-((t-.24)/.16)**2), .23)


if __name__ == "__main__":
    for directory in ("music", "sfx"):
        (ROOT / directory).mkdir(exist_ok=True, parents=True)
    foley()
    for track, tempo in zip(HARMONY, (52, 72, 46, 63, 50)):
        score(track, tempo)
