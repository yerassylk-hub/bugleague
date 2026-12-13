#!/usr/bin/env python3
"""Генератор всех звуков и музыки «Жучьей лиги».

Всё синтезируется с нуля (синусы, шум, фильтры) — никаких чужих сэмплов,
поэтому звук можно свободно использовать (CC0, см. audio/CREDITS.md).

Запуск (нужны numpy, scipy и ffmpeg с libvorbis):
    python3 audio/_src/generate.py
Пишет audio/sfx/*.wav и audio/music/*.ogg. Папка _src скрыта от Godot файлом .gdignore.
"""
import os
import subprocess
import tempfile
import wave

import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SFX_DIR = os.path.join(ROOT, "sfx")
MUSIC_DIR = os.path.join(ROOT, "music")
rng = np.random.default_rng(7)


# --- Базовые кирпичики ----------------------------------------------------------

def n_of(dur):
    return int(round(dur * SR))


def tt(dur):
    return np.arange(n_of(dur)) / SR


def osc(freq, dur, shape="sine"):
    """Осциллятор; freq — число или массив (скольжение высоты)."""
    n = n_of(dur)
    f = np.broadcast_to(np.asarray(freq, dtype=float), (n,)) if np.ndim(freq) else np.full(n, float(freq))
    ph = 2 * np.pi * np.cumsum(f) / SR
    if shape == "sine":
        return np.sin(ph)
    if shape == "tri":
        return 2 / np.pi * np.arcsin(np.sin(ph))
    if shape == "square":  # мягкий квадрат: нечётные гармоники с завалом
        return sum(np.sin(ph * k) / k for k in (1, 3, 5, 7, 9)) * 0.9
    if shape == "saw":
        return sum(np.sin(ph * k) / k for k in range(1, 12)) * 0.6
    raise ValueError(shape)


def glide(f0, f1, dur, curve="exp"):
    x = tt(dur) / max(dur, 1e-6)
    if curve == "exp":
        return f0 * (f1 / f0) ** x
    return f0 + (f1 - f0) * x


def env(dur, attack=0.003, decay=0.1, hold=0.0):
    """Быстрая атака, удержание, экспоненциальный спад (decay — постоянная времени)."""
    t = tt(dur)
    e = np.exp(-np.maximum(t - attack - hold, 0) / decay)
    if attack > 0:
        e = np.where(t < attack, t / attack, e)
    return e


def fade(sig, fin=0.002, fout=0.01):
    s = sig.copy()
    a, b = n_of(fin), n_of(fout)
    if a:
        s[:a] *= np.linspace(0, 1, a)
    if b:
        s[-b:] *= np.linspace(1, 0, b)
    return s


def noise(dur):
    return rng.uniform(-1, 1, n_of(dur))


def filt(sig, kind, f, order=2):
    nyq = SR / 2
    if kind == "bp":
        sos = butter(order, [f[0] / nyq, min(f[1] / nyq, 0.99)], btype="band", output="sos")
    else:
        sos = butter(order, min(f / nyq, 0.99), btype="low" if kind == "lp" else "high", output="sos")
    return sosfilt(sos, sig)


def sweep_bp(sig, fc, q=1.5):
    """Полосовой фильтр с плавающей частотой (state-variable), fc — массив той же длины."""
    out = np.zeros_like(sig)
    low = band = 0.0
    damp = 1.0 / q
    for i in range(len(sig)):
        f = 2 * np.sin(np.pi * min(fc[i], SR / 6) / SR)
        high = sig[i] - low - damp * band
        band += f * high
        low += f * band
        out[i] = band
    return out


def sweep_lp(sig, fc):
    out = np.zeros_like(sig)
    y = 0.0
    for i in range(len(sig)):
        a = 1 - np.exp(-2 * np.pi * fc[i] / SR)
        y += a * (sig[i] - y)
        out[i] = y
    return out


def mix(*parts):
    """parts: (сигнал, задержка в секундах, громкость)."""
    n = max(n_of(d) + len(s) for s, d, _ in parts)
    out = np.zeros(n)
    for s, d, g in parts:
        i = n_of(d)
        out[i:i + len(s)] += s * g
    return out


def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12)


# --- Инструменты ------------------------------------------------------------------

def marimba(f, dur=0.6, bright=1.0):
    e = env(dur, 0.002, 0.18 + 60.0 / f)
    s = osc(f, dur) + 0.35 * bright * osc(f * 3.93, dur) * env(dur, 0.001, 0.04)
    s += 0.12 * bright * osc(f * 9.2, dur) * env(dur, 0.001, 0.012)
    return fade(s * e, 0.001, 0.02)


def bell(f, dur=1.2):
    parts = [(1, 1.0, 0.9), (2.76, 0.45, 0.35), (5.4, 0.25, 0.15), (8.93, 0.12, 0.07)]
    s = sum(a * osc(f * r, dur) * env(dur, 0.002, d) for r, a, d in parts)
    return fade(s, 0.001, 0.03)


def pluck_bass(f, dur=0.4):
    s = osc(f, dur, "saw") * env(dur, 0.003, 0.22)
    s = filt(s, "lp", 900)
    s += 0.6 * osc(f, dur) * env(dur, 0.003, 0.3)
    return fade(s, 0.002, 0.03)


def pad(freqs, dur):
    s = np.zeros(n_of(dur))
    for f in freqs:
        for det in (0.997, 1.003):
            s += osc(f * det, dur, "tri")
    a = np.minimum(tt(dur) / 0.35, 1.0) * np.minimum((dur - tt(dur)) / 0.4, 1.0)
    return filt(s * a / (2 * len(freqs)), "lp", 1800)


def kick(dur=0.32):
    f = 45 + 110 * np.exp(-tt(dur) / 0.035)
    s = osc(f, dur) * env(dur, 0.001, 0.13)
    s += 0.3 * filt(noise(dur), "lp", 3000) * env(dur, 0.0005, 0.006)
    return fade(s, 0.0005, 0.02)


def clap(dur=0.22):
    nz = filt(noise(dur), "bp", (900, 4500))
    e = env(dur, 0.001, 0.06)
    for a, b in ((0.005, 0.009), (0.014, 0.018)):  # тройной «хлоп»: два коротких провала
        e[n_of(a):n_of(b)] *= 0.15
    s = nz * e + 0.35 * osc(190, dur) * env(dur, 0.001, 0.04)
    return fade(s, 0.0005, 0.02)


def hat(dur=0.06, decay=0.015):
    return fade(filt(noise(dur), "hp", 7000) * env(dur, 0.0005, decay), 0.0003, 0.01)


def shaker(dur=0.09):
    return fade(filt(noise(dur), "bp", (4000, 9000)) * env(dur, 0.012, 0.03), 0.001, 0.01)


def woodblock(f=1200, dur=0.1):
    s = osc(f, dur) + 0.5 * osc(f * 2.3, dur) * env(dur, 0.0005, 0.01)
    return fade(s * env(dur, 0.0005, 0.03), 0.0005, 0.01)


# --- Звуки --------------------------------------------------------------------------

def whoosh(dur, f0, f1, q=1.2):
    nz = noise(dur)
    fc = glide(f0, f1, dur)
    x = tt(dur) / dur
    shape = np.sin(np.pi * np.minimum(x * 1.4, 1.0)) ** 1.5
    return fade(sweep_bp(nz, fc, q) * shape, 0.002, 0.02)


def sfx_attack():
    return mix((whoosh(0.17, 500, 2600, 1.6), 0, 1.0),
               (woodblock(2200, 0.03), 0.0, 0.08))


def sfx_hit(variant):
    f0, f1, tone = [(260, 70, 540), (230, 60, 610), (290, 80, 480)][variant]
    d = 0.26
    body = osc(glide(f0, f1, d), d) * env(d, 0.001, 0.07)
    bonk = (osc(glide(tone, tone * 0.8, d), d) + 0.4 * osc(tone * 2.7, d)) * env(d, 0.001, 0.035)
    thwack = filt(noise(d), "bp", (900, 3500)) * env(d, 0.0005, 0.022)
    click = filt(noise(d), "hp", 4000) * env(d, 0.0002, 0.003)
    return fade(body * 1.0 + bonk * 0.45 + thwack * 0.7 + click * 0.5, 0.0005, 0.03)


def sfx_flip():
    clack = lambda f: (osc(f, 0.08) + 0.6 * osc(f * 1.58, 0.08)) * env(0.08, 0.0005, 0.018)
    d = 0.6
    t = tt(d)
    f = glide(170, 430, d) * (1 + 0.22 * np.sin(2 * np.pi * 17 * t) * np.exp(-t / 0.35))
    boing = (osc(f, d) + 0.25 * osc(f * 2, d)) * env(d, 0.004, 0.2)
    return mix((clack(950), 0, 0.6), (clack(1300), 0.055, 0.5), (boing, 0.03, 0.75),
               (whoosh(0.2, 800, 2500), 0, 0.4))


def sfx_get_up():
    d = 0.16
    hup = osc(glide(330, 820, d), d, "tri") * env(d, 0.004, 0.06)
    return mix((hup, 0, 0.8), (woodblock(900, 0.06), 0.0, 0.25), (woodblock(1400, 0.06), 0.09, 0.2))


def sfx_stun():
    parts = []
    for i in range(4):
        d = 0.08
        f = np.concatenate([glide(2600, 3700, d * 0.6), glide(3700, 3000, d * 0.4)])
        f = f[:n_of(d)] if len(f) >= n_of(d) else np.pad(f, (0, n_of(d) - len(f)), mode="edge")
        chirp = osc(f, d) * np.sin(np.pi * tt(d) / d) ** 2
        parts.append((chirp, i * 0.13 + (0.02 if i % 2 else 0), 0.35 if i % 2 else 0.45))
    return mix(*parts)


def sfx_spawn():
    d = 0.12
    plop = osc(glide(700, 180, d), d) * env(d, 0.002, 0.05)
    parts = [(plop, 0, 0.8)]
    for i, m in enumerate((84, 88, 91)):
        parts.append((marimba(midi(m), 0.25), 0.07 + i * 0.045, 0.22))
    return mix(*parts)


def sfx_ko():
    d = 0.7
    t = tt(d)
    splash = sweep_lp(noise(d), 7000 * np.exp(-t / 0.18) + 600) * env(d, 0.003, 0.17)
    splash += 0.6 * filt(noise(d), "hp", 3000) * env(d, 0.001, 0.05)
    parts = [(splash, 0, 0.9), (kick(0.25), 0, 0.5)]
    for _ in range(9):
        bd = rng.uniform(0.025, 0.05)
        f0 = rng.uniform(380, 700)
        bub = osc(glide(f0, f0 * 2.2, bd), bd) * np.sin(np.pi * tt(bd) / bd)
        parts.append((bub, rng.uniform(0.06, 0.45), rng.uniform(0.12, 0.25)))
    wd = 0.85
    wt = tt(wd)
    wf = glide(480, 1900, wd) * (1 + 0.015 * np.sin(2 * np.pi * 6 * wt))
    whistle = osc(wf, wd) * np.minimum(wt / 0.06, 1) * np.minimum((wd - wt) / 0.15, 1)
    parts.append((whistle, 0.22, 0.32))
    for i, m in enumerate((96, 100, 103, 108)):
        parts.append((bell(midi(m), 0.5), 0.95 + i * 0.06, 0.12))
    return mix(*parts)


def sfx_land():
    d = 0.45
    thump = osc(glide(110, 38, d), d) * env(d, 0.001, 0.12)
    rumble = filt(noise(d), "lp", 500) * env(d, 0.002, 0.1)
    debris = filt(noise(d), "bp", (1500, 5000)) * env(d, 0.001, 0.03)
    return mix((thump, 0, 1.0), (rumble, 0, 0.7), (debris, 0.01, 0.3))


def sfx_ability_rhino():
    d = 0.5
    t = tt(d)
    f = glide(65, 150, d) * (1 + 0.04 * np.sin(2 * np.pi * 28 * t))
    growl = filt(osc(f, d, "saw"), "lp", 1100) * np.minimum(t / 0.05, 1) * env(d, 0, 0.25, 0.15)
    snort = filt(noise(0.14), "bp", (300, 1400)) * env(0.14, 0.01, 0.04)
    return mix((growl, 0, 0.8), (snort, 0, 0.6), (whoosh(0.4, 300, 1800, 1.0), 0.1, 0.7))


def sfx_ability_mantis():
    d = 0.7
    shing = sum(a * osc(1250 * r, d) * env(d, 0.002, dc)
                for r, a, dc in [(1, 1.0, 0.25), (2.76, 0.6, 0.15), (5.4, 0.35, 0.08), (8.9, 0.2, 0.05)])
    return mix((whoosh(0.15, 1500, 6000, 2.0), 0, 0.6), (shing, 0.06, 0.35))


def sfx_parried():
    d = 0.8
    clang = sum(a * osc(1500 * r, d) * env(d, 0.0005, dc)
                for r, a, dc in [(1, 1.0, 0.3), (2.0, 0.5, 0.2), (3.01, 0.4, 0.12), (4.2, 0.3, 0.08), (5.43, 0.25, 0.05)])
    hitn = filt(noise(0.1), "hp", 2000) * env(0.1, 0.0005, 0.015)
    parts = [(clang, 0, 0.3), (hitn, 0, 0.5), (sfx_hit(1), 0, 0.5)]
    for i, m in enumerate((88, 92, 95, 100)):
        parts.append((bell(midi(m), 0.4), 0.08 + i * 0.04, 0.12))
    return mix(*parts)


def sfx_ability_ant():
    d = 0.32
    t = tt(d)
    f = glide(240, 950, d) * (1 + 0.12 * np.sin(2 * np.pi * 24 * t))
    boing = (osc(f, d) + 0.2 * osc(f * 2, d)) * env(d, 0.003, 0.14)
    return mix((boing, 0, 0.7), (whoosh(0.25, 600, 3000, 1.4), 0, 0.4))


def sfx_ability_firefly():
    zd = 0.12
    zap = osc(glide(3200, 600, zd), zd, "square") * env(zd, 0.001, 0.05)
    zap = filt(zap, "lp", 6000)
    parts = [(zap, 0, 0.35), (filt(noise(0.5), "hp", 6000) * env(0.5, 0.01, 0.15), 0.02, 0.25)]
    for i, m in enumerate((84, 88, 91, 96, 100)):
        parts.append((bell(midi(m), 0.45), 0.03 + i * 0.035, 0.16))
    return mix(*parts)


def sfx_ability_dragonfly():
    d = 0.65
    t = tt(d)
    fc = 350 + 1300 * np.sin(np.pi * np.minimum(t / d * 1.3, 1)) ** 2
    wind = sweep_bp(noise(d), fc, 0.9) * np.sin(np.pi * t / d) ** 1.2
    buzz = filt(osc(120, d, "saw"), "lp", 1500) * (0.5 + 0.5 * np.sin(2 * np.pi * 38 * t)) * env(d, 0.02, 0.2)
    return mix((wind, 0, 1.0), (buzz, 0, 0.2))


def sfx_ability():
    d = 0.35
    rise = osc(glide(300, 1200, d), d, "tri") * np.sin(np.pi * tt(d) / d)
    return mix((rise, 0, 0.5), (whoosh(0.3, 600, 3000), 0, 0.5))


def sfx_ability_ladybug():
    d = 0.9
    t = tt(d)
    f = 180 + 90 * np.sin(2 * np.pi * 9 * t)
    whir = filt(osc(f, d, "saw"), "lp", 1600) * np.sin(np.pi * t / d) ** 0.7
    air = sweep_bp(noise(d), 600 + 500 * np.sin(2 * np.pi * 9 * t) ** 2, 1.2) * np.sin(np.pi * t / d)
    return mix((whir, 0, 0.5), (air, 0, 0.8), (woodblock(900, 0.08), 0, 0.4))


def sfx_ability_stag():
    d = 0.5
    clamp = mix((woodblock(700, 0.09), 0, 0.9), (woodblock(1050, 0.08), 0.05, 0.7))
    toss = whoosh(0.4, 250, 2500, 1.1)
    thud = osc(glide(140, 55, 0.2), 0.2) * env(0.2, 0.002, 0.06)
    return mix((clamp, 0, 0.8), (toss, 0.08, 0.8), (thud, 0.42, 0.9), (sfx_hit(2), 0.42, 0.4))


def sfx_ability_bumblebee():
    d = 1.0
    t = tt(d)
    buzz = filt(osc(150 + 40 * t, d, "saw"), "lp", 1800) * (0.6 + 0.4 * np.sin(2 * np.pi * 45 * t)) * np.minimum(t / 0.6, 1)
    swirl = sweep_bp(noise(d), 400 + 1200 * t, 1.0) * np.minimum(t / 0.5, 1)
    pop = mix((kick(0.25), 0, 1.0), (filt(noise(0.15), "bp", (800, 4000)) * env(0.15, 0.001, 0.03), 0, 0.6))
    return mix((buzz[: n_of(0.75)], 0, 0.45), (swirl[: n_of(0.75)], 0, 0.5), (pop, 0.72, 0.9))


def sfx_ability_bombardier():
    d = 0.7
    t = tt(d)
    steam = filt(noise(d), "hp", 1500) * env(d, 0.005, 0.25)
    boom = osc(glide(110, 45, 0.3), 0.3) * env(0.3, 0.001, 0.1)
    rocket = whoosh(0.5, 2500, 400, 1.4)
    return mix((boom, 0, 0.9), (steam, 0, 0.6), (rocket, 0.05, 0.6))


def sfx_pickup():
    parts = []
    for i, m in enumerate((79, 83, 86, 91)):
        parts.append((bell(midi(m), 0.35), i * 0.05, 0.3))
    return mix(*parts)


def sfx_shot():
    d = 0.18
    pew = osc(glide(2200, 500, d), d, "tri") * env(d, 0.001, 0.06)
    return mix((pew, 0, 0.7), (filt(noise(0.05), "hp", 5000) * env(0.05, 0.0005, 0.01), 0, 0.3))


def sfx_ui_hover():
    d = 0.05
    return osc(1900, d) * env(d, 0.001, 0.01)


def sfx_ui_click():
    d = 0.09
    pop = osc(glide(950, 480, d), d) * env(d, 0.001, 0.03)
    return mix((pop, 0, 0.9), (woodblock(2400, 0.04), 0, 0.15))


def sfx_ui_lock():
    parts = [(marimba(midi(79), 0.35), 0, 0.6), (marimba(midi(84), 0.5), 0.07, 0.7)]
    for i, m in enumerate((96, 100, 103)):
        parts.append((bell(midi(m), 0.35), 0.1 + i * 0.03, 0.1))
    return mix(*parts)


def sfx_count():
    return mix((marimba(midi(81), 0.45), 0, 0.8), (marimba(midi(69), 0.45), 0, 0.4))


def sfx_go():
    d = 0.9
    chord = sum(filt(osc(midi(m), d, "square"), "lp", 3500) for m in (72, 76, 79, 84)) * env(d, 0.005, 0.3, 0.12)
    crash = filt(noise(d), "hp", 3000) * env(d, 0.001, 0.25)
    parts = [(chord, 0, 0.25), (crash, 0, 0.25), (kick(), 0, 0.6), (whoosh(0.3, 400, 3000), 0, 0.3)]
    for i, m in enumerate((84, 88, 91, 96)):
        parts.append((marimba(midi(m), 0.4), i * 0.025, 0.2))
    return mix(*parts)


def sfx_title():
    return mix((whoosh(0.45, 300, 1800, 0.9), 0, 0.6), (bell(midi(91), 0.6), 0.12, 0.08))


def sfx_tick():
    return woodblock(1250, 0.1)


def sfx_victory():
    parts = []
    notes = [(72, 0.0), (76, 0.11), (79, 0.22), (84, 0.33)]
    for m, s in notes:
        parts.append((marimba(midi(m), 0.4), s, 0.5))
        parts.append((filt(osc(midi(m), 0.12, "square"), "lp", 2500) * env(0.12, 0.003, 0.08), s, 0.12))
    d = 1.6
    held = sum(filt(osc(midi(m) * det, d, "square"), "lp", 2800)
               for m in (72, 76, 79, 84) for det in (0.998, 1.002))
    held *= np.minimum(tt(d) / 0.02, 1) * env(d, 0, 0.5, 0.35)
    parts += [(held, 0.46, 0.07), (marimba(midi(84), 0.8), 0.46, 0.5), (marimba(midi(88), 0.8), 0.46, 0.35),
              (kick(), 0.46, 0.5), (filt(noise(1.0), "hp", 4000) * env(1.0, 0.001, 0.35), 0.46, 0.18)]
    for i in range(8):
        parts.append((bell(midi(int(rng.choice([96, 100, 103, 108]))), 0.5), 0.55 + i * 0.09, 0.07))
    return mix(*parts)


def sfx_draw():
    parts = []
    for i, (m, d) in enumerate([(67, 0.32), (66, 0.32), (65, 0.32), (64, 0.9)]):
        t = tt(d)
        vib = 1 + (0.018 * np.sin(2 * np.pi * 6 * t) if i == 3 else 0)
        f = midi(m) * vib * (1 - 0.01 * np.exp(-t / 0.03))
        s = filt(osc(f, d, "saw"), "lp", 900 + 600 * np.exp(-i * 0.3)) * np.minimum(t / 0.02, 1)
        s = fade(s * env(d, 0, 0.5 if i == 3 else 0.2, 0.05), 0.005, 0.06)
        parts.append((s, i * 0.34, 0.5))
    return mix(*parts)


SFX = {
    "attack": (sfx_attack, 0.55),
    "hit_1": (lambda: sfx_hit(0), 0.9),
    "hit_2": (lambda: sfx_hit(1), 0.9),
    "hit_3": (lambda: sfx_hit(2), 0.9),
    "flip": (sfx_flip, 0.85),
    "get_up": (sfx_get_up, 0.6),
    "stun": (sfx_stun, 0.45),
    "spawn": (sfx_spawn, 0.6),
    "knock_out": (sfx_ko, 0.9),
    "land": (sfx_land, 0.85),
    "ability": (sfx_ability, 0.6),
    "ability_rhino_beetle": (sfx_ability_rhino, 0.8),
    "ability_mantis": (sfx_ability_mantis, 0.8),
    "parried": (sfx_parried, 0.95),
    "ability_ant": (sfx_ability_ant, 0.65),
    "ability_firefly": (sfx_ability_firefly, 0.6),
    "ability_dragonfly": (sfx_ability_dragonfly, 0.7),
    "ability_ladybug": (sfx_ability_ladybug, 0.7),
    "ability_stag_beetle": (sfx_ability_stag, 0.85),
    "ability_bumblebee": (sfx_ability_bumblebee, 0.8),
    "ability_bombardier": (sfx_ability_bombardier, 0.8),
    "pickup": (sfx_pickup, 0.6),
    "shot": (sfx_shot, 0.5),
    "ui_hover": (sfx_ui_hover, 0.25),
    "ui_click": (sfx_ui_click, 0.55),
    "ui_lock": (sfx_ui_lock, 0.6),
    "count": (sfx_count, 0.6),
    "go": (sfx_go, 0.85),
    "title": (sfx_title, 0.45),
    "tick": (sfx_tick, 0.45),
    "victory": (sfx_victory, 0.9),
    "draw": (sfx_draw, 0.7),
}


# --- Музыка ---------------------------------------------------------------------------

class Track:
    def __init__(self, bpm, bars):
        self.step = 60.0 / bpm / 4  # шестнадцатая
        self.n = n_of(self.step * 16 * bars)
        self.buf = np.zeros((self.n, 2))

    def add(self, sig, step, gain=1.0, pan=0.0, swing=0.0):
        t = step * self.step + (swing * self.step if step % 2 else 0.0)
        i = n_of(t) % self.n
        l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
        idx = (np.arange(len(sig)) + i) % self.n  # хвосты заворачиваются в начало: бесшовная петля
        np.add.at(self.buf[:, 0], idx, sig * gain * l * 1.414)
        np.add.at(self.buf[:, 1], idx, sig * gain * r * 1.414)


def chord_tones(root, kind):
    iv = {"m": (0, 3, 7), "M": (0, 4, 7), "M7": (0, 4, 7, 11), "m7": (0, 3, 7, 10)}[kind]
    return [root + i for i in iv]


def music_battle():
    bpm, bars = 128, 16
    tr = Track(bpm, bars)
    prog = [(57, "m"), (53, "M"), (48, "M"), (55, "M"), (57, "m"), (53, "M"), (55, "M"), (52, "M")]
    # Мелодия, шаги-шестнадцатые: (шаг, нота, длина в шагах)
    a_melody = [
        [(0, 69, 2), (2, 72, 2), (4, 76, 2), (6, 81, 3), (10, 79, 2), (12, 76, 4)],
        [(0, 77, 2), (2, 76, 2), (4, 72, 2), (6, 69, 3), (10, 72, 2), (12, 77, 4)],
        [(0, 76, 2), (2, 79, 2), (4, 84, 3), (8, 79, 2), (10, 76, 2), (12, 79, 4)],
        [(0, 74, 2), (2, 79, 2), (4, 83, 3), (8, 81, 2), (10, 79, 2), (12, 74, 4)],
        [(0, 69, 2), (2, 72, 2), (4, 76, 2), (6, 81, 3), (10, 83, 2), (12, 84, 4)],
        [(0, 81, 2), (2, 77, 2), (4, 72, 2), (6, 77, 3), (10, 76, 2), (12, 72, 4)],
        [(0, 71, 2), (2, 74, 2), (4, 79, 2), (6, 83, 3), (10, 81, 2), (12, 79, 4)],
        [(0, 80, 3), (4, 76, 2), (6, 71, 2), (8, 74, 2), (10, 76, 6)],
    ]
    for bar in range(bars):
        root, kind = prog[bar % 8]
        tones = chord_tones(root, kind)
        base = bar * 16
        section_b = bar >= 8
        # Ударные
        for s in (0, 8):
            tr.add(kick(), base + s, 0.75)
        if bar % 2 == 1:
            tr.add(kick(), base + 10, 0.5)
        for s in (4, 12):
            tr.add(clap(), base + s, 0.38, 0.1)
        for s in range(0, 16, 2):
            tr.add(hat(), base + s, 0.10 if s % 4 == 0 else 0.17, -0.3)
        if section_b:
            for s in range(1, 16, 2):
                tr.add(shaker(), base + s, 0.07, 0.4)
        # Бас
        b = root - 12 if root >= 52 else root
        for s, m, ln in [(0, b, 2), (3, b, 1), (6, b + 12, 2), (8, b, 2), (11, b, 1), (14, b + 7, 2)]:
            tr.add(pluck_bass(midi(m), ln * tr.step + 0.08), base + s, 0.42)
        # Подклад
        tr.add(pad([midi(m + 12) for m in tones], 16 * tr.step), base, 0.11)
        if not section_b:
            for s, m, ln in a_melody[bar % 8]:
                tr.add(marimba(midi(m), ln * tr.step + 0.25), base + s, 0.32, 0.15)
        else:
            # Часть B: бегущее арпеджио + колокольчик держит верхний тон аккорда.
            arp = [tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[0] + 24]
            order = [0, 1, 2, 3, 2, 1, 2, 3, 0, 1, 2, 3, 2, 3, 1, 2]
            for s in range(16):
                tr.add(marimba(midi(arp[order[s]]), 0.22, 0.6), base + s, 0.15, -0.35 if s % 2 else 0.35)
            for s, m, ln in a_melody[bar % 8][::2]:
                tr.add(bell(midi(m), 0.9), base + s, 0.13, 0.1)
    return tr.buf


def music_menu():
    bpm, bars = 92, 16
    tr = Track(bpm, bars)
    prog = [(53, "M7"), (52, "m7"), (50, "m7"), (48, "M7")]
    melody = [
        [(0, 81, 4), (6, 79, 2), (8, 76, 4), (12, 77, 4)],
        [(0, 79, 6), (8, 74, 2), (10, 76, 2), (12, 71, 4)],
        [(0, 77, 4), (4, 81, 2), (6, 84, 4), (12, 81, 4)],
        [(0, 79, 6), (6, 76, 2), (8, 71, 4), (12, 72, 4)],
    ]
    for bar in range(bars):
        root, kind = prog[bar % 4]
        tones = chord_tones(root, kind)
        base = bar * 16
        tr.add(pad([midi(m + 12) for m in tones], 16 * tr.step), base, 0.13)
        tr.add(pluck_bass(midi(root - 12), 6 * tr.step), base, 0.34)
        tr.add(pluck_bass(midi(root - 12 + 7), 4 * tr.step), base + 10, 0.22)
        up = [tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[3] + 12, tones[1] + 24, tones[3] + 12, tones[2] + 12, tones[1] + 12]
        for i, s in enumerate(range(0, 16, 2)):
            tr.add(marimba(midi(up[i]), 0.5, 0.7), base + s, 0.17 if i % 2 == 0 else 0.12, -0.3 if i % 2 else 0.3, swing=0.0)
        for s in range(0, 16, 2):
            tr.add(shaker(), base + s + 1, 0.05, 0.5)
        tr.add(woodblock(900, 0.08), base + 4, 0.06, -0.2)
        tr.add(woodblock(900, 0.08), base + 12, 0.06, -0.2)
        if bar >= 4:
            tr.add(kick(0.25), base, 0.32)
            tr.add(kick(0.25), base + 10, 0.2)
        if bar >= 8:
            for s, m, ln in melody[bar % 4]:
                tr.add(bell(midi(m), ln * tr.step + 0.6), base + s, 0.16, 0.05)
    return tr.buf


# --- Запись -----------------------------------------------------------------------------

def write_wav(path, data, channels=1):
    data = np.clip(data, -1, 1)
    pcm = (data * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def normalize(sig, peak):
    m = np.max(np.abs(sig))
    return sig / m * peak if m > 0 else sig


def main():
    """Без аргументов — всё; иначе только перечисленные звуки: python3 generate.py pickup shot"""
    import sys
    only = set(sys.argv[1:])
    os.makedirs(SFX_DIR, exist_ok=True)
    os.makedirs(MUSIC_DIR, exist_ok=True)
    for name, (fn, peak) in SFX.items():
        if only and name not in only:
            continue
        sig = fade(normalize(fn(), peak), 0.0005, 0.01)
        write_wav(os.path.join(SFX_DIR, name + ".wav"), sig)
        print("sfx", name, f"{len(sig) / SR:.2f}s")
    for name, fn in (("battle", music_battle), ("menu", music_menu)):
        if only and name not in only:
            continue
        buf = normalize(fn(), 0.8)
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, name + ".wav")
            write_wav(wav, buf.reshape(-1), 2)
            out = os.path.join(MUSIC_DIR, name + ".ogg")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", out], check=True)
        print("music", name, f"{len(buf) / SR:.1f}s")


if __name__ == "__main__":
    main()
