#!/usr/bin/env python3
"""Makes the iPhone app's sounds (owner, change list 4 items 2 and 3) from scratch, with only the standard library, so
there is nothing to license. Writes 44.1 kHz mono 16-bit WAVs into ios/MilesGrantGolf/Sounds/.

    python3 ios/tools/make_sounds.py
"""
import math, os, random, struct, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), '..', 'MilesGrantGolf', 'Sounds')
rnd = random.Random(1972)


def silence(sec):
    return [0.0] * int(sec * RATE)


def add(buf, at, part, gain=1.0):
    i0 = int(at * RATE)
    if len(buf) < i0 + len(part):
        buf.extend([0.0] * (i0 + len(part) - len(buf)))
    for i, v in enumerate(part):
        buf[i0 + i] += v * gain


def tone(freq, sec, decay, f_end=None, phase=0.0):
    """Sine with exponential decay (decay = seconds to fall to 1/e); optional glide to f_end."""
    n = int(sec * RATE); out = []; ph = phase
    for i in range(n):
        t = i / RATE
        f = freq if f_end is None else freq + (f_end - freq) * (i / n)
        ph += 2 * math.pi * f / RATE
        out.append(math.sin(ph) * math.exp(-t / decay))
    return out


def noise(sec, decay=None, lowpass=1.0):
    """White noise through a one-pole low-pass (lowpass 0..1, 1 = none), optional decay."""
    n = int(sec * RATE); out = []; y = 0.0
    for i in range(n):
        y += lowpass * (rnd.uniform(-1, 1) - y)
        g = math.exp(-(i / RATE) / decay) if decay else 1.0
        out.append(y * g)
    return out


def fade(buf, a=0.004, b=0.02):
    n = len(buf); na = int(a * RATE); nb = int(b * RATE)
    for i in range(min(na, n)): buf[i] *= i / na
    for i in range(min(nb, n)): buf[n - 1 - i] *= i / nb
    return buf


def write(name, buf, peak):
    m = max(1e-9, max(abs(v) for v in buf))
    data = b''.join(struct.pack('<h', int(max(-1, min(1, v / m * peak)) * 32767)) for v in buf)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(data)
    print(f'{name}.wav  {len(buf) / RATE:.2f} s')


def ping():
    """Driver on the ball: a sharp crack, then a clean bright ring that dies away."""
    b = silence(0.7)
    add(b, 0, noise(0.012, decay=0.003), 0.9)
    for f, d, g in [(2650, 0.16, 1.0), (4180, 0.10, 0.6), (6350, 0.06, 0.35), (1320, 0.09, 0.3)]:
        add(b, 0.001, tone(f, 0.6, d), g)
    return fade(b, 0.0005, 0.05)


def cup_rattle():
    """A ball dropping into the cup: a hollow knock, then quick bounces rattling round the plastic liner."""
    b = silence(1.2)
    add(b, 0, tone(180, 0.25, 0.05), 0.8)               # drop into the hole
    add(b, 0, noise(0.03, decay=0.008, lowpass=0.3), 0.6)
    t, gap, g = 0.09, 0.085, 0.75
    while t < 1.0 and g > 0.05:
        f = rnd.uniform(1700, 2500)
        add(b, t, tone(f, 0.06, 0.012), g)
        add(b, t, tone(f * 1.53, 0.04, 0.008), g * 0.4)
        add(b, t, noise(0.01, decay=0.002), g * 0.5)
        t += gap; gap *= 0.84; g *= 0.83
    return fade(b, 0.001, 0.08)


def bird(kind):
    """Three short, gentle songbird chirps (A, B, C), each well under a second."""
    b = silence(0.05)
    if kind == 'a':     # two quick rising chirps
        for at in (0.0, 0.13):
            add(b, at, fade(tone(3100, 0.075, 0.05, f_end=4600), 0.005, 0.02))
    elif kind == 'b':   # a soft trill
        for i in range(7):
            f = 4300 if i % 2 else 3800
            add(b, i * 0.045, fade(tone(f, 0.035, 0.03, f_end=f + 250), 0.004, 0.01), 0.8)
    else:               # a falling whistle and a short note
        add(b, 0, fade(tone(4300, 0.2, 0.2, f_end=2900), 0.01, 0.05))
        add(b, 0.26, fade(tone(3500, 0.06, 0.05, f_end=3900), 0.005, 0.02), 0.8)
    return fade(b, 0.002, 0.03)


def fountain():
    """Fountain: soft rushing water with small splashes; 4 s, loops cleanly."""
    sec = 4.0
    b = noise(sec + 0.5, lowpass=0.18)
    for i in range(len(b)):  # slow swell
        b[i] *= 0.55 + 0.15 * math.sin(2 * math.pi * i / RATE / 1.3)
    t = 0.0
    while t < sec:
        f = rnd.uniform(1100, 3200)
        add(b, t, tone(f, 0.04, 0.01, f_end=f * 1.25), rnd.uniform(0.15, 0.45))
        t += rnd.expovariate(9)
    # Crossfade the extra half second onto the start so the loop has no click.
    n = int(sec * RATE); x = int(0.5 * RATE)
    for i in range(x):
        w = i / x
        b[i] = b[i] * w + b[n + i] * (1 - w)
    return b[:n]


def click():
    """Ordinary buttons: a short, light tick."""
    b = noise(0.012, decay=0.0015, lowpass=0.6)
    add(b, 0, tone(2300, 0.03, 0.004), 0.5)
    return fade(b, 0.0003, 0.005)


def tab():
    """Bottom tab bar: a softer, lower wooden "thock"."""
    b = tone(620, 0.07, 0.016)
    add(b, 0, tone(1240, 0.04, 0.008), 0.35)
    add(b, 0, noise(0.008, decay=0.0015, lowpass=0.4), 0.35)
    return fade(b, 0.0005, 0.01)


def map_button():
    """The right-hand map buttons: a quick two-step pip."""
    b = fade(tone(1500, 0.035, 0.03), 0.002, 0.008)
    add(b, 0.03, fade(tone(1950, 0.045, 0.03), 0.002, 0.012), 0.9)
    return b


def shot():
    """Looking at a shot's spot: a round "pop"."""
    return fade(tone(900, 0.11, 0.05, f_end=1500), 0.002, 0.03)


def whoosh():
    """View from here: a whoosh, as if flying into the 3D view."""
    sec = 0.75; n = int(sec * RATE); out = []; y = 0.0; y2 = 0.0
    for i in range(n):
        u = i / n
        cut = 0.02 + 0.25 * u                   # brighter as it rushes in
        y += cut * (rnd.uniform(-1, 1) - y)
        y2 += cut * (y - y2)
        env = math.sin(math.pi * min(1, u * 1.25)) ** 2
        out.append((y - y2 * 0.6) * env)
    return fade(out, 0.01, 0.08)


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    write('ping', ping(), 0.98)
    write('cup_rattle', cup_rattle(), 0.9)
    for k in 'abc':
        write('bird_' + k, bird(k), 0.32)
    write('fountain', fountain(), 0.22)
    write('click', click(), 0.5)
    write('tab', tab(), 0.55)
    write('mapbutton', map_button(), 0.45)
    write('shot', shot(), 0.5)
    write('whoosh', whoosh(), 0.6)
