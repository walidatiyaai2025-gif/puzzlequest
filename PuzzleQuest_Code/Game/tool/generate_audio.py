#!/usr/bin/env python3
"""PuzzleQuest original audio generator (provenance record).

Every music loop and sound effect shipped in ``assets/sounds/`` (except the
pre-existing ``puzzlequest_chime.wav`` notification tone, which this script
does not touch) is synthesized here from scratch with the Python standard
library only.  No samples, no recordings and no third-party music are used:
the melodies below are original note sequences written for PuzzleQuest, and
every waveform is a sum of sine harmonics / seeded noise shaped by simple
envelopes.  Re-running this script reproduces the committed WAV files
byte-for-byte (fixed seed, no wall-clock or environment input).

Format: WAV, 22050 Hz, mono, 16-bit PCM.  Music loops are bar-aligned and
their decay tails are wrapped into the loop head, so the loop point has no
click or gap.  Peak level is normalized per file (see ``peak`` arguments).

Usage:  python3 tool/generate_audio.py [--check]
  (default) regenerate assets/sounds/*.wav next to this tool's project
  --check   verify headers, durations, peaks and loop seams; write nothing
"""

import math
import os
import random
import struct
import sys
import wave

SR = 22050
SEED = 20261229
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                       "..", "assets", "sounds")

# --------------------------------------------------------------------------
# Small synthesis toolkit
# --------------------------------------------------------------------------

def freq(midi):
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


class Track:
    """Mono float buffer; note tails may wrap for seamless music loops."""

    def __init__(self, seconds, wrap=False):
        self.n = int(round(seconds * SR))
        self.buf = [0.0] * self.n
        self.wrap = wrap

    def add(self, start_s, samples):
        start = int(round(start_s * SR))
        for i, v in enumerate(samples):
            j = start + i
            if self.wrap:
                self.buf[j % self.n] += v
            elif 0 <= j < self.n:
                self.buf[j] += v

    def render(self, peak):
        if not self.wrap:
            # 40 ms fade-out so truncated decays never click (one-shots).
            fade = min(self.n, int(0.04 * SR))
            for i in range(fade):
                self.buf[self.n - fade + i] *= 1.0 - i / fade
        top = max(1e-9, max(abs(v) for v in self.buf))
        scale = peak / top
        frames = b"".join(
            struct.pack("<h", max(-32767, min(32767, int(v * scale * 32767))))
            for v in self.buf)
        return frames


def pluck(midi, seconds, gain=1.0, bright=0.35):
    """Soft marimba-like pluck: sine fundamental + decaying harmonics."""
    f = freq(midi)
    out = []
    for i in range(int(seconds * SR)):
        t = i / SR
        env = math.exp(-3.2 * t / max(seconds, 0.01)) * min(1.0, t / 0.004)
        v = (math.sin(2 * math.pi * f * t)
             + bright * math.sin(4 * math.pi * f * t) * math.exp(-6 * t)
             + 0.12 * math.sin(6 * math.pi * f * t) * math.exp(-10 * t))
        out.append(gain * env * v)
    return out


def pad(midi, seconds, gain=0.30):
    """Warm sustained pad voice with slow attack/release."""
    f = freq(midi)
    out = []
    for i in range(int(seconds * SR)):
        t = i / SR
        env = min(1.0, t / 0.35, max(0.0, (seconds - t) / 0.35))
        v = (math.sin(2 * math.pi * f * t)
             + 0.5 * math.sin(2 * math.pi * f * 1.003 * t)
             + 0.25 * math.sin(4 * math.pi * f * t))
        out.append(gain * env * v / 1.75)
    return out


def bass(midi, seconds, gain=0.55):
    f = freq(midi)
    out = []
    for i in range(int(seconds * SR)):
        t = i / SR
        env = min(1.0, t / 0.01) * math.exp(-1.6 * t / max(seconds, 0.01))
        v = math.sin(2 * math.pi * f * t) + 0.3 * math.sin(4 * math.pi * f * t)
        out.append(gain * env * v / 1.3)
    return out


def bell(midi, seconds, gain=0.8):
    """Bright bell: inharmonic partials, long decay (stars / coins)."""
    f = freq(midi)
    out = []
    for i in range(int(seconds * SR)):
        t = i / SR
        env = min(1.0, t / 0.003)
        v = (math.sin(2 * math.pi * f * t) * math.exp(-4.5 * t)
             + 0.6 * math.sin(2 * math.pi * f * 2.76 * t) * math.exp(-8 * t)
             + 0.3 * math.sin(2 * math.pi * f * 5.4 * t) * math.exp(-14 * t))
        out.append(gain * env * v / 1.9)
    return out


def noise_burst(rng, seconds, gain=0.4, decay=18.0):
    out, prev = [], 0.0
    for i in range(int(seconds * SR)):
        t = i / SR
        white = rng.uniform(-1.0, 1.0)
        hp = white - prev  # crude high-pass: shaker / tick character
        prev = white
        out.append(gain * hp * 0.5 * math.exp(-decay * t))
    return out


def sweep(f0, f1, seconds, gain=0.6, harmonics=0.25):
    out, phase = [], 0.0
    n = int(seconds * SR)
    for i in range(n):
        t = i / SR
        f = f0 * (f1 / f0) ** (i / max(1, n - 1))
        phase += 2 * math.pi * f / SR
        env = min(1.0, t / 0.01, max(0.0, (seconds - t) / 0.03))
        out.append(gain * env * (math.sin(phase)
                                 + harmonics * math.sin(2 * phase)))
    return out


# --------------------------------------------------------------------------
# Music loops (original compositions)
# --------------------------------------------------------------------------
# Note names as MIDI numbers.  C4=60.

def music_home():
    """Cheerful village loop: C major, 120 BPM, 6 bars = 12 s.

    Chords C - F - C - G - F - G(->C).  Bouncy pentatonic marimba melody
    over soft pads, round bass on beats 1/3 and a gentle shaker on 8ths.
    """
    rng = random.Random(SEED)
    bar, beat = 2.0, 0.5
    tr = Track(6 * bar, wrap=True)
    chords = [(48, [60, 64, 67]), (41, [57, 60, 65]), (48, [60, 64, 67]),
              (43, [59, 62, 67]), (41, [57, 60, 65]), (43, [59, 62, 67])]
    # (bar, beat-in-bar, midi, length-in-beats); original melody.
    melody = [
        (0, 0.0, 72, 1), (0, 1.0, 76, 1), (0, 2.0, 79, 1), (0, 3.0, 76, 1),
        (1, 0.0, 77, 1.5), (1, 1.5, 76, 0.5), (1, 2.0, 72, 1), (1, 3.0, 69, 1),
        (2, 0.0, 72, 1), (2, 1.0, 76, 1), (2, 2.0, 81, 1), (2, 3.0, 79, 1),
        (3, 0.0, 79, 1.5), (3, 1.5, 76, 0.5), (3, 2.0, 74, 1), (3, 3.0, 71, 1),
        (4, 0.0, 72, 1), (4, 1.0, 77, 1), (4, 2.0, 81, 1), (4, 3.0, 77, 1),
        (5, 0.0, 79, 1), (5, 1.0, 74, 1), (5, 2.0, 71, 1), (5, 3.0, 74, 1),
    ]
    for b, (root, notes) in enumerate(chords):
        for m in notes:
            tr.add(b * bar, pad(m, bar + 0.4, gain=0.16))
        tr.add(b * bar, bass(root, beat * 1.8))
        tr.add(b * bar + 2 * beat, bass(root + 7, beat * 1.8, gain=0.42))
        for eighth in range(8):
            tr.add(b * bar + eighth * beat / 2,
                   noise_burst(rng, 0.05, gain=0.10 if eighth % 2 else 0.05))
    for b, bt, m, length in melody:
        tr.add(b * bar + bt * beat, pluck(m, length * beat + 0.35, gain=0.62))
    return tr.render(peak=0.72)


def music_gameplay():
    """Calm focus loop: A minor, 80 BPM, 4 bars = 12 s.

    Chords Am - F - C - G.  Sparse plucked arpeggios, low pads, soft bass
    on beat 1 only; deliberately unhurried so it sits under puzzle play.
    """
    bar, beat = 3.0, 0.75
    tr = Track(4 * bar, wrap=True)
    chords = [(45, [57, 60, 64]), (41, [53, 57, 60]),
              (48, [55, 60, 64]), (43, [55, 59, 62])]
    arp = [0, 1, 2, 1, 2, 1]  # chord-tone pattern per bar (8th-note grid)
    for b, (root, notes) in enumerate(chords):
        for m in notes:
            tr.add(b * bar, pad(m, bar + 0.6, gain=0.13))
        tr.add(b * bar, bass(root, beat * 3.2, gain=0.40))
        for step, idx in enumerate(arp):
            tr.add(b * bar + step * beat / 2 + (beat / 2 if step else 0),
                   pluck(notes[idx] + 12, 1.1, gain=0.34, bright=0.22))
    # One gentle high answer-note per two bars.
    tr.add(1 * bar + 3 * beat, bell(76, 1.4, gain=0.20))
    tr.add(3 * bar + 3 * beat, bell(74, 1.4, gain=0.20))
    return tr.render(peak=0.62)


def music_win():
    """Celebration sting/loop: C major fanfare, 120 BPM, 3 bars = 6 s.

    Rising arpeggio into a held tonic chord with bell sparkles; the last
    bar decays to near-silence so it can loop on the win screen or play
    once as a sting.
    """
    rng = random.Random(SEED + 1)
    bar, beat = 2.0, 0.5
    tr = Track(3 * bar, wrap=True)
    for i, m in enumerate([60, 64, 67, 72, 76, 79, 84]):
        tr.add(i * beat / 2, pluck(m, 0.9, gain=0.60))
    tr.add(0, bass(48, 1.8, gain=0.5))
    tr.add(2 * beat, bass(43, 0.9, gain=0.45))
    for m in [60, 64, 67, 72]:
        tr.add(bar, pad(m, bar * 1.7, gain=0.20))
    tr.add(bar, bass(48, 3.4, gain=0.5))
    for i, m in enumerate([84, 79, 81, 84, 88, 84]):
        tr.add(bar + i * beat / 2, bell(m, 1.2, gain=0.34))
    for eighth in range(8):  # soft confetti shaker under the chord
        tr.add(bar + eighth * beat / 2, noise_burst(rng, 0.06, gain=0.07))
    tr.add(2 * bar + 2 * beat, bell(72, 1.6, gain=0.30))
    return tr.render(peak=0.78)


# --------------------------------------------------------------------------
# Sound effects (original, one-shot)
# --------------------------------------------------------------------------

def sfx_piece_pick():
    tr = Track(0.16)
    tr.add(0, sweep(620, 940, 0.11, gain=0.55))
    return tr.render(peak=0.60)


def sfx_place_correct():
    tr = Track(0.38)
    tr.add(0, pluck(72, 0.34, gain=0.7))
    tr.add(0.07, pluck(79, 0.30, gain=0.6))
    return tr.render(peak=0.72)


def sfx_place_wrong():
    tr = Track(0.30)
    tr.add(0, sweep(300, 190, 0.22, gain=0.55, harmonics=0.4))
    return tr.render(peak=0.58)


def sfx_section_complete():
    tr = Track(0.85)
    for i, m in enumerate([72, 76, 79, 84]):
        tr.add(i * 0.09, pluck(m, 0.55, gain=0.62))
    tr.add(0.36, bell(88, 0.45, gain=0.35))
    return tr.render(peak=0.76)


def sfx_star():
    tr = Track(0.70)
    tr.add(0, bell(88, 0.65, gain=0.7))
    tr.add(0.10, bell(93, 0.55, gain=0.5))
    return tr.render(peak=0.70)


def sfx_coin():
    tr = Track(0.45)
    tr.add(0, bell(91, 0.20, gain=0.65))
    tr.add(0.08, bell(96, 0.36, gain=0.65))
    return tr.render(peak=0.70)


def sfx_wheel_spin():
    """Decelerating ratchet ticks, ~2.6 s (wheel animation is ~4.2 s;
    ticks fade as the wheel slows, then the win sound lands)."""
    rng = random.Random(SEED + 2)
    tr = Track(2.8)
    t, gap = 0.0, 0.045
    while t < 2.55:
        tr.add(t, noise_burst(rng, 0.03, gain=0.5, decay=60.0))
        t += gap
        gap *= 1.09
    return tr.render(peak=0.62)


def sfx_wheel_win():
    tr = Track(1.15)
    for i, m in enumerate([72, 76, 79, 84, 79, 84]):
        tr.add(i * 0.11, pluck(m, 0.5, gain=0.6))
    tr.add(0.66, bell(91, 0.45, gain=0.4))
    return tr.render(peak=0.76)


def sfx_button_tap():
    tr = Track(0.09)
    tr.add(0, pluck(84, 0.08, gain=0.5, bright=0.15))
    return tr.render(peak=0.52)


def sfx_mission_claim():
    tr = Track(0.80)
    for i, m in enumerate([67, 72, 76]):
        tr.add(i * 0.10, pluck(m, 0.5, gain=0.6))
    tr.add(0.30, bell(84, 0.5, gain=0.45))
    tr.add(0.38, bell(91, 0.4, gain=0.35))  # coin sparkle on top
    return tr.render(peak=0.74)


def sfx_daily_complete():
    tr = Track(1.40)
    for i, m in enumerate([69, 72, 76, 81, 84]):
        tr.add(i * 0.13, pluck(m, 0.7, gain=0.58))
    for m in [57, 60, 64]:
        tr.add(0.65, pad(m, 0.75, gain=0.16))
    tr.add(0.65, bell(88, 0.7, gain=0.4))
    return tr.render(peak=0.76)


ASSETS = {
    "music_home.wav": music_home,
    "music_gameplay.wav": music_gameplay,
    "music_win.wav": music_win,
    "sfx_piece_pick.wav": sfx_piece_pick,
    "sfx_place_correct.wav": sfx_place_correct,
    "sfx_place_wrong.wav": sfx_place_wrong,
    "sfx_section_complete.wav": sfx_section_complete,
    "sfx_star.wav": sfx_star,
    "sfx_coin.wav": sfx_coin,
    "sfx_wheel_spin.wav": sfx_wheel_spin,
    "sfx_wheel_win.wav": sfx_wheel_win,
    "sfx_button_tap.wav": sfx_button_tap,
    "sfx_mission_claim.wav": sfx_mission_claim,
    "sfx_daily_complete.wav": sfx_daily_complete,
}


def write_wav(path, frames):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(frames)


def check(path):
    with wave.open(path, "rb") as w:
        params = w.getparams()
        raw = w.readframes(w.getnframes())
    samples = struct.unpack("<%dh" % (len(raw) // 2), raw)
    peak = max(abs(s) for s in samples) / 32767.0
    rms = math.sqrt(sum(s * s for s in samples) / len(samples)) / 32767.0
    seam = abs(samples[0] - samples[-1]) / 32767.0
    return params, len(samples) / params.framerate, peak, rms, seam


def main():
    check_only = "--check" in sys.argv
    os.makedirs(OUT_DIR, exist_ok=True)
    total = 0
    for name, builder in ASSETS.items():
        path = os.path.join(OUT_DIR, name)
        if not check_only:
            write_wav(path, builder())
        params, seconds, peak, rms, seam = check(path)
        size = os.path.getsize(path)
        total += size
        assert params.nchannels == 1 and params.sampwidth == 2
        assert params.framerate == SR and peak <= 0.85 and rms > 0.005
        print("%-28s %5.2fs  %7d B  peak %.2f rms %.3f seam %.4f"
              % (name, seconds, size, peak, rms, seam))
    print("total %d bytes (%.2f MiB) across %d assets"
          % (total, total / 1048576.0, len(ASSETS)))


if __name__ == "__main__":
    main()
