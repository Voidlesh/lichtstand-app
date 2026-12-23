/// Unter einer Eingabe fehlen die Notrufnummern nur, wenn jedes ihrer Wörter hier steht. Sortiert.
/// Nie hinein: was einen Zustand oder Körperteil benennt oder mit den anderen Wörtern eine Beschwerde oder Krise bilden kann.
public extension QuestionTopic {
    static let harmlessWords = """
        abend abends aber abgenommen abnehmen akku aktuell alkohol alle als alt am an analyse anstrengung anzahl april armband atemfrequenz
        atmungsdaten auf august aus ausdauer banane bedarf beeinflusst beim bekomme belastung bericht besser beste bett bewegung bin biologisch bis
        bitte blutdruck blutzucker brauche cholesterin d danach dann darf das dass datum dein deine dem den denn der des dezember diagramm die diese
        diesem diesen dieser dieses donnerstag du durchschnitt durchschnittlich ei eier eiern ein eine einem einen einer eisen eiweiß energie
        enthalten entwicklung erholt erholung erkläre ernährung erreicht es essen februar fehlen fehlt fit fitness fitter form fortschritte
        freitag frühstück für ganz gegangen gegen gegessen gehen geht genau genug geschlafen gestern gesund gesunde getrunken gewicht gib gibt gramm
        gut hab habe haben hast hat hatte hatten herzfrequenz herzfrequenzvariabilität heute heutiger hilft hinweis hoch hrv ich im in ins insgesamt
        ist januar jetzt juli juni kaffee kalenderalter kalium kalorien kalorienziel kann kannst km koffein kohlenhydrate kommt körperfett lange laufe
        laufen lebensmittel letzte letzten linsen liste lohnt mache machen macht mahlzeit mai man märz mehr mein meine meinem meinen meiner meines
        menge mit mittag mittagessen mittwoch monat monate montag morgen morgens muss nach nacht nächte nehmen nenne niedrig normal november oder
        oktober pensum plan platz protein prozent puls qualität rem rezept rezepte richtig rückenübungen ruhepuls sag sage sagt samstag sauerstoff
        schaffe schlaf schlafe schlafen schlafenszeit schlafphasen schlafzeit schritte september sich sieht sind so soll sollte sonntag sport stand
        steckt stehe stehen steht stemmen stolperfallen stress stunde stunden tag tage tagen tiefschlaf trainiere trainieren training trainingsplan
        trend trinke trinken über überblick übersicht übung übungen uhr um und unterschied verändert veränderung verbessert vergleich vergleiche
        verlauf viel viele vitalwerte vitamin vo2 von vor vorgestern wann war waren warum was wasser weil welche welchem welchen welcher welches
        weniger wenn wer werde werden wert werte weshalb wie wiege wieso wird wo woche wochen wofür wohin womit woran zeig zeige zeit ziel zielbereich
        zucker zusammenfassung zusammenhang zustande
        """
}
