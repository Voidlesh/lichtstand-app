/// Unter einer Eingabe fehlen die Notrufnummern nur, wenn jedes ihrer Wörter hier steht. Sortiert.
/// Nie hinein: was einen Zustand oder Körperteil benennt oder mit den anderen Wörtern eine Beschwerde oder Krise bilden kann.
public extension QuestionTopic {
    static let harmlessWords = """
        abend abends aber abnehmen akku aktuell als alt am an analyse anstrengung anzahl april armband atemfrequenz atmungsdaten auf august ausdauer
        banane bedarf beeinflusst beim bekomme bericht bett bewegung bin biologisch bis bitte blutdruck blutzucker cholesterin d danach dann darf das
        dass datum dein deine dem den denn der des dezember diagramm die diese diesem diesen dieser dieses donnerstag du durchschnitt durchschnittlich
        ei eier eiern ein eine einem einen einer eisen eiweiß energie enthalten entwicklung erholt erholung erkläre ernährung erreicht essen februar
        fit fitness fitter form fortschritte freitag frühstück für ganz gegen gegessen geht genau geschlafen gestern gewicht gib gibt gramm gut hab
        habe hast hat hatte hatten herzfrequenz herzfrequenzvariabilität heute heutiger hinweis hrv ich im in ins insgesamt ist januar jetzt juli juni
        kaffee kalender kalenderalter kalium kalorien kalorienziel kann kannst km koffein kohlenhydrate kommt körperfett lange lauf laufe laufen lebensmittel linsen
        liste lohnt macht mahlzeit mai man märz mein meine meinem meinen meiner meines menge mit mittag mittagessen mittwoch monat monate montag
        morgen morgens muss nach nacht nächte nenne normal november oder oktober passen passt pensum platz protein prozent puls qualität rem rezept rezepte richtig
        rückenübungen ruhepuls sag sage sagt samstag sauerstoff schlaf schlafe schlafen schlafenszeit schlafphasen schlafzeit schritte september sich
        sieht sind soll sollte sonntag spaziergang sport stand steckt stehen steht stemmen stolperfallen stunde stunden tag tage tagen termin termine tiefschlaf trainiere
        trainieren training trainings trainingsplan trend trinken überblick übermorgen übersicht übung übungen uhr um und veränderung verbessert vergleich vergleiche
        verlauf viel viele vitalwerte vitamin vo2 von vor vorgestern wann war waren warum was wasser weil welche welchem welchen welcher welches wenn
        werde werden werte weshalb wie wiege wieso wird woche wochen womit woran zeig zeige ziel zielbereich zucker zusammenfassung zusammenhang
        zustande
        """

    /// Feste Wendungen mit sonst gesperrten Wörtern: Sie zählen nur in genau dieser Folge.
    static let harmlessPhrases = [
        "wie hoch ist", "schlafen gehen", "laufen gehen", "genug getrunken", "genug Eiweiß gegessen", "genug Eisen", "was brauche ich", "Eisen brauche ich",
        "meine Belastung", "Schritte bin ich gegangen",
        // Vorschläge unter einem Foto, siehe `PhotoQuestion`.
        "Schätz dieses Essen und leg es mir zum Prüfen vor", "Was passt von dieser Speisekarte heute zu mir", "Was kann ich aus diesen Zutaten kochen",
        "Übernimm diesen Trainingsplan. Such die Übungen heraus und sag mir, welche du nicht findest", "Was siehst du auf diesem Foto",
    ]
}
