import Foundation

/// Everyday file words that mean the same thing (English, German, a few Spanish and French). Small local models
/// are shaky on exactly these office words, so the common ones are answered from here: instantly, the same way
/// every time, and without a model installed. The model adds what this list doesn't know.
public enum Synonyms {
    private static let groups: [[String]] = [
        ["invoice", "rechnung", "bill", "factura", "facture"],
        ["receipt", "beleg", "quittung", "kassenbon", "bon"],
        ["contract", "vertrag", "agreement", "vereinbarung", "contrato", "contrat"],
        ["lease", "rental contract", "rental agreement", "mietvertrag"],
        ["offer", "quote", "quotation", "angebot", "proposal", "oferta", "offre"],
        ["order", "bestellung", "auftrag", "pedido", "commande"],
        ["delivery note", "lieferschein"],
        ["bank statement", "account statement", "kontoauszug"],
        ["payslip", "pay slip", "payroll", "gehaltszettel", "lohnzettel", "gehaltsabrechnung", "lohnabrechnung"],
        ["tax return", "tax declaration", "steuererklärung", "steuererklaerung"],
        ["tax", "steuer", "impuesto", "impôt"],
        ["insurance", "versicherung", "polizze", "police", "seguro", "assurance"],
        ["resume", "cv", "curriculum vitae", "lebenslauf"],
        ["application", "bewerbung", "job application"],
        ["cover letter", "anschreiben", "motivationsschreiben"],
        ["certificate", "zertifikat", "zeugnis", "urkunde", "certificado", "certificat"],
        ["passport", "reisepass", "pasaporte", "passeport"],
        ["id card", "ausweis", "personalausweis"],
        ["driving licence", "driver license", "führerschein"],
        ["floor plan", "grundriss", "floorplan", "bauplan"],
        ["manual", "anleitung", "handbuch", "guide", "bedienungsanleitung"],
        ["minutes", "protokoll", "meeting notes", "besprechung"],
        ["notes", "notizen", "notiz", "notas"],
        ["meeting", "besprechung", "termin", "reunion"],
        ["schedule", "zeitplan", "timetable", "stundenplan", "dienstplan"],
        ["calendar", "kalender"],
        ["budget", "haushaltsplan", "kostenplan", "presupuesto"],
        ["cost", "kosten", "expense", "ausgaben", "spesen"],
        ["price list", "preisliste", "pricing", "preise"],
        ["report", "bericht", "informe", "rapport"],
        ["summary", "zusammenfassung", "overview", "übersicht"],
        ["presentation", "präsentation", "praesentation", "slides", "deck"],
        ["letter", "brief", "schreiben", "carta", "lettre"],
        ["form", "formular", "antrag"],
        ["ticket", "fahrkarte", "boarding pass", "bordkarte"],
        ["booking", "buchung", "reservation", "reservierung"],
        ["travel", "reise", "trip", "viaje", "voyage"],
        ["vacation", "holiday", "urlaub", "ferien", "vacaciones", "vacances"],
        ["wedding", "hochzeit", "boda", "mariage"],
        ["birthday", "geburtstag", "cumpleaños", "anniversaire"],
        ["christmas", "weihnachten", "xmas"],
        ["family", "familie"],
        ["recipe", "rezept", "receta", "recette"],
        ["screenshot", "bildschirmfoto", "screen shot", "capture", "bildschirmaufnahme"],
        ["screen recording", "bildschirmaufnahme", "screencast"],
        ["wallpaper", "hintergrundbild", "background"],
        ["logo", "branding", "wortmarke"],
        ["drawing", "zeichnung", "sketch", "skizze", "dibujo"],
        ["house", "haus", "casa", "maison"],
        ["apartment", "flat", "wohnung", "piso"],
        ["car", "auto", "fahrzeug", "coche", "voiture"],
        ["customer", "client", "kunde", "cliente"],
        ["project", "projekt", "proyecto", "projet"],
        ["backup", "sicherung", "sicherungskopie"],
        ["template", "vorlage", "plantilla", "modèle"],
        ["list", "liste", "lista"],
        ["school", "schule", "escuela", "école"],
        ["exam", "prüfung", "klausur", "examen"],
        ["thesis", "masterarbeit", "bachelorarbeit", "diplomarbeit", "dissertation"],
        ["doctor", "arzt", "befund", "medical"],
        ["warranty", "garantie", "guarantee", "gewährleistung"],
        ["password", "passwort", "kennwort"],
        ["export", "ausgabe", "output"],
        ["font", "schriftart", "typeface"],
    ]

    private static let table: [String: [String]] = {
        var out: [String: [String]] = [:]
        for group in groups {
            for word in group { out[key(word), default: []] += group.filter { $0 != word } }
        }
        return out
    }()

    /// Folded, with the English plural "s" removed ("Invoices" → "invoice").
    static func key(_ word: String) -> String {
        let folded = String(decoding: TextFold.fold(word), as: UTF8.self)
        return folded.count > 4 && folded.hasSuffix("s") && !folded.hasSuffix("ss") ? String(folded.dropLast()) : folded
    }

    private static let plurals: [String: [String]] = table.reduce(into: [:]) { out, pair in out[key(pair.key)] = pair.value }

    /// Other words for `word` ("rechnung" → invoice, bill …), empty when it isn't a common file word.
    public static func of(_ word: String) -> [String] { table[key(word)] ?? plurals[key(word)] ?? [] }
}
