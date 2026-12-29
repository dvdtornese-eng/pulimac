// Pulitore.swift
// Le operazioni di base sui file: dimensioni, ricerca, cancellazione, Cestino,
// comandi di sistema. In fondo c'è "Sicurezza": i limiti che valgono SEMPRE,
// qualunque cosa ci sia scritto in regole.json o nel resto del codice.

import Foundation
import AppKit

// MARK: - Modelli comuni

struct Elemento: Identifiable, Hashable {
    let url: URL
    let dimensione: Int64
    var data: Date? = nil
    var id: String { url.path }
    var nome: String { url.lastPathComponent }
}

struct RisultatoCategoria: Identifiable {
    let regola: Regola
    var elementi: [Elemento]
    var totale: Int64
    var id: String { regola.id }
}

struct AppInstallata: Identifiable, Hashable {
    let url: URL
    let nome: String
    let bundleID: String?
    var id: String { url.path }
    var diSistema: Bool { (bundleID ?? "").hasPrefix("com.apple.") }
}

// MARK: - Formattazione

enum Formato {
    static func byte(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }
    static func memoria(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory)
    }
    static func percorsoCorto(_ p: String) -> String {
        let h = NSHomeDirectory()
        return p.hasPrefix(h) ? "~" + String(p.dropFirst(h.count)) : p
    }
    static func elementi(_ n: Int) -> String { n == 1 ? "1 elemento" : "\(n) elementi" }
    static func relativa(_ d: Date?) -> String {
        guard let d = d else { return "mai o sconosciuto" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }
    static func percentuale(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
}

// MARK: - Registro delle operazioni (~/Library/Logs/PuliMac.log)

enum Registro {
    static let coda = DispatchQueue(label: "pulimac.registro")
    static let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/PuliMac.log")

    static func scrivi(_ testo: String) {
        let riga = "\(Date().formatted(date: .numeric, time: .standard))  \(testo)\n"
        coda.async {
            let dati = Data(riga.utf8)
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(dati)
                h.closeFile()
            } else {
                try? dati.write(to: url)
            }
        }
    }
}

// MARK: - Lista di esclusione (Impostazioni)

enum Esclusioni {
    static let chiave = "esclusioni"
    static func lista() -> [String] { UserDefaults.standard.stringArray(forKey: chiave) ?? [] }
    static func salva(_ l: [String]) { UserDefaults.standard.set(l, forKey: chiave) }
    static func esclusa(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.path
        return lista().contains { e in
            let base = e.hasSuffix("/") ? String(e.dropLast()) : e
            return p == base || p.hasPrefix(base + "/")
        }
    }
}

// MARK: - Operazioni sui file

enum Pulitore {
    static var fm: FileManager { FileManager.default }
    static var home: String { NSHomeDirectory() }

    /// Spazio occupato su disco (byte) da un file o da una cartella intera.
    static func dimensione(_ url: URL) -> Int64 {
        let chiavi: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let rv = try? url.resourceValues(forKeys: chiavi) else { return 0 }
        if rv.isSymbolicLink == true { return 0 }
        if rv.isDirectory != true {
            return Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
        }
        let chiaviFile: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: Array(chiaviFile),
                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        var totale: Int64 = 0
        var n = 0
        while let f = en.nextObject() as? URL {
            n += 1
            if n % 500 == 0 && Task.isCancelled { break }
            if let v = try? f.resourceValues(forKeys: chiaviFile), v.isRegularFile == true {
                totale += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            }
        }
        return totale
    }

    /// Trasforma un percorso delle regole ("~/Library/Caches/*") nell'elenco dei file reali.
    /// "escludi" vale per tutti i pezzi del percorso trovati col jolly e per l'ultimo pezzo.
    static func espandi(_ modello: String, escludi: [String]) -> [URL] {
        var s = modello.trimmingCharacters(in: .whitespaces)
        if s == "~" { s = home }
        if s.hasPrefix("~/") { s = home + String(s.dropFirst(1)) }
        guard s.hasPrefix("/") else { return [] }
        let parti = s.split(separator: "/").map(String.init)
        guard !parti.isEmpty else { return [] }
        func escluso(_ nome: String) -> Bool { escludi.contains { fnmatch($0, nome, 0) == 0 } }
        var correnti: [String] = ["/"]
        for (i, parte) in parti.enumerated() {
            let ultimo = i == parti.count - 1
            var prossimi: [String] = []
            let jolly = parte.contains("*") || parte.contains("?") || parte.contains("[")
            for base in correnti {
                if jolly {
                    guard let figli = try? fm.contentsOfDirectory(atPath: base) else { continue }
                    for f in figli.sorted() where fnmatch(parte, f, 0) == 0 && !escluso(f) {
                        prossimi.append((base as NSString).appendingPathComponent(f))
                    }
                } else {
                    if ultimo && escluso(parte) { continue }
                    let p = (base as NSString).appendingPathComponent(parte)
                    var cartella: ObjCBool = false
                    if fm.fileExists(atPath: p, isDirectory: &cartella), ultimo || cartella.boolValue {
                        prossimi.append(p)
                    }
                }
            }
            correnti = prossimi
            if correnti.isEmpty { break }
        }
        return correnti.map { URL(fileURLWithPath: $0) }
    }

    // MARK: Pulizia per categorie

    static func analizza(regola: Regola) -> RisultatoCategoria {
        var elementi: [Elemento] = []
        switch regola.id {
        case "homebrew":
            return RisultatoCategoria(regola: regola, elementi: [], totale: Homebrew.stima())
        case "preferenze-rotte":
            elementi = Diagnosi.preferenzeRotte()
        case "avvio-rotti":
            elementi = Diagnosi.avvioRotti()
        default:
            var visti = Set<String>()
            for p in regola.percorsi {
                for u in espandi(p, escludi: regola.escludi ?? []) {
                    guard !visti.contains(u.path), Sicurezza.eliminabile(u) else { continue }
                    visti.insert(u.path)
                    let d = dimensione(u)
                    if d > 0 { elementi.append(Elemento(url: u, dimensione: d)) }
                }
            }
        }
        elementi.sort { $0.dimensione > $1.dimensione }
        return RisultatoCategoria(regola: regola, elementi: elementi,
                                  totale: elementi.reduce(0) { $0 + $1.dimensione })
    }

    /// Pulisce una categoria. Restituisce (byte liberati, elementi saltati).
    static func pulisci(_ c: RisultatoCategoria) -> (Int64, Int) {
        switch c.regola.id {
        case "homebrew":
            return (Homebrew.pulisci(), 0)
        case "preferenze-rotte", "avvio-rotti":
            // Questi vanno nel Cestino (recuperabili), non eliminati.
            var liberati: Int64 = 0
            var saltati = 0
            for e in c.elementi {
                if c.regola.id == "avvio-rotti", let label = Diagnosi.leggiPlistAvvio(e.url)?.label {
                    _ = Processi.esegui("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
                }
                if Sicurezza.cestinabile(e.url), (try? fm.trashItem(at: e.url, resultingItemURL: nil)) != nil {
                    liberati += e.dimensione
                    Registro.scrivi("NEL CESTINO (danneggiato) \(e.url.path)")
                } else {
                    saltati += 1
                }
            }
            return (liberati, saltati)
        default:
            break
        }
        var liberati: Int64 = 0
        var saltati = 0
        for e in c.elementi {
            guard Sicurezza.eliminabile(e.url) else {
                saltati += 1
                Registro.scrivi("RIFIUTATO (fuori dai percorsi consentiti) \(e.url.path)")
                continue
            }
            rimuoviMeglioPossibile(e.url)
            if fm.fileExists(atPath: e.url.path) {
                let resto = dimensione(e.url)
                liberati += max(0, e.dimensione - resto)
                saltati += 1
                Registro.scrivi("PARZIALE (in parte protetto o in uso) \(e.url.path)")
            } else {
                liberati += e.dimensione
                Registro.scrivi("ELIMINATO \(e.url.path)")
            }
        }
        return (liberati, saltati)
    }

    /// Prova a cancellare; se qualcosa dentro è protetto, cancella almeno il resto.
    static func rimuoviMeglioPossibile(_ url: URL) {
        if (try? fm.removeItem(at: url)) != nil { return }
        if let figli = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            for f in figli { rimuoviMeglioPossibile(f) }
            try? fm.removeItem(at: url)
        }
    }

    // MARK: Download vecchi

    static func downloadVecchi(giorni: Int) -> ([Elemento], String?) {
        let dl = URL(fileURLWithPath: home).appendingPathComponent("Downloads")
        let chiavi: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let figli: [URL]
        do {
            figli = try fm.contentsOfDirectory(at: dl, includingPropertiesForKeys: Array(chiavi), options: [.skipsHiddenFiles])
        } catch {
            return ([], "PuliMac non ha il permesso di leggere la cartella Download. Consentilo in Impostazioni di Sistema › Privacy e sicurezza › File e cartelle.")
        }
        let limite = Date().addingTimeInterval(-Double(giorni) * 86_400)
        var risultato: [Elemento] = []
        for u in figli where !Esclusioni.esclusa(u) {
            let rv = try? u.resourceValues(forKeys: chiavi)
            let data = rv?.addedToDirectoryDate ?? rv?.contentModificationDate ?? Date()
            if data < limite {
                risultato.append(Elemento(url: u, dimensione: dimensione(u), data: data))
            }
        }
        return (risultato.sorted { $0.dimensione > $1.dimensione }, nil)
    }

    // MARK: File grandi

    static func fileGrandi(sogliaMB: Int, progresso: @escaping @Sendable (Int) -> Void) -> [Elemento] {
        let radice = URL(fileURLWithPath: home)
        let chiavi: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isPackageKey,
                                           .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                           .contentModificationDateKey]
        let soglia = Int64(sogliaMB) * 1_048_576
        guard let en = fm.enumerator(at: radice, includingPropertiesForKeys: Array(chiavi),
                                     options: [], errorHandler: { _, _ in true }) else { return [] }
        var risultato: [Elemento] = []
        var esaminati = 0
        while let u = en.nextObject() as? URL {
            if Task.isCancelled { break }
            esaminati += 1
            if esaminati % 3000 == 0 { progresso(esaminati) }
            guard let rv = try? u.resourceValues(forKeys: chiavi) else { continue }
            if rv.isDirectory == true {
                let nome = u.lastPathComponent
                let inHome = u.deletingLastPathComponent().path == radice.path
                if (inHome && (nome == "Library" || nome == ".Trash")) || rv.isPackage == true
                    || nome == "node_modules" || nome == ".git" || Esclusioni.esclusa(u) {
                    en.skipDescendants()
                }
                continue
            }
            guard rv.isRegularFile == true else { continue }
            // Spazio realmente occupato: i file rimasti solo su iCloud valgono 0 e non compaiono.
            let d = Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
            if d >= soglia {
                risultato.append(Elemento(url: u, dimensione: d, data: rv.contentModificationDate))
            }
        }
        progresso(esaminati)
        return Array(risultato.sorted { $0.dimensione > $1.dimensione }.prefix(400))
    }

    static var cartellaCestino: URL { URL(fileURLWithPath: home).appendingPathComponent(".Trash") }
}

// MARK: - Elementi danneggiati

enum Diagnosi {
    /// Legge un file di avvio (LaunchAgent/Daemon): etichetta e programma che avvia.
    static func leggiPlistAvvio(_ url: URL) -> (label: String, eseguibile: String?, argomenti: [String])? {
        guard let d = try? Data(contentsOf: url),
              let p = (try? PropertyListSerialization.propertyList(from: d, options: [], format: nil)) as? [String: Any]
        else { return nil }
        let label = (p["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let argomenti = (p["ProgramArguments"] as? [String]) ?? []
        let eseguibile = (p["Program"] as? String) ?? argomenti.first
        return (label, eseguibile, argomenti)
    }

    static func preferenzeRotte() -> [Elemento] {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Preferences")
        guard let figli = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        var r: [Elemento] = []
        for f in figli where f.pathExtension == "plist" && !f.lastPathComponent.hasPrefix("com.apple.") {
            guard let d = try? Data(contentsOf: f) else { continue }
            let leggibile = (try? PropertyListSerialization.propertyList(from: d, options: [], format: nil)) != nil
            if d.isEmpty || !leggibile {
                r.append(Elemento(url: f, dimensione: max(Int64(d.count), 1)))
            }
        }
        return r
    }

    /// Agenti di avvio dell'utente che puntano a un programma che non esiste più.
    static func avvioRotti() -> [Elemento] {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/LaunchAgents")
        guard let figli = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        var r: [Elemento] = []
        for f in figli where f.pathExtension == "plist" {
            guard let info = leggiPlistAvvio(f), !info.label.hasPrefix("com.apple."),
                  let e = info.eseguibile, e.hasPrefix("/") else { continue }
            if !FileManager.default.fileExists(atPath: e) {
                r.append(Elemento(url: f, dimensione: max(Pulitore.dimensione(f), 1)))
            }
        }
        return r
    }
}

// MARK: - Cestino (recuperabile con "Rimetti al suo posto")

enum Cestino {
    @MainActor
    static func sposta(_ url: URL) async -> Bool {
        guard Sicurezza.cestinabile(url) else {
            Registro.scrivi("RIFIUTATO (percorso protetto) \(url.path)")
            return false
        }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            // Per elementi dell'amministratore: chiedo al Finder (può chiedere la password).
            let ok: Bool = await withCheckedContinuation { cont in
                NSWorkspace.shared.recycle([url]) { _, errore in cont.resume(returning: errore == nil) }
            }
            if !ok {
                Registro.scrivi("NON SPOSTATO \(url.path)")
                return false
            }
        }
        if FileManager.default.fileExists(atPath: url.path) { return false }
        Registro.scrivi("NEL CESTINO \(url.path)")
        return true
    }
}

// MARK: - Homebrew

enum Homebrew {
    static var percorso: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func stima() -> Int64 {
        guard let b = percorso else { return 0 }
        return leggiStima(Processi.esegui(b, ["cleanup", "-n", "--prune=all"]).uscita)
    }

    static func pulisci() -> Int64 {
        guard let b = percorso else { return 0 }
        let prima = stima()
        _ = Processi.esegui(b, ["cleanup", "--prune=all", "-s"])
        Registro.scrivi("HOMEBREW cleanup eseguito")
        return max(0, prima - stima())
    }

    /// Legge "This operation would free approximately 1.2GB of disk space."
    static func leggiStima(_ testo: String) -> Int64 {
        let unita: [(String, Double)] = [("TB", 1_099_511_627_776), ("GB", 1_073_741_824),
                                          ("MB", 1_048_576), ("KB", 1024), ("B", 1)]
        for riga in testo.split(separator: "\n") where riga.contains("approximately") {
            for parola in riga.split(separator: " ") {
                let t = String(parola)
                for (u, m) in unita where t.hasSuffix(u) {
                    if let v = Double(t.dropLast(u.count)) { return Int64(v * m) }
                }
            }
        }
        return 0
    }
}

// MARK: - Esecuzione di comandi

enum Processi {
    static func esegui(_ eseguibile: String, _ argomenti: [String]) -> (stato: Int32, uscita: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: eseguibile)
        p.arguments = argomenti
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["LANG"] = "en_US.UTF-8"
        p.environment = env
        let tubo = Pipe()
        p.standardOutput = tubo
        p.standardError = tubo
        do { try p.run() } catch { return (-1, "") }
        let dati = tubo.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: dati, as: UTF8.self))
    }

    static func shell(_ comando: String) -> (stato: Int32, uscita: String) {
        esegui("/bin/sh", ["-c", comando])
    }
}

/// Comandi che richiedono la password di amministratore (macOS la chiede con la sua finestra).
enum Amministratore {
    static func esegui(_ comando: String) -> (ok: Bool, uscita: String) {
        let protetto = comando
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(protetto)\" with administrator privileges"
        let r = Processi.esegui("/usr/bin/osascript", ["-e", script])
        return (r.stato == 0, r.uscita)
    }

    static func etichettaValida(_ s: String) -> Bool {
        !s.isEmpty && s.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
    }
}

// MARK: - Disinstallatore: elenco app e file collegati

enum Disinstallatore {
    static func elenco() -> [AppInstallata] {
        let fm = FileManager.default
        var risultato: [AppInstallata] = []
        func scorri(_ cartella: URL, profondita: Int) {
            guard let figli = try? fm.contentsOfDirectory(at: cartella, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles]) else { return }
            for f in figli {
                if f.pathExtension == "app" {
                    risultato.append(AppInstallata(url: f, nome: f.deletingPathExtension().lastPathComponent,
                                                   bundleID: Bundle(url: f)?.bundleIdentifier))
                } else if profondita < 1, (try? f.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    scorri(f, profondita: profondita + 1)
                }
            }
        }
        scorri(URL(fileURLWithPath: "/Applications"), profondita: 0)
        scorri(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications"), profondita: 0)
        return risultato.sorted { $0.nome.localizedCaseInsensitiveCompare($1.nome) == .orderedAscending }
    }

    /// L'app più i file che lascia nella Libreria, con le dimensioni.
    static func elementi(_ a: AppInstallata, includiApp: Bool = true) -> [Elemento] {
        ((includiApp ? [a.url] : []) + residui(a)).map { Elemento(url: $0, dimensione: Pulitore.dimensione($0)) }
    }

    static func residui(_ a: AppInstallata) -> [URL] {
        let fm = FileManager.default
        let L = NSHomeDirectory() + "/Library"
        var candidati: [String] = []
        if let id = a.bundleID, !id.isEmpty, id.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil {
            candidati += ["\(L)/Application Support/\(id)", "\(L)/Caches/\(id)", "\(L)/Preferences/\(id).plist",
                          "\(L)/Containers/\(id)", "\(L)/Saved Application State/\(id).savedState",
                          "\(L)/HTTPStorages/\(id)", "\(L)/HTTPStorages/\(id).binarycookies",
                          "\(L)/WebKit/\(id)", "\(L)/Cookies/\(id).binarycookies",
                          "\(L)/Logs/\(id)", "\(L)/Application Scripts/\(id)"]
            candidati += corrispondenze(in: "\(L)/Preferences/ByHost", modello: "\(id).*.plist")
            candidati += corrispondenze(in: "\(L)/Group Containers", modello: "*.\(id)")
            candidati += corrispondenze(in: "\(L)/LaunchAgents", modello: "\(id)*.plist")
        }
        if !a.nome.isEmpty, !a.nome.contains("/") {
            candidati += ["\(L)/Application Support/\(a.nome)", "\(L)/Caches/\(a.nome)", "\(L)/Logs/\(a.nome)"]
        }
        var visti = Set<String>()
        var risultato: [URL] = []
        for p in candidati where !visti.contains(p) {
            visti.insert(p)
            guard fm.fileExists(atPath: p) else { continue }
            let padre = (p as NSString).deletingLastPathComponent
            if padre == NSHomeDirectory() || padre == L { continue }   // mai cartelle di primo livello
            risultato.append(URL(fileURLWithPath: p))
        }
        return risultato
    }

    static func corrispondenze(in cartella: String, modello: String) -> [String] {
        guard let figli = try? FileManager.default.contentsOfDirectory(atPath: cartella) else { return [] }
        return figli.filter { fnmatch(modello, $0, 0) == 0 }.map { "\(cartella)/\($0)" }
    }
}

// MARK: - Sicurezza: limiti che valgono SEMPRE

enum Sicurezza {
    static var home: String { NSHomeDirectory() }

    private static func normalizzato(_ url: URL) -> String? {
        let p = url.standardizedFileURL.path
        if p.contains("/../") || p.hasSuffix("/..") || p.isEmpty { return nil }
        return p
    }

    /// Cancellazione DEFINITIVA: solo dentro cartelle di cache, log e file temporanei.
    static func eliminabile(_ url: URL) -> Bool {
        guard let p = normalizzato(url), !Esclusioni.esclusa(url) else { return false }
        if p.hasPrefix(home + "/Library/Application Support/PuliMac") { return false }
        if p == home + "/Library/Logs/PuliMac.log" { return false }
        let consentite: [(String, Int)] = [
            ("/Library/Caches/", 1), ("/Library/Logs/", 1), ("/Library/Developer/", 2),
            ("/Library/Application Support/", 2), ("/Library/iTunes/", 2), ("/.npm/", 1), ("/.gradle/", 2),
        ]
        for (radice, minimo) in consentite {
            let r = home + radice
            if p.hasPrefix(r) {
                return p.dropFirst(r.count).split(separator: "/").count >= minimo
            }
        }
        if p.hasPrefix(home + "/Library/Containers/") {
            if p.contains("/Data/Library/Caches/") { return true }
            if p.hasPrefix(home + "/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/") { return true }
        }
        return false
    }

    /// Cancellazione DEFINITIVA dei dati di navigazione (sezione Privacy).
    static func eliminabilePrivacy(_ url: URL) -> Bool {
        guard let p = normalizzato(url), !Esclusioni.esclusa(url) else { return false }
        let AS = home + "/Library/Application Support/"
        let consentite = [
            AS + "Google/Chrome/", AS + "Microsoft Edge/", AS + "BraveSoftware/Brave-Browser/",
            AS + "Arc/User Data/", AS + "Vivaldi/", AS + "com.operasoftware.Opera/", AS + "Firefox/Profiles/",
            AS + "com.apple.sharedfilelist/",
            home + "/Library/Safari/", home + "/Library/Cookies/", home + "/Library/Caches/com.apple.Safari/",
            home + "/Library/Containers/com.apple.Safari/Data/Library/",
            home + "/.zsh_sessions/",
        ]
        if p == home + "/.zsh_history" || p == home + "/.bash_history" || p == home + "/Library/Caches/com.apple.Safari" {
            return true
        }
        return consentite.contains { p.hasPrefix($0) && p.count > $0.count }
    }

    /// Spostamento nel CESTINO: ovunque nella tua cartella o in Applicazioni,
    /// tranne le cartelle principali e i dati delicati (portachiavi, iCloud, Mail, Messaggi, Foto).
    static func cestinabile(_ url: URL) -> Bool {
        guard let p = normalizzato(url), !Esclusioni.esclusa(url) else { return false }
        var vietati: Set<String> = ["/", "/Applications", "/System", "/Library", "/Users", "/usr", "/bin",
                                    "/sbin", "/private", "/opt", home]
        for c in ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public",
                  "Applications", "Library"] {
            vietati.insert(home + "/" + c)
        }
        if vietati.contains(p) { return false }
        if (p as NSString).deletingLastPathComponent == home + "/Library" { return false }
        for x in ["/Library/Keychains", "/Library/Mobile Documents", "/Library/CloudStorage",
                  "/Library/Mail", "/Library/Messages", "/Library/Application Support/PuliMac"]
            where p.hasPrefix(home + x) {
            return false
        }
        if p.hasSuffix(".photoslibrary") { return false }
        // Pochi posti di sistema ammessi (plug-in ed elementi di avvio), solo un livello sotto.
        let sistema = ["/Library/PreferencePanes/", "/Library/Internet Plug-Ins/", "/Library/QuickLook/",
                       "/Library/Spotlight/", "/Library/Screen Savers/", "/Library/LaunchAgents/", "/Library/LaunchDaemons/"]
        if let r = sistema.first(where: { p.hasPrefix($0) }) {
            return p.dropFirst(r.count).split(separator: "/").count == 1
        }
        return p.hasPrefix(home + "/") || p.hasPrefix("/Applications/")
    }
}
