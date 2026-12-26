#!/usr/bin/env python3
"""Prüft in Uhr-Bildern, dass neben und über der Uhrzeit nichts durchscheint. Aufruf: uhrkopf.py <Bild> …

Links von der Uhrzeit liegt nur der dunkle Grund. Text, der beim Rollen dorthin läuft, wäre viel heller. Liest PNG ohne fremde Pakete."""
import struct
import sys
import zlib


def hellster_punkt(pfad):
    daten = open(pfad, "rb").read()
    stelle, gepackt = 8, b""
    while stelle < len(daten):
        laenge, = struct.unpack(">I", daten[stelle:stelle + 4])
        art, inhalt = daten[stelle + 4:stelle + 8], daten[stelle + 8:stelle + 8 + laenge]
        stelle += 12 + laenge
        if art == b"IHDR":
            breite, hoehe, tiefe, farbe = struct.unpack(">IIBB", inhalt[:10])
        elif art == b"IDAT":
            gepackt += inhalt
    kanaele, je = {2: 3, 6: 4}[farbe], tiefe // 8
    punkt, zeile = kanaele * je, breite * kanaele * je
    roh, davor, hell = zlib.decompress(gepackt), bytearray(breite * kanaele * je), 0
    # Die Uhrzeit endet auf der großen Uhr bei 12, auf der kleinen bei 10 Prozent der Höhe und beginnt frühestens bei 65 Prozent der Breite.
    for y in range(int(hoehe * 0.12)):
        anfang = y * (zeile + 1)
        art, jetzt = roh[anfang], bytearray(roh[anfang + 1:anfang + 1 + zeile])
        for x in range(zeile):
            a = jetzt[x - punkt] if x >= punkt else 0
            b, c = davor[x], davor[x - punkt] if x >= punkt else 0
            if art == 1:
                jetzt[x] = (jetzt[x] + a) & 255
            elif art == 2:
                jetzt[x] = (jetzt[x] + b) & 255
            elif art == 3:
                jetzt[x] = (jetzt[x] + (a + b) // 2) & 255
            elif art == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                jetzt[x] = (jetzt[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        davor = jetzt
        for x in range(int(breite * 0.03), int(breite * 0.62)):
            hell = max(hell, *(jetzt[x * punkt + k * je] for k in range(3)))
    return hell


fehler = 0
for bild in sys.argv[1:]:
    hell = hellster_punkt(bild)
    if hell >= 90:
        fehler = 1
        print(f"TEXT UNTER DER UHRZEIT: {bild}, hellster Punkt {hell} von 255. Lösung: UhrRollseite statt ScrollView benutzen.")
sys.exit(fehler)
