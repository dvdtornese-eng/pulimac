// Regole.swift
// Le categorie della "Pulizia" NON sono scritte nel codice: stanno nel file
//   ~/Library/Application Support/PuliMac/regole.json
// che puoi modificare quando vuoi (pulsante "Apri regole.json" nell'app).
// Qui sotto c'è la versione predefinita, usata al primo avvio o con "Ripristina".

import Foundation

struct Regola: Codable, Identifiable, Hashable {
    var id: String
    var nome: String
    var descrizione: String
    var icona: String?
    var attiva: Bool?
    var percorsi: [String]
    var escludi: [String]?
}

struct FileRegole: Codable {
    var _leggimi: [String]?
    var versione: Int?
    var categorie: [Regola]
}

enum Regole {
    /// Aumenta questo numero quando cambi le regole predefinite: al prossimo avvio
    /// il file dell'utente viene aggiornato (e il vecchio salvato come copia).
    static let versioneCorrente = 2

    static var cartella: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/PuliMac", isDirectory: true)
    }
    static var file: URL { cartella.appendingPathComponent("regole.json") }

    /// Carica le regole dal file (lo crea se non esiste).
    static func carica() -> (regole: [Regola], errore: String?) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: file.path) { scriviPredefinite() }
        do {
            var testo = try String(contentsOf: file, encoding: .utf8)
            // Se il file è stato modificato con TextEdit, le virgolette "intelligenti" rompono il JSON: le correggo.
            for (da, a) in [("“", "\""), ("”", "\""), ("„", "\""), ("‘", "'"), ("’", "'")] {
                testo = testo.replacingOccurrences(of: da, with: a)
            }
            let f = try JSONDecoder().decode(FileRegole.self, from: Data(testo.utf8))
            if (f.versione ?? 1) < versioneCorrente {
                scriviPredefinite()
                return (predefinite(), nil)
            }
            return (f.categorie, nil)
        } catch {
            return (predefinite(), "regole.json contiene un errore, quindi uso le regole predefinite. Dettaglio: \(descrivi(error))")
        }
    }

    static func scriviPredefinite() {
        let fm = FileManager.default
        try? fm.createDirectory(at: cartella, withIntermediateDirectories: true)
        if fm.fileExists(atPath: file.path) {
            let copia = cartella.appendingPathComponent("regole-copia-precedente.json")
            try? fm.removeItem(at: copia)
            try? fm.copyItem(at: file, to: copia)
        }
        try? jsonPredefinito.write(to: file, atomically: true, encoding: .utf8)
    }

    static func predefinite() -> [Regola] {
        (try? JSONDecoder().decode(FileRegole.self, from: Data(jsonPredefinito.utf8)).categorie) ?? []
    }

    private static func descrivi(_ error: Error) -> String {
        if let e = error as? DecodingError {
            switch e {
            case .dataCorrupted(let c):
                if let u = c.underlyingError,
                   let dettaglio = (u as NSError).userInfo["NSDebugDescription"] as? String {
                    return dettaglio
                }
                return c.debugDescription
            case .keyNotFound(let k, let c):
                return "manca il campo \"\(k.stringValue)\" (\(c.codingPath.map { $0.stringValue }.joined(separator: " › ")))"
            case .typeMismatch(_, let c), .valueNotFound(_, let c):
                return "valore non valido in \(c.codingPath.map { $0.stringValue }.joined(separator: " › "))"
            @unknown default:
                return error.localizedDescription
            }
        }
        return error.localizedDescription
    }

    static let jsonPredefinito = """
    {
      "_leggimi": [
        "Questo file decide cosa pulisce PuliMac nella sezione Pulizia. Puoi modificarlo liberamente.",
        "Dopo ogni modifica salva il file e premi 'Ricarica' nella sezione Regole dell'app.",
        "id: nome breve e unico. nome e descrizione: il testo mostrato nell'app.",
        "icona: nome di un simbolo SF Symbols (es. archivebox, music.note, gamecontroller).",
        "attiva: true = spuntata in partenza, false = da spuntare a mano.",
        "percorsi: cosa pulire. ~ = la tua cartella utente. /* alla fine = tutto il contenuto della cartella. * vale come jolly.",
        "escludi: nomi da saltare (accetta * come jolly); valgono anche per le cartelle trovate col jolly.",
        "Id speciali: 'homebrew' (pulizia di Homebrew), 'preferenze-rotte' e 'avvio-rotti' (file danneggiati, vanno nel Cestino).",
        "Se aumenti 'versione' oltre quella dell'app non succede nulla; se è più bassa, l'app aggiorna il file.",
        "Per sicurezza, qualunque cosa scrivi, PuliMac cancella solo dentro: ~/Library/Caches, ~/Library/Logs, ~/Library/Developer, sottocartelle di ~/Library/Application Support, cache dei Container, ~/.npm e ~/.gradle."
      ],
      "versione": 2,
      "categorie": [
        {
          "id": "cache",
          "nome": "Cache delle applicazioni",
          "descrizione": "File temporanei che le app ricreano da sole. Le cache di Apple e iCloud non le tocco.",
          "icona": "archivebox",
          "attiva": true,
          "percorsi": ["~/Library/Caches/*"],
          "escludi": ["com.apple.*", "CloudKit", "FamilyCircle", "PassKit", "Metadata", "Homebrew", "PuliMac*"]
        },
        {
          "id": "log",
          "nome": "Log e rapporti di crash",
          "descrizione": "Servono solo per analizzare problemi già passati.",
          "icona": "doc.text",
          "attiva": true,
          "percorsi": ["~/Library/Logs/*"],
          "escludi": ["PuliMac.log"]
        },
        {
          "id": "chat",
          "nome": "Cache di Slack, Discord, VS Code e Teams",
          "descrizione": "Non tocca messaggi, account o impostazioni. Meglio chiudere prima queste app.",
          "icona": "bubble.left.and.bubble.right",
          "attiva": true,
          "percorsi": [
            "~/Library/Application Support/Slack/Cache",
            "~/Library/Application Support/Slack/Code Cache",
            "~/Library/Application Support/Slack/GPUCache",
            "~/Library/Application Support/Slack/Service Worker/CacheStorage",
            "~/Library/Application Support/discord/Cache",
            "~/Library/Application Support/discord/Code Cache",
            "~/Library/Application Support/discord/GPUCache",
            "~/Library/Application Support/Code/Cache",
            "~/Library/Application Support/Code/CachedData",
            "~/Library/Application Support/Code/CachedExtensionVSIXs",
            "~/Library/Application Support/Code/Code Cache",
            "~/Library/Application Support/Code/GPUCache",
            "~/Library/Application Support/Microsoft/Teams/Cache",
            "~/Library/Application Support/Microsoft/Teams/Code Cache",
            "~/Library/Application Support/Microsoft/Teams/GPUCache"
          ]
        },
        {
          "id": "xcode",
          "nome": "File temporanei di Xcode e simulatori",
          "descrizione": "Xcode li ricostruisce alla prossima compilazione.",
          "icona": "hammer",
          "attiva": true,
          "percorsi": [
            "~/Library/Developer/Xcode/DerivedData/*",
            "~/Library/Developer/Xcode/iOS DeviceSupport/*",
            "~/Library/Developer/Xcode/watchOS DeviceSupport/*",
            "~/Library/Developer/CoreSimulator/Caches/*"
          ]
        },
        {
          "id": "container",
          "nome": "Cache delle app dell'App Store",
          "descrizione": "Le app dell'App Store tengono la cache nel loro contenitore. macOS potrebbe chiederti il permesso di accedere ai dati di altre app.",
          "icona": "square.stack.3d.up",
          "attiva": true,
          "percorsi": ["~/Library/Containers/*/Data/Library/Caches/*"],
          "escludi": ["com.apple.*"]
        },
        {
          "id": "ios",
          "nome": "Aggiornamenti iOS scaricati",
          "descrizione": "File .ipsw di aggiornamenti per iPhone/iPad già installati.",
          "icona": "iphone",
          "attiva": true,
          "percorsi": ["~/Library/iTunes/iPhone Software Updates/*", "~/Library/iTunes/iPad Software Updates/*"]
        },
        {
          "id": "mail",
          "nome": "Allegati di Mail scaricati",
          "descrizione": "Copie degli allegati aperti da Mail: gli originali restano nei messaggi.",
          "icona": "paperclip",
          "attiva": false,
          "percorsi": ["~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/*"]
        },
        {
          "id": "adobe",
          "nome": "Cache multimediale di Adobe",
          "descrizione": "File temporanei di Premiere, After Effects e simili: si ricreano quando servono.",
          "icona": "film",
          "attiva": true,
          "percorsi": ["~/Library/Application Support/Adobe/Common/Media Cache Files/*", "~/Library/Application Support/Adobe/Common/Media Cache/*"]
        },
        {
          "id": "preferenze-rotte",
          "nome": "Preferenze danneggiate",
          "descrizione": "File di impostazioni illeggibili. Vanno nel Cestino: l'app ne crea uno nuovo.",
          "icona": "exclamationmark.triangle",
          "attiva": true,
          "percorsi": []
        },
        {
          "id": "avvio-rotti",
          "nome": "Elementi di avvio rotti",
          "descrizione": "Avvii automatici di programmi che non esistono più. Vanno nel Cestino.",
          "icona": "bolt.slash",
          "attiva": true,
          "percorsi": []
        },
        {
          "id": "homebrew",
          "nome": "Homebrew: download e versioni vecchie",
          "descrizione": "Rimuove installer già usati e versioni superate dei pacchetti.",
          "icona": "mug",
          "attiva": true,
          "percorsi": []
        },
        {
          "id": "npm",
          "nome": "Cache di npm",
          "descrizione": "I pacchetti verranno riscaricati quando servono.",
          "icona": "shippingbox",
          "attiva": true,
          "percorsi": ["~/.npm/_cacache"]
        },
        {
          "id": "gradle",
          "nome": "Cache di Gradle",
          "descrizione": "Le librerie verranno riscaricate quando servono.",
          "icona": "cube",
          "attiva": true,
          "percorsi": ["~/.gradle/caches/*"]
        },
        {
          "id": "unreal",
          "nome": "Cache condivisa di Unreal Engine",
          "descrizione": "Si ricostruisce da sola, ma la prima apertura dei progetti sarà più lenta (ricompila gli shader).",
          "icona": "gamecontroller",
          "attiva": false,
          "percorsi": ["~/Library/Application Support/Epic/UnrealEngine/Common/DerivedDataCache/*"]
        }
      ]
    }
    """
}
