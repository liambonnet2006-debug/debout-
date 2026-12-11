#!/usr/bin/env python3
"""Génère l'icône de l'app et les sonneries (synthèse, libres de droits).
Usage : python3 tools/generate_assets.py"""
import json, math, wave, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Debout", "Resources")
SR = 44100

# ---------------- Sonneries ----------------
def env(n, a=0.01, r=0.2):
    t = np.arange(n) / SR
    e = np.minimum(1, t / a) * np.exp(-t / r)
    return e

def tone(freq, dur, kind="sine", decay=0.35, vol=0.5):
    n = int(SR * dur); t = np.arange(n) / SR
    if kind == "sine":
        w = np.sin(2*np.pi*freq*t) + 0.3*np.sin(4*np.pi*freq*t) + 0.1*np.sin(6*np.pi*freq*t)
    elif kind == "square":
        w = np.sign(np.sin(2*np.pi*freq*t)) * 0.5 + 0.5*np.sin(2*np.pi*freq*t)
    else:  # bell
        w = np.sin(2*np.pi*freq*t) + 0.5*np.sin(2*np.pi*freq*2.76*t)*np.exp(-t*3)
    return w * env(n, r=decay) * vol

def seq(notes, kind, step, decay, vol, gain_ramp=True, total=28.0):
    out = np.zeros(int(SR*total))
    pos, i = 0, 0
    while pos < len(out):
        f = notes[i % len(notes)]
        if f:
            g = min(1.0, 0.35 + 0.65*pos/len(out)) if gain_ramp else 1.0  # crescendo
            s = tone(f, step*2.5, kind, decay, vol*g)
            end = min(len(out), pos+len(s)); out[pos:end] += s[:end-pos]
        pos += int(SR*step); i += 1
    return out

def write(name, data):
    data = data / max(1e-9, np.max(np.abs(data))) * 0.9
    pcm = (data * 32767).astype(np.int16)
    with wave.open(os.path.join(RES, "Sounds", name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())

N = lambda m: 440 * 2 ** ((m - 69) / 12)
os.makedirs(os.path.join(RES, "Sounds"), exist_ok=True)
# Aurore : arpège doux et montant (do majeur 9)
write("aurore.wav", seq([N(m) for m in [60, 64, 67, 71, 74, 71, 67, 64]], "bell", 0.18, 0.6, 0.6))
# Clairon : motif de fanfare carré
write("clairon.wav", seq([N(m) for m in [67, 67, 72, 0, 67, 72, 76, 0, 79, 76, 72, 0]], "square", 0.14, 0.18, 0.45))
# Digital : bips de réveil classiques
write("digital.wav", seq([N(88), 0, N(88), 0, N(88), 0, N(88), 0, 0, 0, 0, 0], "square", 0.08, 0.06, 0.4, gain_ramp=False))
# Pulse : basse rythmée + accord
write("pulse.wav", seq([N(m) for m in [45, 57, 45, 60, 45, 64, 45, 62]], "sine", 0.16, 0.25, 0.7))

# ---------------- Icône ----------------
S = 1024
img = Image.new("RGB", (S, S))
top, bottom = np.array([255, 196, 92]), np.array([255, 95, 70])
grad = np.linspace(0, 1, S)[:, None]
arr = (top * (1 - grad) + bottom * grad).astype(np.uint8)
img = Image.fromarray(np.repeat(arr[:, None, :], S, axis=1).reshape(S, S, 3))
d = ImageDraw.Draw(img)
# Soleil levant derrière un horizon
d.ellipse((262, 300, 762, 800), fill=(255, 241, 196))
for k in range(12):
    a = math.pi + k * math.pi / 11
    x1, y1 = 512 + 300 * math.cos(a), 550 + 300 * math.sin(a)
    x2, y2 = 512 + 390 * math.cos(a), 550 + 390 * math.sin(a)
    d.line((x1, y1, x2, y2), fill=(255, 241, 196), width=34)
d.rectangle((0, 600, S, S), fill=(61, 74, 143))
# Lit low-poly
d.polygon([(190, 700), (834, 700), (874, 830), (150, 830)], fill=(255, 255, 255))
d.polygon([(150, 830), (874, 830), (874, 880), (150, 880)], fill=(220, 226, 240))
d.rounded_rectangle((210, 640, 380, 710), radius=30, fill=(236, 240, 250))
# Éclair « compétition »
d.polygon([(560, 120), (430, 420), (530, 420), (470, 640), (650, 330), (545, 330), (620, 120)], fill=(61, 74, 143))
img = img.filter(ImageFilter.SMOOTH)
icon_dir = os.path.join(RES, "Assets.xcassets", "AppIcon.appiconset")
img.save(os.path.join(icon_dir, "icon-1024.png"))
json.dump({"images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
           "info": {"author": "xcode", "version": 1}}, open(os.path.join(icon_dir, "Contents.json"), "w"), indent=2)
print("ok")
