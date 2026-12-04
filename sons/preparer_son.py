#!/usr/bin/env python3
"""Prépare n'importe quel son (mp3, m4a, wav, aiff…) pour Porte Soupirante.

  python3 sons/preparer_son.py ENTREE DESTINATION [--max SECONDES]

  DESTINATION : dossier/nom sans extension, par ex. triste/mon-soupir ou heureux/mon-ahhh
  --max       : durée maximale (défaut 1.8 s ; 2.5 s conseillé pour un bâillement)

Ce que ça fait :
  1. convertit en WAV mono 44,1 kHz (avec afconvert, fourni avec macOS) ;
  2. coupe le silence au début (sinon le soupir part en retard) et à la fin ;
  3. raccourcit à --max secondes avec un fondu de sortie ;
  4. égalise le volume (pic à 89 %).
"""
import argparse, os, struct, subprocess, tempfile, wave

SR = 44100
DOSSIER = os.path.dirname(os.path.abspath(__file__))


def lire_wav(chemin):
    with wave.open(chemin) as w:
        n = w.getnframes()
        return list(struct.unpack("<%dh" % n, w.readframes(n)))


def preparer(entree, destination, duree_max):
    if not os.path.isfile(entree):
        raise SystemExit(f"Fichier introuvable : {entree}\n"
                         "Astuce : tape la commande jusqu'au nom du fichier, puis glisse le fichier "
                         "depuis le Finder dans le Terminal pour coller son chemin exact.")
    with tempfile.TemporaryDirectory() as tmp:
        brut = os.path.join(tmp, "brut.wav")
        r = subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@%d" % SR, "-c", "1", entree, brut],
                           capture_output=True, text=True)
        if r.returncode != 0:
            raise SystemExit(f"macOS ne sait pas lire ce fichier audio : {entree}\n"
                             "Formats acceptés : mp3, m4a, wav, aiff, caf. (Pour un .ogg, convertis-le d'abord.)")
        s = [x / 32768 for x in lire_wav(brut)]
    if not any(s):
        raise SystemExit(f"Ce fichier est silencieux : {entree}")

    pic = max(abs(x) for x in s) or 1.0
    seuil = 0.04 * pic
    debut = next(i for i, x in enumerate(s) if abs(x) > seuil)
    fin = len(s) - next(i for i, x in enumerate(reversed(s)) if abs(x) > seuil * 0.5)
    debut = max(0, debut - int(SR * 0.015))      # garde 15 ms avant l'attaque
    fin = min(len(s), fin + int(SR * 0.08))      # et 80 ms de queue
    silence_coupe = debut / SR
    s = s[debut:fin]

    coupe = len(s) > SR * duree_max
    if coupe:
        s = s[: int(SR * duree_max)]
    fondu = int(SR * (0.25 if coupe else 0.02))
    for k in range(min(fondu, len(s))):
        s[-1 - k] *= k / fondu
    for k in range(min(int(SR * 0.004), len(s))):  # micro fondu d'entrée, évite un clic
        s[k] *= k / (SR * 0.004)

    pic = max(abs(x) for x in s) or 1.0
    chemin = os.path.join(DOSSIER, destination + ".wav")
    os.makedirs(os.path.dirname(chemin), exist_ok=True)
    with wave.open(chemin, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(x / pic * 0.89 * 32767)) for x in s))
    print(f"{destination:34s} {len(s) / SR:4.2f} s   silence coupé : {silence_coupe:.2f} s"
          + ("   (raccourci)" if coupe else ""))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description="Prépare un son pour Porte Soupirante.")
    p.add_argument("entree")
    p.add_argument("destination", help="ex. triste/mon-soupir")
    p.add_argument("--max", type=float, default=1.8, help="durée maximale en secondes")
    a = p.parse_args()
    preparer(a.entree, a.destination, a.max)
