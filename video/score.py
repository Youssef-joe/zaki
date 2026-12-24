"""The film's soundtrack: original lo-fi, synthesised with numpy. 96 bpm, so a bar is 2.5 s and every cut lands on one."""
import sys, wave
import numpy as np
SR, B, BARS = 48000, .625, 27
BAR, N = B * 4, int(SR * B * 4 * BARS)
rng = np.random.default_rng(11)
bus = {k: np.zeros((N + SR * 4, 2)) for k in ('keys', 'pad', 'bass', 'drums', 'lead', 'fx')}

def T(d): return np.arange(int(SR * d)) / SR
def hz(m): return 440 * 2 ** ((m - 69) / 12)
def add(name, at, s, g=1., pan=0.):
    out, i = bus[name], int(at * SR)
    if s.ndim == 1: s = np.stack([s * np.cos((pan+1)*np.pi/4), s * np.sin((pan+1)*np.pi/4)], 1)
    s = s[:max(0, len(out) - i)]; out[i:i+len(s)] += s * g
def band(x, lo=0, hi=1e9, soft=.35):
    """Zero-phase filter with smooth edges."""
    n = len(x); q = np.fft.rfftfreq(n, 1/SR) + 1e-9
    g = 1 / (1 + (q / hi) ** 4) * (1 / (1 + (lo / q) ** 4) if lo else 1)
    return np.fft.irfft(np.fft.rfft(x, axis=0) * (g[:, None] if x.ndim > 1 else g), n, axis=0)
def noise(d, lo, hi): s = band(rng.standard_normal(int(SR*d)), lo, hi); return s / np.abs(s).max()

def rhodes(m, d, v=1.):
    """FM electric piano: a soft bark that mellows, plus a quick bell tine."""
    t = T(d); f = hz(m)
    body = np.sin(2*np.pi*f*t + (1.5*v*np.exp(-t*3.2) + .25) * np.sin(2*np.pi*f*t))
    tine = np.sin(2*np.pi*f*t + .9*np.exp(-t*14) * np.sin(2*np.pi*f*14*t)) - np.sin(2*np.pi*f*t)
    env = np.exp(-t*1.15) * np.minimum(1, t*350) * np.minimum(1, (d-t)*14)
    trem = .22 * np.sin(2*np.pi*4.6*t); s = (body + .38*tine) * env * v
    return np.stack([s*(1+trem), s*(1-trem)], 1)
def strings(notes, d):
    t = T(d); out = np.zeros((len(t), 2))
    for m in notes:
        for k in range(6):
            f = hz(m) * 2 ** ((k-2.5)*5/1200); ph = (f*t + rng.random()) % 1
            out[:, k % 2] += 2*ph - 1
    return band(out / len(notes) / 6, 140, 950) * (np.minimum(1, t/.5) * np.minimum(1, (d-t)/.4))[:, None]
def sub(m, d):
    t = T(d); return np.tanh(1.5*np.sin(2*np.pi*hz(m)*t) + .25*np.sin(4*np.pi*hz(m)*t)) * np.minimum(1, t*150) * np.minimum(1, (d-t)*30) * np.exp(-t*.9)
def flute(m, d):
    t = T(d); vib = .006*np.sin(2*np.pi*5*t)*np.minimum(1, t*2); p = 2*np.pi*hz(m)*(t + vib/(2*np.pi*5))
    return (np.sin(p) + .18*np.sin(2*p) + .06*np.sin(3*p)) * np.minimum(1, t*28) * np.minimum(1, (d-t)*9) * np.exp(-t*1.1)
def pluck(m, d=1.): t = T(d); f = hz(m); return (np.sin(2*np.pi*f*t) + .3*np.sin(6*np.pi*f*t)*np.exp(-t*18)) * np.exp(-t*6) * np.minimum(1, t*500)

t = T(.34); KICK = np.tanh(1.6*np.sin(2*np.pi*np.cumsum(47 + 95*np.exp(-t*42))/SR)) * np.exp(-t*10)
t = T(.3); SNARE = .5*np.sin(2*np.pi*np.cumsum(178 + 60*np.exp(-t*60))/SR)*np.exp(-t*24) + .55*noise(.3, 900, 7000)*np.exp(-t*19)
t = T(.07); HAT = noise(.07, 6500, 12000)*np.exp(-t*62)
t = T(.3); OPEN = noise(.3, 6000, 11000)*np.exp(-t*13)
t = T(.05); RIM = np.sin(2*np.pi*1650*t)*np.exp(-t*110)

# ii - V - I - vi in C with ninths, voiced close so it stays warm.
chords = [(38, [60, 64, 65, 69]), (43, [59, 64, 65, 69]), (36, [59, 62, 64, 67]), (45, [60, 62, 64, 67])]
SW = .58                                      # swung sixteenths
def step(at, i): return at + (i//2)*B/2 + (B/2*SW if i % 2 else 0)
HOLD = 9                                      # bar where he waits for permission: the drums stop too
melody = {0: [(0, 76, 1), (1.5, 74, .5), (2, 72, 1.5)], 1: [(.5, 69, .5), (1, 71, .5), (1.5, 74, 2)],
          2: [(0, 79, .75), (1, 76, .5), (1.5, 74, .5), (2, 71, 1.8)], 3: [(1, 72, .5), (1.5, 74, .5), (2, 76, 1.8)]}
kicks = []
for bar in range(BARS):
    at = bar*BAR; root, notes = chords[bar % 4]; last = bar >= BARS-1
    if last: root, notes = 36, [59, 62, 64, 67, 71]
    for hit, d, v in ([(0, 2.5, 1)] if last or bar < 2 else [(0, B*1.5, .95), (B*1.5+.03, B*1.6, .6), (B*3.25, B*.75, .5)]):
        for k, m in enumerate(notes): add('keys', at + hit + k*.011, rhodes(m, d + (1.2 if last or bar < 2 else .25), v*rng.uniform(.85, 1)), .15)
    add('pad', at, strings([n + 12 for n in notes[:3]] + [notes[0]], BAR + .35), .55 if 20 <= bar < 25 else .38)
    if bar >= 2 and not last:
        quiet = bar == HOLD
        for b, d, m in ([(0, 3.6, root)] if quiet else [(0, 1.3, root), (1.75, .6, root), (2.5, .9, root + 7 if bar % 2 else root), (3.5, .45, root + 12)]):
            add('bass', at + b*B, sub(m if m >= 36 else m + 12, d*B), .20)
        if not quiet:
            for b in ([0, 1.75, 2.5] if bar % 2 == 0 else [0, 2.25, 2.5]): add('drums', at + b*B, KICK, .62); kicks.append(at + b*B)
            for b in (1, 3): add('drums', at + b*B + .008, SNARE, .46)
            for i in range(16):
                if i % 2 == 0 or rng.random() < .38: add('drums', step(at, i) + rng.uniform(0, .006), HAT, (.21 if i % 4 == 2 else .12)*rng.uniform(.7, 1.1), .25)
            add('drums', step(at, 14), OPEN, .10, .3)
            if bar % 2: add('drums', step(at, 7), RIM, .11, -.4); add('drums', step(at, 13), RIM, .05, -.4)
    if bar in (4, 5, 6, 11, 12, 13, 14, 17, 18, 19, 20, 21, 22, 23, 24):
        for b, m, d in melody[bar % 4]: add('lead', at + b*B + .01, flute(m, d*B + .25), .13, .1)
    if 20 <= bar < 25:                          # tricks: a sparkling arpeggio lifts it
        for i in range(8): add('lead', at + i*B/2, pluck((notes*2)[[0, 2, 1, 3, 2, 0, 3, 1][i]] + 24), .05, .6 if i % 2 else -.6)

# Sound effects, in key and tucked under the music.
def whoosh(at, d=.5, g=.05): t = T(d); add('fx', at, noise(d, 300, 3200)*np.sin(np.pi*t/d)**2, g)
def pop(at, m=84, g=.10): add('fx', at, pluck(m, .4), g)
def ding(at, ms, g=.09):
    for i, m in enumerate(ms): add('fx', at + i*.07, pluck(m, 1.3), g, (-1)**i*.35)
def click(at, g=.10): t = T(.025); add('fx', at, noise(.025, 1500, 6000)*np.exp(-t*180), g)
def thud(at, g=.35): add('fx', at, KICK, g)
cuts = [0, 5, 10, 17.5, 27.5, 35, 42.5, 50, 57.5, 62.5]
for c in cuts[1:]: whoosh(c - .2)
whoosh(3.0, .6, .09); ding(3.125, [83, 86, 91])
thud(5.625, .5); thud(6.05, .25)
for a, m in ((10.625, 79), (12.5, 83), (15, 86)): ding(a, [m, m + 7])
for c in cuts[3:7]:
    pop(c + .625, 79)
    for i in range(12): click(c + .7 + i*.09, .025)
    pop(c + 2.5, 83)
    if c > 20: pop(c + 3.125, 86)
ding(21.25, [79, 83]); ding(22.5, [76, 74]); click(25.0, .3); ding(25.02, [79, 83, 86, 91], .13); pop(25.4, 84)
for c in cuts[4:7]: ding(c + 4.375, [79, 83]); pop(c + 5, 86, .07); pop(c + 5.3125, 88, .07)
for c in cuts[5:7]: ding(c + 3.75, [86, 91], .07)
for i in range(1, 6): whoosh(50 + i*1.25 - .15, .35, .04)
# The throw: same physics as toss() in Film.swift, so impacts match the picture.
x, up, vx, vy, now, dt = 700., 350., 1900., 1250., .9, 1/60
whoosh(58.35, .5, .12)
while now < 4.5:
    vy -= 3900*dt; x += vx*dt; up += vy*dt; now += dt
    if not 130 <= x <= 1790: x = min(max(x, 130), 1790); vx *= -.75; thud(57.5 + now, .3)
    if up < 0:
        up = 0; thud(57.5 + now, min(.55, abs(vy)/3200)); vy = abs(vy)*.55; vx *= .72
        if vy < 190: break
ding(57.5 + now + .1, [91, 88, 91, 88], .05)
ding(63.75, [79, 83, 86, 91, 95], .10)

# Sidechain: everything soft breathes with the kick.
duck = np.ones(N + SR*4)
for k in kicks:
    i = int(k*SR); t = T(.42); duck[i:i+len(t)] = np.minimum(duck[i:i+len(t)], 1 - .55*np.exp(-t*8))
for k, a in (('pad', 1), ('keys', .45), ('bass', .6)): bus[k] *= (1 - a*(1 - duck))[:, None]

# Tape echo on the lead, one plate reverb for the room.
d = int(B*.75*SR)
for i in range(1, 5): bus['lead'][d*i:] += band(bus['lead'][:-d*i], 300, 2600) * .30**i
t = T(2.4); ir = band(rng.standard_normal((len(t), 2)) * np.exp(-t*2.7)[:, None], 280, 5200); ir /= np.sqrt((ir**2).sum(0))
def reverb(x):
    n = 2 ** int(np.ceil(np.log2(len(x) + len(ir))))
    return np.fft.irfft(np.fft.rfft(x, n, axis=0)*np.fft.rfft(ir, n, axis=0), n, axis=0)[:len(x)]
send = bus['keys']*.30 + bus['pad']*.35 + bus['lead']*.45 + bus['fx']*.35 + band(bus['drums'], 500)*.12
bus['keys'] = band(bus['keys'], 110, 6500)
music = bus['keys'] + bus['pad'] + bus['bass'] + bus['drums'] + bus['lead']

# The intro plays through a closed filter that opens into the drop at 5 s; the pause closes it halfway again.
dull, pos = band(music, 0, 480), np.arange(len(music))/SR
bright = np.interp(pos, [0, 3, 5, 22.3, 22.8, 24.4, 25, 90], [.06, .15, 1, 1, .35, .4, 1, 1])[:, None]
mix = music*bright + dull*(1 - bright)*1.25 + bus['fx'] + reverb(send)

# Vinyl: soft hiss, crackle, and a slow wobble in pitch.
hiss = band(rng.standard_normal((len(mix), 2)), 1200, 7000)*.0016
dust = np.zeros((len(mix), 2)); hits = rng.integers(0, len(mix), 620); dust[hits, rng.integers(0, 2, 620)] = rng.exponential(.10, 620)
mix += hiss + band(dust, 700, 6500)
src = np.arange(N) + 26*np.sin(2*np.pi*.55*np.arange(N)/SR) + 9*np.sin(2*np.pi*1.7*np.arange(N)/SR)
mix = np.stack([np.interp(src, np.arange(len(mix)), mix[:, c]) for c in (0, 1)], 1)
mix = band(mix, 28, 14500); mix = mix + 1.1*band(mix, 1700)   # a little air, so it holds up on laptop speakers
mix = np.tanh(mix/np.percentile(np.abs(mix), 99.7)*.95)*.82
mix[-int(1.2*SR):] *= np.linspace(1, 0, int(1.2*SR))[:, None]**1.5
with wave.open(sys.argv[1], 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((mix*32767).astype('<i2').tobytes())
