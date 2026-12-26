# So rechnet Lichtstand

Dieses Dokument beschreibt jeden Wert der App: Eingaben, Formel, Begründung, Quellen und Grenzen.
Der Code dazu liegt in `Packages/LichtstandKit/Sources/LichtstandKit/Rechnung/`.

**Was ist Wissenschaft, was ist eigene Festlegung?**

- Mit **[Q]** markierte Zahlen stammen aus der verlinkten Quelle.
- **Alles andere ist eine eigene Festlegung:** alle Gewichte, Punktekurven, Schwellen, Deckel und die Skala 0 bis 100. Sie sind begründet und mit Tests abgesichert, aber nicht an echten Nutzerdaten geprüft. Die Scores sind mit denen anderer Apps nicht vergleichbar.
- Lichtstand ist kein Medizinprodukt. Kein Wert ist eine Diagnose.

## Grundregeln

- **Fehlt eine Messung, fehlt der Wert** (`nil`), nie eine 0. Fehlt ein Bestandteil eines Scores, verteilt sich sein Gewicht anteilig auf die übrigen.
- **Kurven** sind Stützpunkte `x→Punkte`, dazwischen linear, außerhalb gilt der Randwert.
- **Persönlicher üblicher Bereich:** Mittel und Streuung der 60 Tage *vor* dem bewerteten Tag, der Tag selbst zählt nicht. Bei wenigen Nächten wird die Streuung zu einem festen Vorwert gezogen, der wie 5 zusätzliche Nächte wirkt. So entstehen am Anfang keine Ausschläge aus Zufall. `z` ist der Abstand vom Mittel in Streuungen.
- **HRV wird logarithmiert**, weil sie schief verteilt ist. Üblich in der Sportforschung: [Plews 2013](https://pubmed.ncbi.nlm.nih.gov/23852425/).
- **Tage** folgen dem Kalender, auch mit 23 oder 25 Stunden bei der Zeitumstellung. Eine Nacht gehört zum Tag des Aufwachens.
- **Reisen:** Apple Health liefert zu Schlafdaten meist die Zeitzone mit, in der geschlafen wurde. Aufwachzeiten und die Einordnung als Nacht folgen ihr. Fehlt sie, gilt die Zeitzone des Geräts. Zu welchem Kalendertag eine Nacht gehört, richtet sich immer nach dem Gerät.
- Doppelt erfasste Trainings (über 50 % Überlappung) zählen einmal. Unmögliche Messwerte werden verworfen.

## Schlaf

**Eingaben:** Schlafphasen, Bettzeit, Puls, Nickerchen, Belastung des Vortags, Alter, Geschlecht, eigenes Schlafziel.

### Score

| Teil | Gewicht | Kurve |
|---|---|---|
| Schlafdauer ÷ Bedarf | 50 % | 0,3→0 · 0,5→18 · 0,7→43 · 0,8→60 · 0,9→80 · 1→97 · 1,05→100 |
| Tiefschlaf ÷ Ziel | 12 % | 0→0 · 0,5→45 · 0,8→80 · 1→95 · 1,2→100 |
| REM ÷ Ziel | 12 % | wie Tiefschlaf |
| Durchschlafen | 9 % | 60 % Wachzeit in Min. (0→100 · 20→90 · 40→60 · 60→35 · 120→0), 40 % Wachphasen ab 5 Min. (0→100 · 1→90 · 2→70 · 4→35 · 8→0) |
| Effizienz (Schlaf ÷ Bettzeit) | 9 % | 50 %→0 · 70 %→30 · 80 %→60 · 85 %→78 · 90 %→92 · 95 %→100 |
| Pulsabsenkung | 8 % | −5 %→0 · 0→20 · 5 %→45 · 10 %→75 · 15 %→92 · 20 %→100 |

Gut ab 85, okay ab 70.

**Begründung:** Dauer ist am zuverlässigsten messbar und am besten untersucht, daher die Hälfte. Schlafphasen schätzt eine Uhr nur ungefähr, deshalb zusammen unter einem Viertel. Effizienz und Wachzeit orientieren sich an den Bereichen der [National Sleep Foundation 2017](https://pubmed.ncbi.nlm.nih.gov/28346153/). Die Prozentwerte neben den Phasen beziehen sich auf die ganze Nacht mit der wachen Zeit und ergeben zusammen 100 %.

- **Tiefschlafziel:** 13 % (Mann) bzw. 14 % (Frau) des Bedarfs bis 30 Jahre, fällt bis 70 um 4 Prozentpunkte. Unbekannt: 12,5 %.
- **REM-Ziel:** 21 % des Bedarfs.
- **Pulsabsenkung:** 1 − Puls im Schlaf ÷ Wachpuls der 16 Stunden davor, ohne Trainings und die 30 Minuten danach. Braucht mindestens 24 Wachmessungen.

### Eine Nacht oder zwei

- Einträge mehrerer Quellen: Phasen gehen vor reinen Schlafzeiten, die Uhr vor dem iPhone. Quellen, die weniger als halb so viel Schlaf kennen wie die längste, zählen nicht.
- Pausen bis 1 Stunde gehören immer zur selben Schlafzeit.
- Längere Pausen bis 3 Stunden verbinden zwei Blöcke zu einer Nacht, wenn die Pause ganz zwischen 22 und 8 Uhr liegt. Sie zählt dann als Wachzeit, ihre Pulswerte und HRV zählen nicht zur Nacht.
- Alles andere bleibt getrennt. Der längste Schlaf, der an einem Tag endet, ist der Hauptschlaf: ab 3 Stunden zu jeder Uhrzeit, ab 90 Minuten mitten in der Nacht. Der Rest zählt als Nickerchen.

Die Grenzen sind eigene Festlegungen.

### Schlafbedarf

`Bedarf = Grundbedarf + Belastung + Defizit − Nickerchen`, auf 5 Minuten gerundet.

- **Grundbedarf:** unter 18 Jahren 9 Std., 18 bis 64 Jahre 8 Std., ab 65 Jahren 7,5 Std., jeweils die Mitte der [empfohlenen Bereiche](https://pubmed.ncbi.nlm.nih.gov/29073412/) [Q]. Ab 14 Nächten fließen zu 30 % deine längeren Nächte ein (75. Perzentil, höchstens 60 Min. Abstand). Ein eigenes Ziel (4 bis 12 Std.) ersetzt beides.
- **Belastung am Vortag:** Score 40→0 · 60→8 · 80→18 · 100→30 Min.
- **Defizit:** ein Achtel des Schlafdefizits, höchstens 45 Min. Mehr lässt sich in einer Nacht kaum nachholen.
- **Nickerchen:** die Hälfte, höchstens 45 Min.

**Schlafdefizit:** Summe aus Grundbedarf minus Schlaf (Nacht und Nickerchen) über 14 Nächte. Jede Nacht zählt 15 % weniger als die folgende. Je Nacht gehen höchstens 5 Std. Fehlschlaf und 1 Std. Überschuss ein. Nicht gemessene Nächte zählen nicht.

### Empfohlene Bettzeit

Übliche Aufstehzeit (Mittel der letzten 28 Tage, Werktage und Wochenende getrennt, sonst 7 Uhr) minus Bedarf und Wachzeit im Bett. Ohne gemessene Effizienz gilt 90 %. Die Effizienz verschiebt nur die Bettzeit, der angezeigte Bedarf ist reine Schlafzeit. Ist für den Morgen ein Wecker gestellt, zählt seine Zeit statt der üblichen, wenn beide höchstens 4 Stunden auseinanderliegen.

**Grenzen:** Wer Schichten arbeitet, bekommt eine ungenaue Aufstehzeit. Ohne Schlafphasen zählen nur die übrigen Teile.

## Wecker

Die Uhr misst im Weckfenster 50-mal je Sekunde die Beschleunigung senkrecht zum Display, lässt nur 3 bis 11 Hz durch und fasst sie zu einer Aktivität je 15 Sekunden zusammen, nach [te Lindert 2013](https://academic.oup.com/sleep/article/36/5/781/2559074), aber mit einem einfacheren Filter, der live läuft. Je Abschnitt zählt seine Aktivität vierfach, dazu je 20 % der vier und je 4 % der vier nächsten Nachbarn auf beiden Seiten ([Formel](https://arxiv.org/pdf/1908.06013)) [Q]. Über der [Schwelle 40](https://ghammad.github.io/pyActigraphy/_autosummary/pyActigraphy.io.BaseRaw.Oakley.html) [Q] gilt der Abschnitt als wach und die Uhr weckt, spätestens eine Minute vor der eingestellten Zeit.

**Grenzen:** Bewegung ist ein Hinweis auf leichteren Schlaf, keine gemessene Schlafphase. Das Verfahren unterscheidet Schlaf und Wachsein, als Wecker ist es nicht geprüft. Eine kräftige Bewegung reicht.

## Erholung

**Eingaben:** Werte der letzten Nacht im Vergleich zum persönlichen üblichen Bereich. Der Score erscheint ab 2 Nächten Vergleich.

| Teil | Gewicht | Bewertung |
|---|---|---|
| HRV in der Nacht (ln) | 40 % | höher ist besser |
| Puls im Schlaf, ersatzweise Ruhepuls | 20 % | niedriger ist besser |
| Schlafscore | 25 % | direkt |
| Atemfrequenz | 7 % | z nach oben 0→95 · 0,5→90 · 1→75 · 2→40 · 3→10 |
| Handgelenktemperatur, ab 5 Nächten | 5 % | z 0→95 · 1→80 · 2→45 · 3→10, Abweichung nach unten zählt halb |
| Sauerstoffsättigung | 3 % | 88 %→5 · 93 %→45 · 95 %→80 · 97 %→100 |

Kurve für HRV und Puls: z −2,5→2 · −1,5→17 · −0,75→37 · 0→58 · 0,75→79 · 1,5→94 · 2,25→100. Gut ab 70, okay ab 45.

**Farbe der Teile:** HRV und Puls gelten erst unter 45 Punkten als auffällig und nie, solange sie wie üblich sind (HRV ± 3 %, Puls ± 1 S/min). Der Schlaf wird wie auf seiner eigenen Seite eingeordnet (gut ab 85, okay ab 70), die übrigen Teile mit gut ab 80 und okay ab 55.

**Begründung:** Ein ganz normaler Tag soll im mittleren Bereich landen, deshalb bekommt z = 0 bei HRV und Puls 58 Punkte. HRV reagiert am deutlichsten auf Belastung und Stress. Atmung, Temperatur und Sauerstoff ändern sich selten und dienen vor allem als Warnzeichen.

**Vorwerte der Streuung:** ln-HRV 0,18 · Puls 3 S/min · Atmung 0,6/min · Temperatur 0,25 °C. Die Datenlage gilt nach 30 Nächten als vollständig.

**Grenzen:** Alkohol, Krankheit, Zyklus und ein anderer Sitz der Uhr verändern die Werte ebenfalls. Der Score erkennt die Abweichung, nicht den Grund. Mit eingeschaltetem Zykluskalender erklärt die App solche Tage, rechnet sie aber nicht heraus.

## Belastung

**Eingaben:** Puls, Trainings, Kraftsätze, Schritte, aktive Energie.

**Maximalpuls:** eigener Wert, sonst der höhere Wert aus `208 − 0,7 × Alter` ([Tanaka 2001](https://pubmed.ncbi.nlm.nih.gov/11153730/) [Q]) und dem dritthöchsten in Trainings gemessenen Wert (bis 225). Ein einzelner Messfehler ändert so nichts. Ohne Alter wird mit 30 Jahren gerechnet.

**Pulsreserve:** `(Puls − Ruhepuls) ÷ (Maximalpuls − Ruhepuls)`. Der Ruhepuls ist das Mittel der letzten 60 Tage, ohne Messung 60 S/min. Der Anteil am Maximalpuls allein überschätzt Ältere: Mit 70 Jahren beginnt Zone 1 bei rund 80 S/min, das kann schon im Sitzen erreicht sein.

**Rohpunkte:**

1. **Ausdauer:** Minuten je Pulszone × Zonennummer 1 bis 5, Grenzen 50/60/70/80/90 % des Maximalpulses. Das Verfahren geht auf Edwards zurück ([Überblick über Verfahren zur Trainingslast](https://arxiv.org/abs/2508.11613)) [Q]. Messlücken werden ab 50 % Abdeckung hochgerechnet. Minuten unter 30 % der Pulsreserve bringen keine Punkte, auch wenn sie in einer Zone liegen.
   Trainings, die mehr als 60 Tage zurückliegen, haben nur den Durchschnittspuls aus Apple Health. Ihre Zonen werden geschätzt, als wäre der Puls mit 10 S/min Streuung um den Durchschnitt normalverteilt, mit dem höchsten sicher gemessenen Maximalpuls aller Trainings. So zählt dasselbe Training vor und nach dieser Grenze etwa gleich viel. Die geschätzten Minuten erscheinen nicht als Zonenzeit.
2. **Training ohne Puls:** Minuten × Anstrengung (0 bis 10) × 0,5. Die Idee, Dauer mal Anstrengung, stammt von [Foster 2001](https://pubmed.ncbi.nlm.nih.gov/11708692/), der Faktor 0,5 bringt sie auf die Skala der Pulszonen.
3. **Kraft:** je Satz 5,5 Punkte × Satzart (bis zum Versagen 1,2, Dropsatz 0,8) × Wiederholungen (1→0,6 · 5→0,9 · 8→1 · 15→1,15) × Last zum eigenen Bestwert (50 %→0,6 · 85 %→1 · 100 %→1,15) × Muskelgröße (0,7 bis 1,2) × Anstrengung ÷ 7 (0,4 bis 1,4, ohne Angabe 1). Halteübungen zählen nach Sekunden (10→0,4 · 30→0,8 · 60→1,1). Aufwärmsätze zählen nicht. Ohne eingetragene Sätze: Minuten × Anstrengung × 0,3.
4. **Alltag:** der höhere Wert aus Puls außerhalb der Trainings und Schritten (5 Punkte je 1000), notfalls aktive Energie (0,08 je kcal). Je Minute Puls ab 30 / 40 / 55 / 70 / 85 % der Pulsreserve gibt es 0,5 / 2 / 3 / 4 / 5 Punkte, darunter keine. Ein Training über Mitternacht zählt samt Nachlauf nur am Tag, an dem es begann.

**Score:** `100 × ln(1 + Rohpunkte ÷ 60) ÷ ln(1 + 500 ÷ 60)`, höchstens 100. Die ersten Punkte zählen mehr als die letzten, 500 Rohpunkte sind ein extremer Tag.

**Zielbereich:** Mittel der letzten 14 Tage (unter 3 Tagen: 45) + (Erholung − 60) × 0,4, höchstens ±16. Der Bereich reicht 10 Punkte nach oben und unten, die Mitte bleibt zwischen 15 und 85.

**Nur eine Obergrenze** gibt es bei Erholung unter 45 oder ab zwei auffälligen Vitalwerten (ohne Schlafdauer). Der Bereich beginnt dann bei 0 und endet bei Mittel + (Erholung − 60) × 0,4, mindestens 6 und höchstens 16 Punkte unter dem Mittel, aber nie unter 25 (rund 9000 Schritte), damit ein normaler Alltag hineinpasst. Die App fordert an solchen Tagen nicht zum Training auf.

**Grenzen:** Ein Training ohne Puls und ohne Anstrengung zählt nicht; die App bittet dann um die Anstrengung. Der Zielbereich ist eine Orientierung, kein Trainingsplan.

## Stress

**Eingaben:** Puls und HRV im Wachzustand, je 15 Minuten.

1. Der Puls wird mit deinem ruhigen Wachpuls der letzten 60 Tage verglichen (Streuung mindestens 4 S/min).
2. Liegt eine HRV-Messung höchstens 60 Minuten entfernt, zählt sie mit 30 %. Verglichen wird sie (ln) mit allen einzelnen ruhigen Messungen der 60 Tage davor, ab 2 Tagen. Einzelne Messungen schwanken stärker als Tagesmittel; der Vorwert der Streuung ist 0,3.
3. `Stress = 100 ÷ (1 + e^(−1,1 × (z − 0,7)))`. Ein normaler ruhiger Moment ergibt rund 32.

Ausgelassen werden Schlaf, Trainings und 30 Minuten danach (auch ein Training vom Vorabend, das über Mitternacht reicht), Viertelstunden ab 600 Schritten und Puls ab 40 % der Pulsreserve. Knapp darunter wird der Wert gedämpft, weil Bewegung den Puls ebenfalls hebt. Ruhig unter 40, mittel bis 70, darüber hoch. „Aktuell“ gibt es nur, wenn die Messung höchstens 90 Minuten alt ist.

**Ab wann:** nach 2 Nächten mit mindestens 3 Stunden Schlaf und Puls sowie 2 Vergleichstagen.

**Grenzen:** Gemessen wird körperliche Anspannung. Kaffee, Hitze, Freude oder ein Infekt sehen gleich aus. Alle Zahlen sind eigene Festlegungen.

## Energie

Ein Speicher von 0 bis 100, gerechnet in 15-Minuten-Schritten. Alle Raten sind eigene Festlegungen, so gewählt, dass eine gute Nacht fast füllt und ein normaler Tag bis zum Abend deutlich leert.

- **Laden im Schlaf:** `(100 − E) × 0,22 je Std. × Qualität`. Qualität = 0,55 + 0,006 × Mittel aus Schlaf und Erholung (0,55 bis 1,15), Nickerchen 0,9.
- **Laden in Ruhe:** bei Stress unter 25 mit höchstens 0,06 je Std.
- **Verbrauch:** 1,5 Punkte je wacher Stunde + 0,07 je Stresspunkt über 25 und Stunde + 0,10 je Rohpunkt Belastung. Ist der Speicher fast leer, sinkt der Verbrauch (`1 − e^(−E ÷ 12)`).
- **Zusammensetzung:** Stand um Mitternacht + geladen − verbraucht = aktueller Stand. Gezählt wird der Kalendertag. Die Anzeige rundet Start und Stand normal, geladen und verbraucht so, dass die Rechnung aufgeht (höchstens 1,5 Punkte neben dem genauen Wert).
- **Start** bei 50. Nach Tagen ohne Daten nähert sich der Wert wieder 50.
- **Nacht nicht gemessen:** angenommen wird Schlaf von 0 bis 7 Uhr mit Qualität 0,8, der Text nennt den Wert dann geschätzt.
- **Prognose bis Tagesende:** ohne weiteres Training, ab der empfohlenen Bettzeit ladend.

**Grenzen:** ein Modell, keine Messung.

## Vitalwerte

Ruhepuls, HRV, Atemfrequenz, Sauerstoff, Temperatur und Schlafdauer gegen den üblichen Bereich aus 60 Tagen: Mittel ± 1,5 Streuungen, ab 5 Nächten. Bei unauffälligen Tagen liegen so etwa 87 % der Werte im Bereich (Normalverteilung).

Verläufe anderer Werte, etwa Schritte oder Gewicht, zeigen als üblichen Bereich dieselbe Breite aus den 60 Tagen davor. Medizinische Messwerte wie Blutdruck und Blutzucker bekommen keinen, dort zählen ärztliche Grenzen.

Eine Sauerstoffsättigung unter 92 % gilt immer als auffällig. Das ist eine eigene, vorsichtige Schwelle. Die Uhr misst Sauerstoff nur ungefähr; bei Beschwerden zählt die ärztliche Messung.

**Auffällige Werte auf einer Karte des Assistenten:** Nennt eine Karte einen dieser Werte, zeigt „Dazu nachfragen“ den Hinweis auf die 112. Das ist keine Diagnose, sondern eine eigene, vorsichtige Auswahl.

| Wert | Auffällig |
|---|---|
| Puls | unter 40 oder ab 120 pro Minute |
| Sauerstoff | unter 92 % |
| Atemfrequenz | bis 8 oder ab 25 Atemzüge pro Minute |
| Temperatur | ab 38 °C |

Die Grenzen für Atem und Sauerstoff entsprechen den Stufen mit der höchsten Punktzahl im Frühwarnsystem [NEWS2](https://www.rcp.ac.uk/improving-care/resources/national-early-warning-score-news-2/) für Kliniken [Q]. HRV, Belastung, Stress und Schlaf haben keine Grenze, dort gibt es keinen Wert, der allein für einen Notfall spricht.

## Trainingsstand

**Eingaben:** Rohpunkte aus Trainings (Ausdauer und Kraft), ohne Alltag, ältere aus dem Durchschnittspuls geschätzt (siehe Belastung). Ab 14 Tagen und 3 Trainings.

- **Ermüdung** und **Fitness:** exponentiell gleitende Mittel mit 7 und 42 Tagen Zeitkonstante, am Anfang korrigiert, damit wenige Tage nicht zu niedrig wirken.
- **Verhältnis = Ermüdung ÷ Fitness:**

| Verhältnis | Stand |
|---|---|
| über 1,5 | Zu viel auf einmal |
| 1,1 bis 1,5 | Aufbau |
| 0,8 bis 1,1 | Erhalt |
| 0,5 bis 0,8 und Fitness ab 88 % des Höchstwerts | Bestform |
| unter 0,4 oder über 10 Tage Pause | Form lässt nach |
| sonst | Entlastung |

Die Grenzen 0,8 und 1,5 orientieren sich an [Gabbett 2016](https://pubmed.ncbi.nlm.nih.gov/26758673/) [Q]. Wie gut das Verhältnis Verletzungen vorhersagt, ist umstritten; die App nutzt es zur Beschreibung. Über 1,5 weist sie vorsichtig darauf hin und stellt den Hinweis weit nach vorn, direkt hinter auffällige Vitalwerte.

**Tageshinweis im Fitnessbereich:** nennt, was heute geplant oder erledigt ist, dazu Erholung und Zielbereich. Er rät zum Kürzertreten, wenn die Belastung schon über dem Bereich liegt, nur eine Obergrenze gilt, die Erholung niedrig ist oder das Verhältnis über 1,5 liegt.

**Fokus:** Anteil der Ausdauerminuten in Zone 0 bis 2 (locker), 3 bis 4 (zügig bis hart) und 5 (maximal).

## Biologisches Alter

Wird jeden Montag aus den 28 Tagen davor berechnet. Nötig: Geburtsdatum, 18 Jahre, 20 Messtage, 4 Marker.

**Rechenweg:** Studien nennen für jede Gewohnheit ein relatives Sterberisiko (HR). Das Risiko verdoppelt sich etwa alle 8 Lebensjahre ([Gompertz-Gesetz](https://en.wikipedia.org/wiki/Gompertz%E2%80%93Makeham_law_of_mortality)) [Q]. Daraus folgt `Jahre = ln(HR) ÷ (ln 2 ÷ 8)`. HR 1,09 entspricht etwa einem Jahr. Jede Kurve wird durch ihren Wert am neutralen Punkt geteilt, dort ist der Einfluss null.

| Marker | HR-Kurve | Neutral | Deckel |
|---|---|---|---|
| Schlafdauer (Std.) | 4→1,45 · 5→1,29 · 6→1,13 · 7→1 · 7,5→0,97 · 8→0,96 · 8,5→0,97 · 9→1 · 9,5→1,12 · 10→1,30, angelehnt an [Cappuccio 2010](https://pubmed.ncbi.nlm.nih.gov/20469800/) | 7 | 2,5 J. |
| Schlafregelmäßigkeit (SRI) | 41→1,53 · 60→1 · 75→0,90 [Q: [Cribb 2023](https://pubmed.ncbi.nlm.nih.gov/37995126/)] | 60 | 3 J. |
| Schritte am Tag | 3553→1 · 5801→0,60 · 7842→0,55 · 10 901→0,47 [Q: [Paluch 2022](https://pubmed.ncbi.nlm.nih.gov/35247352/)] | 8000, ab 60 Jahren 6000 | 2,5 J. |
| Moderate Bewegung (Min./Woche)¹ | 0→1 · 75→0,80 · 225→0,69 · 375→0,63 · 600→0,61 [Q: [Arem 2015](https://pubmed.ncbi.nlm.nih.gov/25844730/)] | 150 | 2 J. |
| Intensive Bewegung (Min./Woche)¹ | 2,2→1 · 15→0,82 · 54→0,64 [Q: [Ahmadi 2022](https://pubmed.ncbi.nlm.nih.gov/36302460/)] | 15 | 2 J. |
| Krafttraining (Min./Woche) | 0→1 · 30 bis 60→0,85 · 140→0,90, angelehnt an [Momma 2022](https://pubmed.ncbi.nlm.nih.gov/35228201/) | 10 | 1,5 J. |
| VO₂max | 0,87 je 3,5 ml/kg/min über dem Median [Q: [Kodama 2009](https://pubmed.ncbi.nlm.nih.gov/19454641/)] | [Median nach Alter und Geschlecht](https://pmc.ncbi.nlm.nih.gov/articles/PMC4919021/) [Q] | 4 J. |
| Ruhepuls | 1,09 je 10 S/min [Q: [Zhang 2016](https://pubmed.ncbi.nlm.nih.gov/26598376/)] | 62 | 2,5 J. |
| Körperfett | 1,11 je 10 Prozentpunkte [Q: [Jayedi 2022](https://pubmed.ncbi.nlm.nih.gov/35717418/)], Bereich 10 bis 20 % (m), 20 bis 28 % (w), 15 bis 24 % (offen) | oberes Ende des Bereichs | 2 J. |
| Magermasse, falls kein Körperfett vorliegt | 1 Jahr je kg/m² unter 17 (m), 15 (w), 16 (offen); eigene Festlegung | an der Grenze | 2 J. |
| Alkohol (g/Woche) | Lebensjahre direkt: 100→0 · 150→0,5 · 275→1,5 · 425→4,5, angelehnt an [Wood 2018](https://pubmed.ncbi.nlm.nih.gov/29676281/); 1 Glas = 12 g | 100 | 4,5 J. |
| Rauchen (Zigaretten/Tag) | 0,5→1,64 · 5→1,87 [Q: [Inoue-Choi 2017](https://pubmed.ncbi.nlm.nih.gov/27918784/)] · 20→2,85, angelehnt an [Jha 2013](https://pubmed.ncbi.nlm.nih.gov/23343063/) | 0 | 6 J. |

¹ Im Training zählen Zone 2 und 3 als moderat, Zone 4 und 5 als intensiv; im Alltag 40 bis 69 % und ab 70 % der Pulsreserve.

Der [Schlafregelmäßigkeitsindex](https://pubmed.ncbi.nlm.nih.gov/28607474/) vergleicht, ob du zur gleichen Uhrzeit an zwei Folgetagen schläfst oder wach bist (100 = immer gleich).

**Eigene Festlegungen gegen Überschätzung:**

- **Neutrale Punkte und Deckel** je Marker wie in der Tabelle.
- **Doppelzählung:** Schritte, Training, VO₂max und Ruhepuls hängen zusammen. In jedem Verbund (Schlaf · Bewegung, Fitness und Körper · Gewohnheiten) zählt der stärkste Marker voll, jeder weitere halb so viel wie der davor, mindestens 20 %.
- **Wenig Körperfett ist kein Vorteil:** Unter dem Bereich schwindet der Bonus und ist 5 Prozentpunkte tiefer ganz weg. In derselben Studie ist der Zusammenhang J-förmig, das geringste Risiko lag bei rund 25 % [Q]. Einen Aufschlag für sehr niedrige Werte gibt es nicht (eigene Festlegung).
- **Lücken:** Jeder Marker zählt mit dem Anteil seiner Messtage (20 Tage = voll). VO₂max und Körperwerte gelten bis zu 90 Tage weiter, dann mit halbem Gewicht. Alkohol und Rauchen brauchen 14 beantwortete Tage.
- **Weiche Gesamtgrenze:** höchstens 15 % des Alters jünger (max. 10 Jahre) und 25 % älter (max. 15 Jahre). Die Jahre der Marker ergeben zusammen genau den angezeigten Unterschied.
- **Datenlage:** gewichteter Anteil vorhandener Messungen. Gut ab 80 %, mittel ab 55 %.

**Grenzen:** Die Studien zeigen Zusammenhänge, keine Ursachen, und untersuchten überwiegend Menschen ab etwa 40 Jahren. Unter 30 Jahren folgt die Sterblichkeit dem Gompertz-Gesetz nur schlecht, dort ist der Wert vor allem eine Orientierung an Gewohnheiten.

## Alter aus Blutwerten

Ein zweiter, eigener Wert neben dem biologischen Alter, nach der Formel PhenoAge. Er erscheint nur, wenn alle neun Werte von derselben Blutabnahme genau vorliegen (ohne „<“ oder „>“, Glukose nüchtern) und das Alter am Tag der Abnahme zwischen 20 und 84 Jahren liegt.

**Werte und Einheiten** [Q: [PhenoAge-Originalarbeit 2018, Tabelle 1](https://pmc.ncbi.nlm.nih.gov/articles/PMC5940111/)]: Albumin g/l, Kreatinin µmol/l, Glukose mmol/l, ln(CRP) mit CRP in mg/dl, Lymphozyten %, MCV fl, RDW %, alkalische Phosphatase U/l, Leukozyten 1000/µl, Alter in Jahren.

```
xb = −19,90667 − 0,03359355·Albumin + 0,009506491·Kreatinin + 0,1953192·Glukose + 0,09536762·ln(CRP)
     − 0,01199984·Lymphozyten + 0,02676401·MCV + 0,3306156·RDW + 0,001868778·AP + 0,05542406·Leukozyten + 0,08035356·Alter
M  = 1 − exp(−1,51714 · exp(xb) ÷ 0,007692696)
PhenoAge = 141,50225 + ln(−0,0055305 · ln(1 − M)) ÷ 0,090165
```

Gerechnet wird in der gleichwertigen Form `141,50225 + (ln(0,0055305 · 1,51714 ÷ 0,007692696) + xb) ÷ 0,090165`, weil M bei Extremwerten auf 1 rundet.

**Quelle:** „An epigenetic biomarker of aging for lifespan and healthspan“, Aging 2018, 10(4), 573–591, DOI [10.18632/aging.101414](https://doi.org/10.18632/aging.101414). Die Gleichung zum Nachrechnen: PLoS Medicine 2018, DOI [10.1371/journal.pmed.1002718](https://doi.org/10.1371/journal.pmed.1002718), Korrektur [10.1371/journal.pmed.1002760](https://doi.org/10.1371/journal.pmed.1002760).

**Druckfehler:** [Liu 2018](https://pmc.ncbi.nlm.nih.gov/articles/PMC6312200/) druckt die Gleichung falsch; die [Korrektur 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6388911/) stellt den Schritt über M und zwei Koeffizienten richtig. Auch sie nennt als Nenner 0,09165. Das R-Paket [BioAge](https://github.com/dayoonkwon/BioAge/blob/master/R/phenoage_calc.R) rechnet mit 0,090165 und den ungerundeten Koeffizienten; wir folgen ihm (im Druck fehlt sehr wahrscheinlich eine Null). Der Anhang der Originalarbeit war nicht abrufbar. Die Beispieldaten des R-Pakets setzen `ln(1 + CRP)` ein; das passt nicht zu den Koeffizienten: Eine eigene Nachschätzung an seinen NHANES-III-Daten ergibt für `ln(CRP)` 0,096 bis 0,110 (veröffentlicht 0,0954), für `ln(1 + CRP)` 0,27 bis 0,31.

**Übliche Spanne** (10. bis 90. Perzentil von PhenoAge minus Alter). Eigene Auswertung: NHANES-Runden 1999 bis 2021 aus dem R-Paket, 23 418 nüchterne Erwachsene, ungewichtet.

| Alter | 10 % | Mitte | 90 % |
|---|---|---|---|
| 20 bis 39 | −12,5 | −6,4 | +1,6 |
| 40 bis 64 | −12,3 | −5,6 | +4,5 |
| 65 bis 84 | −11,5 | −3,9 | +7,3 |

**Beispiel:** Albumin 45, Kreatinin 80, Glukose 5,0, CRP 1,0 mg/l (also 0,1 mg/dl), Lymphozyten 30, MCV 90, RDW 13,0, AP 60, Leukozyten 6,0, Alter 40: xb = −9,895275, PhenoAge = 32,72.

**Wann keine Zahl erscheint** (eigene Festlegung). Liegt eine Größe außerhalb dieser Spannen, ist meist eine Einheit oder die Größe verwechselt, oder der Zustand liegt so weit weg von den Daten der Formel, dass die Zahl nichts sagt. Die Spannen sind weit genug für krankhafte Werte, die bei Erwachsenen ohne Klinikaufenthalt vorkommen; sie sind keine Referenzbereiche. Die App nennt dann den Wert zum Nachsehen.

| Größe | Spanne | fängt vor allem |
|---|---|---|
| Albumin | 20 bis 60 g/l | g/dl als g/l, Anteil in Prozent |
| Kreatinin | 20 bis 900 µmol/l | mg/dl als µmol/l |
| Glukose | 2,5 bis 30 mmol/l | verwechselte Einheit |
| CRP | 0,01 bis 30 mg/dl | Faktor 10 nach oben |
| Lymphozyten | 3 bis 80 % | absolute Zahl |
| MCV | 60 bis 130 fl | Tippfehler |
| RDW | 10 bis 25 % | RDW-SD in fl (üblich 37 bis 54) |
| alkalische Phosphatase | 10 bis 500 U/l | µkat/l als U/l |
| Leukozyten | 1 bis 30 Tsd./µl | je µl als Tsd./µl |
| Ergebnis | 0 bis 120 Jahre | mehrere Ausreißer zusammen |

Ist die jüngste vollständige Abnahme so auffällig, tritt keine ältere Zahl an ihre Stelle. Beim Eintragen fragt die App zusätzlich bei RDW über 25 (fl statt %) und bei Lymphozyten mit einem Bereich bis höchstens 10 oder unter 5 ohne Bereich.

**Grenzen:** Die Formel stammt aus US-Daten von 1988 bis 1994 und wurde an 20- bis 84-Jährigen nach mindestens 8 Stunden ohne Essen geprüft. Damals ließ sich CRP erst ab 2,1 mg/l messen (zwei Drittel der Werte lagen darunter), bei niedrigeren Werten rechnet die Formel über ihre Daten hinaus. Sie beschreibt das Sterberisiko von Gruppen. Das biologische Alter aus den Alltagswerten bleibt davon unberührt, weil es keine belegte Formel gibt, die beides verbindet.

### Einheiten der Laborwerte

Umgerechnet wird über die molaren Massen (g/mol): Glukose 180,156 · Cholesterin 386,65 · Kreatinin 113,12 · Harnstoff 60,055 · Harnsäure 168,11 · Bilirubin 584,66 · Hämoglobin je Kette 16 114,5 · 25-OH-Vitamin D 400,64 · B12 1355,37 · Folsäure 441,40 · T3 650,97 · T4 776,87 · Testosteron 288,42 · Östradiol 272,38 · Kortisol 362,46. Triglyzeride mit dem üblichen Faktor 88,5. Verglichen mit der [Tabelle von Labcorp](https://www.labcorp.com/resource/si-unit-conversion-table), Abweichung höchstens 0,3 %. HbA1c: `% = 0,09148 × mmol/mol + 2,152` [Q: [NGSP](https://ngsp.org/ifccngsp.asp)]. Insulin gibt es nur in mU/l, Lipoprotein(a) als Masse und als Teilchenzahl getrennt, weil es dafür keinen einheitlichen Faktor gibt. Die Bereiche in der App stammen allein aus dem Befund des Nutzers.

**Verwechselte Einheit.** Jeder Wert wird mit dem letzten eigenen verglichen, ohne einen solchen mit der üblichen Größenordnung (`anchor`, weite Schwelle: Faktor 8). Passt eine andere Einheit viel besser, fragt die App; gesperrt wird nur, was außerhalb der Grenzen gegen Tippfehler liegt. Kleine Faktoren ohne früheren Wert (CRP 2 mg/dl als mg/l) lassen sich so nicht erkennen.

## Zyklus

Freiwillig. Gerechnet wird nur mit Kalendertagen. Alle Zahlen ohne **[Q]** sind eigene Festlegungen.

1. **Periode:** Blutungstage mit höchstens 2 leeren Tagen dazwischen gehören zusammen. Der erste Tag beginnt eine Periode, außer der letzte Beginn liegt weniger als 15 Tage zurück. Zwischenblutung beginnt oder verlängert nie etwas.
2. **Zyklus:** Beginn bis Tag vor dem nächsten Beginn, der letzte läuft noch.
3. **Was zählt:** nicht länger als 60 Tage, nicht in oder vor einer Pause (Schwangerschaft, Stillzeit, hormonelle Verhütung), nicht älter als ein Jahr. Ab 4 übrigen gilt ein Zyklus ab dem 1,7-Fachen des Medians als vergessener Eintrag, wenn danach mindestens 3 bleiben. Gezählt werden die letzten 6.
4. **Mitte:** Median, bei gerader Anzahl die Mitte der beiden mittleren, ,5 aufgerundet.
5. **Spanne:** ab 3 gezählten Zyklen vom kürzesten bis zum längsten, mindestens aber Median ∓ 4 Tage bei 3, ∓ 3 bei 4 oder 5, ∓ 2 bei 6 Zyklen. Eigene Simulation unter der Annahme normalverteilter Zykluslängen einer Person: Bei einer Streuung von 2,5 Tagen trifft die Spanne in 80 bis 88 % der Fälle, bei 3,5 Tagen in 71 bis 75 %.
6. **Keine Schätzung** ohne Periode, in einer Pause, nach einer Pause ohne neuen Beginn, mit weniger als 3 gezählten Zyklen, bei mehr als 9 Tagen Unterschied zwischen kürzestem und längstem, oder wenn der letzte Beginn sehr lange her ist (mehr als 60 Tage und mehr als 14 Tage über die Spanne hinaus).
7. **Zyklustag:** Beginn = Tag 1, höchstens 60.
8. **Hälften:** Tage der Periode heißen Periode. Sonst zählt der Abstand bis zum nächsten Beginn (beim laufenden Zyklus bis zur geschätzten Mitte): ab 18 Tagen erste Hälfte, 11 bis 17 ohne Angabe, 1 bis 10 zweite Hälfte. 17 Tage ist die obere 95-%-Grenze der zweiten Hälfte, 10 ihr Mittel minus eine Streuung [Q: Bull 2019]. Tage mit einem Periodeneintrag außerhalb einer Periode (zu früh nach dem letzten Beginn) bekommen keine Hälfte. Die Einteilung ist eine Schätzung.
9. **Vergleich:** Handgelenktemperatur, Ruhepuls und HRV je abgeschlossenem gezählten Zyklus: Mittel der letzten 10 Tage minus Mittel der Tage ab 18 vor dem nächsten Beginn, mit mindestens 4 Werten je Seite. Gezeigt wird das Mittel ab 2 Zyklen. Unter 0,05 °C, 1 Schlag pro Minute oder 3 ms HRV heißt es „kaum Unterschied“. Passt ein Wert des Tages in der zweiten Hälfte dazu (Temperatur oder Ruhepuls über, HRV unter dem üblichen Bereich), erklärt eine Karte, dass es daran liegen kann.

Quellen: Zykluslänge 29,3 ± 5,2 Tage, zweite Hälfte 12,4 ± 2,4 (95 %: 7 bis 17), Blutung 4,0 ± 1,5 ([Bull 2019](https://pubmed.ncbi.nlm.nih.gov/31482137/)) [Q]. Schwankungen über 7 Tage sind häufig ([Fehring 2006](https://pubmed.ncbi.nlm.nih.gov/16700687/)) [Q], üblich sind 24 bis 38 Tage ([Merck Manual](https://www.merckmanuals.com/professional/multimedia/table/normal-menstrual-parameters)) [Q]. Handgelenktemperatur in der zweiten Hälfte höher ([Shilaih 2018](https://pubmed.ncbi.nlm.nih.gov/29175999/)), Puls höher und HRV niedriger ([Studie mit 11.590 Personen](https://pubmed.ncbi.nlm.nih.gov/39715818/), Autoren arbeiten bei einem Wearable-Hersteller), wobei HRV nur schwach von der Phase abhängt ([Goodale 2019](https://pubmed.ncbi.nlm.nih.gov/30998226/)) [Q].

**Grenzen:** Nicht zur Verhütung. Keine fruchtbaren Tage, kein Eisprung, keine Diagnose. Zyklen schwanken, die Schätzung kann daneben liegen.

## Einblicke aus dem Journal

Vergleicht Tage mit und ohne eine Gewohnheit über 90 Tage, bewertet jeweils an der folgenden Nacht und der Erholung am Folgetag.

- Je Gruppe mindestens 5 Tage. Unbeantwortete Tage zählen nicht als „ohne“. Skalen: 4 bis 5 gegen 1 bis 2.
- Welch-t-Test mit mindestens 95 % Sicherheit und Korrektur für viele Vergleiche (Benjamini-Hochberg, 10 %). Eigene Einträge zu Zyklus oder Blutwerten zählen dabei für sich, damit ihre Anzahl keine anderen Treffer verschiebt.
- Mindestunterschied: 3 Punkte bei Schlaf und Erholung, 2,5 ms HRV, 1 S/min Puls im Schlaf, 5 Minuten Tiefschlaf.

**Grenzen:** Ein Zusammenhang ist kein Beweis für eine Ursache. Angezeigt werden höchstens 99 % Sicherheit.

## Ernährung

**Kalorienziel,** erste verfügbare Quelle: eigenes Ziel · mittlerer Verbrauch der letzten 14 Tage (ab 3 Tagen) · [Mifflin-St Jeor](https://pubmed.ncbi.nlm.nih.gov/2305711/) [Q] × 1,5 · 2500 (m), 2000 (w) oder 2250 kcal.

- **Ein eigenes Ziel** gilt genau so, wie es eingetragen ist.
- **Ein berechnetes Ziel** richtet sich nach dem Gewichtsziel, wenn beides bekannt ist, Ziel und Gewicht: Liegt das letzte Gewicht mehr als 1 kg über dem Ziel, gehen 300 kcal ab. Liegt es mehr als 1 kg darunter, kommen 250 kcal dazu. Der Abstand ändert den Betrag nicht. Danach wird auf 1400 bis 5000 kcal begrenzt und auf 10 kcal gerundet.

**Verteilung:** Protein nach g je kg aus dem Profil (höchstens 40 % der Kalorien; ohne Gewicht wird es aus der Körpergröße geschätzt, sonst 72 kg), 30 % Fett, Rest Kohlenhydrate. Ballaststoffe 12,5 g je 1000 kcal, mindestens 30 g. Obergrenzen: Zucker 90 g und gesättigte Fette 22 g je 2000 kcal, Salz 6 g.

**Score** ab einem Drittel des Kalorienziels, gemessen am bisher gegessenen Anteil:

| Teil | Gewicht | Kurve |
|---|---|---|
| Protein, Ballaststoffe | je 25 % | Anteil am Ziel 0→0 · 0,5→50 · 0,8→85 · 1→100 |
| Zucker | 20 % | Anteil an der Obergrenze 0,7→100 · 1→80 · 1,5→40 · 2,5→0 |
| Gesättigte Fette, Salz | je 15 % | wie Zucker |

**Koffein:** halbiert sich alle 5 Stunden. Das ist ein gängiger Mittelwert, von Mensch zu Mensch sind große Abweichungen möglich. Ohne Uhrzeiten nimmt die App je die Hälfte 1 und 6 Stunden nach dem Aufstehen an.

**Grenzen:** Die eingebauten Lebensmittel sind gerundete Durchschnittswerte je 100 g ohne Einzelquelle. Genauer ist die Packungsangabe.

## Kraft

- **Geschätzter Bestwert (1RM):** Epley, `Gewicht × (1 + Wiederholungen ÷ 30)`, bei einer Wiederholung das Gewicht selbst. Für Bestwerte zählen nur Sätze mit 1 bis 12 Wiederholungen, darüber wird die Schätzung ungenau.
- **Muskelfrische:** `e^(−Ermüdung ÷ 7)`. Jeder harte Satz ermüdet den Hauptmuskel voll und Hilfsmuskeln halb. Die Ermüdung klingt mit einer Zeitkonstante von 38 Std. (große Muskeln) bzw. 28 Std. (kleine) ab. Ausdauer zählt mit: 40 Rohpunkte entsprechen etwa einem Satz. Eigene Festlegungen.
- **Scheiben:** größte zuerst, je Seite. Geht ein Gewicht nicht genau auf, zeigt die App die nächstkleinere mögliche Beladung.

**Grenzen:** Die Frische beschreibt nur erfasstes Training, keinen Muskelkater und keine Verletzung.
