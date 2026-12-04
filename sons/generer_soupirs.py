#!/usr/bin/env python3
"""Génère les soupirs de la porte (bibliothèque standard seulement).
Lancer : python3 sons/generer_soupirs.py
Chaque son est court (≤ 1,8 s) et commence fort : il doit être entendu avant
que l'écran soit fermé et que le Mac s'endorme."""
import math, random, struct, wave, os

SR = 44100
DOSSIER = os.path.dirname(os.path.abspath(__file__))
random.seed(42)


class Passebande:
    """Filtre résonant (biquad) dont on peut faire glisser la fréquence."""
    def __init__(self):
        self.x1 = self.x2 = self.y1 = self.y2 = 0.0
        self.regler(1000, 5)

    def regler(self, f, q):
        w = 2 * math.pi * f / SR
        a = math.sin(w) / (2 * q)
        a0 = 1 + a
        self.b0, self.b2 = a / a0, -a / a0
        self.a1, self.a2 = -2 * math.cos(w) / a0, (1 - a) / a0

    def __call__(self, x):
        y = self.b0 * x + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2
        self.x2, self.x1, self.y2, self.y1 = self.x1, x, self.y1, y
        return y


def lerp(a, b, t):
    return a + (b - a) * t


def souffle(duree, inspir, f1, f2, voix=0.0, hauteur=(130, 90), souffle_amt=1.0, attaque=0.03):
    """Un soupir : inspiration courte puis expiration qui retombe.
    f1/f2 : formants (début, fin) en Hz ; voix : part de « ahhh » chanté."""
    n = int(SR * duree)
    n_in = int(SR * inspir)
    fa, fb, fc = Passebande(), Passebande(), Passebande()
    out, phase = [], 0.0
    for i in range(n):
        if i % 64 == 0:
            if i < n_in:  # inspiration : sifflante, aiguë
                t = i / max(1, n_in)
                fa.regler(2400, 2.5); fb.regler(4200, 3); fc.regler(1500, 3)
            else:
                t = (i - n_in) / max(1, n - n_in)
                fa.regler(lerp(*f1, t), 4); fb.regler(lerp(*f2, t), 5); fc.regler(lerp(2600, 2200, t), 4)
        if i < n_in:
            t = i / max(1, n_in)
            env = 0.35 * math.sin(math.pi * t) ** 1.5
            v = 0.0
        else:
            t = (i - n_in) / max(1, n - n_in)
            a = min(1.0, (i - n_in) / (SR * attaque))
            env = a * (1 - t) ** 1.6
            f0 = (hauteur(t) if callable(hauteur) else lerp(*hauteur, t)) \
                * (1 + 0.01 * math.sin(2 * math.pi * 5 * i / SR))
            phase += 2 * math.pi * f0 / SR
            # source voisée : dents de scie douce
            v = sum(math.sin(k * phase) / k for k in range(1, 12)) * voix * (1 - t * 0.5)
        bruit = random.uniform(-1, 1) * souffle_amt
        s = bruit + v
        out.append(env * (fa(s) * 1.0 + fb(s) * 0.45 + fc(s) * 0.25))
    return out


def robot(duree):
    """Gémissement de robot : voyelle « ooooh » qui descend, un peu métallique."""
    n = int(SR * duree)
    fa, fb = Passebande(), Passebande()
    out, phase = [], 0.0
    for i in range(n):
        t = i / n
        if i % 64 == 0:
            fa.regler(lerp(700, 380, t), 6); fb.regler(lerp(1150, 800, t), 8)
        f0 = lerp(170, 70, t ** 0.8) * (1 + 0.03 * math.sin(2 * math.pi * 6 * i / SR))
        phase += 2 * math.pi * f0 / SR
        saw = ((phase / (2 * math.pi)) % 1.0) * 2 - 1
        s = fa(saw) + 0.6 * fb(saw)
        s = round(s * 10) / 10  # léger effet « bitcrush »
        env = min(1.0, i / (SR * 0.02)) * (1 - t) ** 0.8
        out.append(s * env)
    return out


def trombone(duree_note=0.24, derniere=0.6):
    notes = [(293.66, duree_note), (277.18, duree_note), (261.63, duree_note), (246.94, derniere)]
    out = []
    for idx, (freq, dur) in enumerate(notes):
        n = int(SR * dur)
        phase = 0.0
        for i in range(n):
            t = i / SR
            f = freq * (1 + (0.015 * math.sin(2 * math.pi * 6 * t) if idx == 3 and t > 0.12 else 0))
            phase += 2 * math.pi * f / SR
            ouv = min(1.0, t / 0.07)
            s = sum((ouv ** (k - 1)) * math.sin(k * phase) / k for k in range(1, 9))
            out.append(s * min(1.0, t / 0.02) * min(1.0, (dur - t) / 0.05))
        out += [0.0] * int(SR * 0.02)
    return out


def fredonnement(notes, f1=320, f2=1100):
    """« Mm-hmm ! » fredonné, bouche fermée, notes qui montent."""
    out = []
    phase = 0.0
    fa, fb = Passebande(), Passebande()
    fa.regler(f1, 5); fb.regler(f2, 6)
    for freq, dur in notes:
        n = int(SR * dur)
        for i in range(n):
            t = i / n
            f = freq * (1 + 0.04 * (1 - min(1, t * 6)) * -1)  # petite glissade vers la note
            phase += 2 * math.pi * f / SR
            src = sum(math.sin(k * phase) / k ** 1.3 for k in range(1, 10))
            env = min(1.0, i / (SR * 0.03)) * min(1.0, (n - i) / (SR * 0.06))
            out.append((fa(src) + 0.4 * fb(src)) * env)
        out += [0.0] * int(SR * 0.03)
    return out


def carillon(notes, duree=1.0):
    """Petit carillon qui monte : « ravie de vous servir »."""
    n = int(SR * duree)
    out = [0.0] * n
    for k, freq in enumerate(notes):
        debut = int(SR * 0.11 * k)
        for i in range(debut, n):
            t = (i - debut) / SR
            env = math.exp(-t * 4.5) * min(1.0, t / 0.004)
            out[i] += env * (math.sin(2 * math.pi * freq * t) + 0.3 * math.sin(2 * math.pi * freq * 2.76 * t)
                             + 0.12 * math.sin(2 * math.pi * freq * 5.4 * t))
    return out


def ecrire(nom, samples):
    pic = max(abs(s) for s in samples) or 1.0
    # 8 ms de fondu à la fin pour éviter un clic
    fin = int(SR * 0.008)
    for k in range(fin):
        samples[-1 - k] *= k / fin
    os.makedirs(os.path.dirname(os.path.join(DOSSIER, nom)), exist_ok=True)
    chemin = os.path.join(DOSSIER, nom + ".wav")
    with wave.open(chemin, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(s / pic * 0.89 * 32767)) for s in samples))
    print(f"{nom:24s} {len(samples) / SR:.2f} s")


# --- Soupirs tristes (Marvin) : la voix descend ---
ecrire("triste/soupir-las", souffle(1.0, 0.22, (900, 450), (1500, 1000), voix=0.08, hauteur=(120, 85)))
ecrire("triste/long-soupir-existentiel", souffle(1.8, 0.4, (850, 380), (1300, 900), voix=0.25, hauteur=(150, 80)))
ecrire("triste/soupir-agace", souffle(0.6, 0.0, (700, 400), (1300, 1000), voix=0.05, hauteur=(110, 90), attaque=0.01))
ecrire("triste/gemissement-de-robot", robot(1.5))
ecrire("triste/trombone-triste", trombone())

# --- Soupirs heureux (les portes du Cœur en Or) : la voix monte, timbre ouvert ---
ecrire("heureux/ahhh-satisfait", souffle(1.2, 0.25, (850, 750), (1350, 1250), voix=0.45,
       hauteur=lambda t: 175 + 60 * math.sin(math.pi * min(1, t * 1.4)) - 25 * t))
ecrire("heureux/petit-soupir-content", souffle(0.7, 0.12, (800, 700), (1400, 1300), voix=0.3,
       hauteur=lambda t: 160 + 70 * t))
ecrire("heureux/fredonnement-joyeux", fredonnement([(196.0, 0.28), (246.94, 0.55)]))
ecrire("heureux/carillon-ravi", carillon([523.25, 659.25, 783.99, 1046.5]))
