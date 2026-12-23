# Über TestFlight verteilen

Mit einem bezahlten Entwicklerkonto kommt Lichtstand über Apples App „TestFlight“ aufs iPhone: ohne Kabel, ohne eigenen Mac und ohne die 7-Tage-Grenze. Ein Build läuft 90 Tage. Gebaut, signiert und hochgeladen wird auf einem Mac von GitHub, mit dem Workflow „TestFlight“.

Die Schritte 1 bis 4 und 6 fallen nur einmal an.

## 1. Entwicklerkonto

Auf [developer.apple.com/programs/enroll](https://developer.apple.com/programs/enroll/) als Einzelperson beitreten (99 USD im Jahr, in Euro je nach Region). Nötig sind ein Apple Account mit Zwei-Faktor-Schutz und der echte Name. Weiter geht es, sobald Apple die Mitgliedschaft bestätigt hat.

## 2. Kennungen anlegen

Unter [Identifiers](https://developer.apple.com/account/resources/identifiers/list) zuerst mit „+“ die **App Group** `group.de.voidlesh.lichtstand` anlegen, danach vier **App IDs** (Typ „App“, „Explicit“):

| Bundle ID | App Groups | HealthKit |
|---|---|---|
| `de.voidlesh.lichtstand` | ja | ja |
| `de.voidlesh.lichtstand.widgets` | ja | nein |
| `de.voidlesh.lichtstand.watch` | ja | ja |
| `de.voidlesh.lichtstand.watch.widgets` | ja | nein |

Bei jeder App ID neben „App Groups“ auf „Configure“ klicken und die Gruppe von oben auswählen. Zertifikate und Profile legt Xcode beim Hochladen selbst an.

Meldet Apple eine Kennung als vergeben, einen anderen Anfang statt `de.voidlesh` nehmen, überall gleich (öffentlich sichtbar, also ohne deinen echten Namen), und ihn bei GitHub als Variable hinterlegen: `gh variable set BUNDLE_PREFIX --body "de.anderername"`.

## 3. App in App Store Connect anlegen

In [App Store Connect](https://appstoreconnect.apple.com/apps) offene Verträge annehmen, dann „+ › Neue App“: Plattform iOS, Name, Sprache Deutsch, Bundle ID `de.voidlesh.lichtstand`, SKU `lichtstand`, voller Zugriff. Der Name muss im ganzen App Store frei sein. Ist „Lichtstand“ vergeben, hier einen Zusatz anhängen; auf dem iPhone heißt die App trotzdem „Lichtstand“.

## 4. Schlüssel hinterlegen

In App Store Connect „Benutzer und Zugriff › Integrationen › App Store Connect API“ öffnen. Beim ersten Mal steht dort nur ein Knopf, um den Zugriff zu beantragen („Request Access“); das kann nur der Kontoinhaber, und Apple muss zustimmen. Danach einen **Teamschlüssel** mit der Rolle **Admin** erzeugen. Mit einer kleineren Rolle darf der Schlüssel nicht für die Verteilung signieren, ein persönlicher Schlüssel kann es gar nicht. Die `.p8`-Datei lässt sich nur einmal laden.

Vier Geheimnisse gehören ins Repo, unter „Settings › Secrets and variables › Actions“ oder im Terminal (die Befehle fragen nach dem Wert):

```
gh secret set APPLE_TEAM_ID        # developer.apple.com/account, Mitgliedschaftsdetails
gh secret set ASC_KEY_ID           # Spalte „Schlüssel-ID“
gh secret set ASC_ISSUER_ID        # steht über der Liste der Schlüssel
gh secret set ASC_KEY_P8 < AuthKey_XXXXXXXXXX.p8
```

Der Schlüssel hat Zugriff auf das ganze Entwicklerkonto. Er gehört nie in eine Datei im Repo. Geht er verloren, in App Store Connect widerrufen und einen neuen hinterlegen.

## 5. Hochladen

Den Workflow gibt es erst, wenn `.github/workflows/testflight.yml` auf `main` liegt. Dann auf GitHub „Actions › TestFlight › Run workflow“ und den Branch wählen, oder:

```
gh workflow run testflight.yml --ref main
```

Findet GitHub lange keine Maschine, mit `-f mac=macos-15` neu starten. Die Build-Nummer steigt von selbst und steht in der App unter „Einstellungen › Version“. Danach verarbeitet App Store Connect den Build noch und zeigt ihn dann unter „TestFlight“.

## 6. Aufs iPhone

In App Store Connect unter „TestFlight“ eine Gruppe für **interne Tests** anlegen, die automatische Verteilung einschalten und dich selbst hinzufügen. Auf dem iPhone die App „TestFlight“ aus dem App Store laden und mit demselben Apple Account die Einladung annehmen. Neue Builds erscheinen dort von allein, die Watch-App gehört dazu.

War Lichtstand vorher mit einer kostenlosen Apple-ID über Xcode installiert, muss diese Fassung zuerst gelöscht werden. Dabei gehen eigene Einträge verloren, die nicht in Apple Health stehen. Ein Export unter „Einstellungen“ sichert sie als Datei, einlesen kann die App ihn noch nicht.

Interne Tester sind bis zu 100 Personen mit Zugang zum App-Store-Connect-Konto, ihre Builds prüft Apple nicht vorab. Für alle anderen braucht es eine externe Gruppe, eine Beschreibung und eine Prüfung des ersten Builds durch Apple.

## Wenn es nicht klappt

Der Lauf nennt Ursache und Schritt. Zwei Fälle brauchen mehr:

- **Build-Nummer schon benutzt**, auch nach einem neuen Start: Dann wurde von Hand eine höhere hochgeladen. `MARKETING_VERSION` in `project.yml` erhöhen und das Projekt neu erzeugen.
- **Unbekannte Ursache:** das vollständige Protokoll ansehen.

Das Protokoll auf GitHub ist öffentlich, und Apples Meldungen können deinen echten Namen enthalten. Es zeigt deshalb nur feste Hinweise und Apples Fehlernummern. Das vollständige Protokoll hängt verschlüsselt als Artefakt „protokoll“ am Lauf und lässt sich mit der `.p8`-Datei lesen (im Ordner des Repos ausführen):

```
gh run download <Nummer des Laufs> --name protokoll
Scripts/testflight.sh lesen protokoll.enc AuthKey_XXXXXXXXXX.p8
```

## Von einem Mac aus

`Scripts/testflight.sh archiv` und danach `Scripts/testflight.sh hochladen` tun dasselbe, die Umgebungsvariablen stehen am Anfang des Skripts. `BUILD_NUMBER` muss dabei höher sein als beim letzten Build.
