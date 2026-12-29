// Privacy.swift
// Cancella le tracce di navigazione dei browser e del sistema.
// I segnalibri e le password salvate NON vengono mai toccati.
// Per aggiungere un browser basato su Chromium: aggiungi una riga in ScannerPrivacy.tutti().

import SwiftUI
import AppKit

struct VocePrivacy: Identifiable, Hashable {
    let id: String
    let titolo: String
    let descrizione: String
    let percorsi: [URL]
    let dimensione: Int64
    let consigliata: Bool
}

struct BrowserPrivacy: Identifiable {
    let id: String
    let nome: String
    let bundleID: String?
    let icona: String
    var voci: [VocePrivacy]
    var protetto: Bool = false
}

enum ScannerPrivacy {
    static var home: String { NSHomeDirectory() }
    static var fm: FileManager { FileManager.default }

    static func voce(_ id: String, _ titolo: String, _ descrizione: String, _ percorsi: [URL], consigliata: Bool) -> VocePrivacy? {
        let esistenti = percorsi.filter { fm.fileExists(atPath: $0.path) }
        guard !esistenti.isEmpty else { return nil }
        let d = esistenti.reduce(Int64(0)) { $0 + Pulitore.dimensione($1) }
        return VocePrivacy(id: id, titolo: titolo, descrizione: descrizione, percorsi: esistenti,
                           dimensione: max(d, 1), consigliata: consigliata)
    }

    static func chromium(id: String, nome: String, bundle: String, base: String) -> BrowserPrivacy? {
        let radice = home + "/Library/Application Support/" + base
        guard let contenuto = try? fm.contentsOfDirectory(atPath: radice) else { return nil }
        let profili = contenuto.filter { $0 == "Default" || $0.hasPrefix("Profile ") }.map { radice + "/" + $0 }
        guard !profili.isEmpty else { return nil }
        func raccogli(_ nomi: [String]) -> [URL] {
            profili.flatMap { p in nomi.map { URL(fileURLWithPath: p + "/" + $0) } }
        }
        let voci = [
            voce("\(id).cronologia", "Cronologia", "Siti visitati, download e suggerimenti della barra degli indirizzi.",
                 raccogli(["History", "History-journal", "Visited Links", "Top Sites", "Top Sites-journal",
                           "Shortcuts", "Shortcuts-journal", "Network Action Predictor", "Network Action Predictor-journal"]),
                 consigliata: true),
            voce("\(id).cache", "Cache", "Copie temporanee delle pagine: si ricreano navigando.",
                 raccogli(["Cache", "Code Cache", "GPUCache", "Service Worker/CacheStorage"]), consigliata: true),
            voce("\(id).cookie", "Cookie", "Ti disconnette dai siti: dovrai rifare l'accesso.",
                 raccogli(["Cookies", "Cookies-journal", "Network/Cookies", "Network/Cookies-journal"]), consigliata: false),
            voce("\(id).sessioni", "Schede e sessioni", "Le schede aperte e chiuse di recente: al riavvio non verranno riaperte.",
                 raccogli(["Sessions", "Current Session", "Current Tabs", "Last Session", "Last Tabs"]), consigliata: false),
        ].compactMap { $0 }
        return voci.isEmpty ? nil : BrowserPrivacy(id: id, nome: nome, bundleID: bundle, icona: "globe", voci: voci)
    }

    static func safari() -> BrowserPrivacy? {
        guard fm.fileExists(atPath: "/Applications/Safari.app") else { return nil }
        let s = home + "/Library/Safari"
        let leggibile = (try? fm.contentsOfDirectory(atPath: s)) != nil
        if !leggibile {
            return BrowserPrivacy(id: "safari", nome: "Safari", bundleID: "com.apple.Safari", icona: "safari", voci: [], protetto: true)
        }
        func u(_ p: String) -> URL { URL(fileURLWithPath: p) }
        let voci = [
            voce("safari.cronologia", "Cronologia", "Siti visitati, schede chiuse di recente e ultima sessione.",
                 [u(s + "/History.db"), u(s + "/History.db-wal"), u(s + "/History.db-shm"),
                  u(s + "/LastSession.plist"), u(s + "/RecentlyClosedTabs.plist")], consigliata: true),
            voce("safari.cache", "Cache", "Copie temporanee delle pagine: si ricreano navigando.",
                 [u(home + "/Library/Caches/com.apple.Safari"),
                  u(home + "/Library/Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari")], consigliata: true),
            voce("safari.cookie", "Cookie", "Ti disconnette dai siti: dovrai rifare l'accesso.",
                 [u(home + "/Library/Cookies/Cookies.binarycookies"),
                  u(home + "/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies")], consigliata: false),
        ].compactMap { $0 }
        return BrowserPrivacy(id: "safari", nome: "Safari", bundleID: "com.apple.Safari", icona: "safari", voci: voci)
    }

    static func firefox() -> BrowserPrivacy? {
        let radice = home + "/Library/Application Support/Firefox/Profiles"
        guard let profili = try? fm.contentsOfDirectory(atPath: radice) else { return nil }
        let cartelle = profili.map { radice + "/" + $0 }
        func raccogli(_ nomi: [String]) -> [URL] {
            cartelle.flatMap { p in nomi.map { URL(fileURLWithPath: p + "/" + $0) } }
        }
        let voci = [
            voce("firefox.cookie", "Cookie", "Ti disconnette dai siti: dovrai rifare l'accesso.",
                 raccogli(["cookies.sqlite", "cookies.sqlite-wal", "cookies.sqlite-shm"]), consigliata: false),
            voce("firefox.moduli", "Dati dei moduli", "Testi digitati in passato nei campi dei siti.",
                 raccogli(["formhistory.sqlite"]), consigliata: true),
            voce("firefox.sessioni", "Schede e sessioni", "Le schede da ripristinare: al riavvio non verranno riaperte.",
                 raccogli(["sessionstore.jsonlz4", "sessionstore-backups"]), consigliata: false),
        ].compactMap { $0 }
        // La cronologia di Firefox sta nello stesso file dei segnalibri: per sicurezza non la tocco.
        return voci.isEmpty ? nil : BrowserPrivacy(id: "firefox", nome: "Firefox", bundleID: "org.mozilla.firefox", icona: "flame", voci: voci)
    }

    static func sistema() -> BrowserPrivacy? {
        let sfl = home + "/Library/Application Support/com.apple.sharedfilelist"
        var recenti: [URL] = []
        if let figli = try? fm.contentsOfDirectory(atPath: sfl) {
            for f in figli where f.contains("Recent") || f.contains("ApplicationRecentDocuments") {
                recenti.append(URL(fileURLWithPath: sfl + "/" + f))
            }
        }
        var terminale = [URL(fileURLWithPath: home + "/.zsh_history"), URL(fileURLWithPath: home + "/.bash_history")]
        if let s = try? fm.contentsOfDirectory(atPath: home + "/.zsh_sessions") {
            terminale += s.map { URL(fileURLWithPath: home + "/.zsh_sessions/" + $0) }
        }
        let voci = [
            voce("sistema.recenti", "Elementi recenti", "L'elenco di documenti, app e server aperti di recente (menu Apple e app).",
                 recenti, consigliata: true),
            voce("sistema.terminale", "Cronologia del Terminale", "I comandi digitati nel Terminale.",
                 terminale, consigliata: false),
        ].compactMap { $0 }
        return voci.isEmpty ? nil : BrowserPrivacy(id: "sistema", nome: "macOS", bundleID: nil, icona: "desktopcomputer", voci: voci)
    }

    static func tutti() -> [BrowserPrivacy] {
        [
            safari(),
            chromium(id: "chrome", nome: "Google Chrome", bundle: "com.google.Chrome", base: "Google/Chrome"),
            chromium(id: "edge", nome: "Microsoft Edge", bundle: "com.microsoft.edgemac", base: "Microsoft Edge"),
            chromium(id: "brave", nome: "Brave", bundle: "com.brave.Browser", base: "BraveSoftware/Brave-Browser"),
            chromium(id: "arc", nome: "Arc", bundle: "company.thebrowser.Browser", base: "Arc/User Data"),
            chromium(id: "vivaldi", nome: "Vivaldi", bundle: "com.vivaldi.Vivaldi", base: "Vivaldi"),
            chromium(id: "opera", nome: "Opera", bundle: "com.operasoftware.Opera", base: "com.operasoftware.Opera"),
            firefox(),
            sistema(),
        ].compactMap { $0 }
    }
}

@MainActor
final class ModelloPrivacy: ObservableObject {
    @Published var browser: [BrowserPrivacy] = []
    @Published var scelte: Set<String> = []
    @Published var inCorso = false
    @Published var fatto = false
    @Published var esito: String?

    var vociScelte: [VocePrivacy] { browser.flatMap { $0.voci }.filter { scelte.contains($0.id) } }

    /// Browser coinvolti nella selezione che sono ancora aperti.
    var browserAperti: [BrowserPrivacy] {
        browser.filter { b in
            guard let id = b.bundleID, b.voci.contains(where: { scelte.contains($0.id) }) else { return false }
            return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        }
    }

    func analizza() async {
        inCorso = true
        esito = nil
        let b = await Task.detached(priority: .userInitiated) { ScannerPrivacy.tutti() }.value
        browser = b
        scelte = Set(b.flatMap { $0.voci }.filter { $0.consigliata }.map { $0.id })
        inCorso = false
        fatto = true
    }

    func chiudiBrowserAperti() async {
        for b in browserAperti {
            if let id = b.bundleID {
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) { _ = app.terminate() }
            }
        }
        try? await Task.sleep(nanoseconds: 2_500_000_000)
    }

    func pulisci() async {
        let voci = vociScelte
        guard !voci.isEmpty else { return }
        inCorso = true
        let r = await Task.detached(priority: .userInitiated) { () -> (Int64, Int) in
            var liberati: Int64 = 0
            var saltati = 0
            for v in voci {
                for u in v.percorsi {
                    guard Sicurezza.eliminabilePrivacy(u) else { saltati += 1; continue }
                    Pulitore.rimuoviMeglioPossibile(u)
                    if FileManager.default.fileExists(atPath: u.path) { saltati += 1 } else { Registro.scrivi("PRIVACY eliminato \(u.path)") }
                }
                liberati += v.dimensione
            }
            if voci.contains(where: { $0.id == "sistema.recenti" }) {
                _ = Processi.esegui("/usr/bin/killall", ["sharedfilelistd"])
            }
            return (liberati, saltati)
        }.value
        esito = r.1 == 0 ? "Fatto: tracce cancellate (\(Formato.byte(r.0)))." : "Fatto, ma \(r.1) file erano protetti o in uso."
        inCorso = false
        await analizza()
        esito = r.1 == 0 ? "Fatto: tracce cancellate (\(Formato.byte(r.0)))." : "Fatto, ma \(r.1) file erano protetti o in uso."
    }
}

@MainActor
struct VistaPrivacy: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var p: ModelloPrivacy
    @State private var conferma = false
    @State private var avvisoAperti = false

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.privacy) {
                Button {
                    Task { await p.analizza() }
                } label: {
                    Label("Aggiorna", systemImage: "arrow.clockwise")
                }
                .disabled(p.inCorso)
            }
            if p.inCorso && !p.fatto {
                Spacer()
                AnelloRotante(colore: .pink).frame(width: 90, height: 90)
                Spacer()
            } else if p.browser.isEmpty {
                VuotoCentrato(testo: p.fatto ? "Nessuna traccia trovata." : "Carico…", icona: "hand.raised")
            } else {
                List {
                    ForEach(p.browser) { b in
                        Section {
                            if b.protetto {
                                HStack {
                                    Label("macOS protegge i dati di Safari: per pulirli dai a PuliMac l'Accesso completo al disco.", systemImage: "lock")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Apri impostazioni") {
                                        m.apriImpostazioni("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
                                    }
                                }
                            }
                            ForEach(b.voci) { v in
                                HStack(spacing: 12) {
                                    Toggle("", isOn: Binding(
                                        get: { p.scelte.contains(v.id) },
                                        set: { x in if x { p.scelte.insert(v.id) } else { p.scelte.remove(v.id) } }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.titolo).font(.headline)
                                        Text(v.descrizione).font(.callout).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Formato.byte(v.dimensione)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                        } header: {
                            HStack(spacing: 8) {
                                IconaBrowser(bundleID: b.bundleID, simbolo: b.icona)
                                Text(b.nome).font(.headline)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                if let e = p.esito {
                    Label(e, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text("Segnalibri e password salvate non vengono mai toccati.").foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if p.browserAperti.isEmpty { conferma = true } else { avvisoAperti = true }
                } label: {
                    Label("Pulisci (\(p.scelte.count))", systemImage: "hand.raised.fill").padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .controlSize(.large)
                .disabled(p.scelte.isEmpty || p.inCorso)
            }
            .padding(14)
        }
        .task { if !p.fatto { await p.analizza() } }
        .alert("Cancellare le tracce selezionate?", isPresented: $conferma) {
            Button("Cancella", role: .destructive) { Task { await p.pulisci() } }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("L'operazione è definitiva. Se hai scelto i cookie, dovrai rifare l'accesso ai siti.")
        }
        .alert("Chiudi prima i browser", isPresented: $avvisoAperti) {
            Button("Chiudi e continua", role: .destructive) {
                Task {
                    await p.chiudiBrowserAperti()
                    await p.pulisci()
                }
            }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Sono aperti: \(p.browserAperti.map { $0.nome }.joined(separator: ", ")). Per cancellare le tracce devono essere chiusi.")
        }
    }
}

/// Icona dell'app del browser, se installata; altrimenti un simbolo.
@MainActor
struct IconaBrowser: View {
    let bundleID: String?
    let simbolo: String

    var body: some View {
        if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: simbolo).frame(width: 20, height: 20)
        }
    }
}
