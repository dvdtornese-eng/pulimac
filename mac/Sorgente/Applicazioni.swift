// Applicazioni.swift
// Disinstallatore (con dimensioni e ultimo utilizzo), "Ripristina app"
// (cancella i dati ma tiene l'app) e Avanzi di app già cancellate.

import SwiftUI
import AppKit
import CoreServices

struct DettagliApp {
    var dimensione: Int64
    var ultimoUso: Date?
    var versione: String?
    var appStore: Bool
}

enum InfoApp {
    static func dettagli(_ a: AppInstallata) -> DettagliApp {
        var ultimo: Date?
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, a.url as CFURL) {
            ultimo = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        let info = Bundle(url: a.url)?.infoDictionary
        let versione = info?["CFBundleShortVersionString"] as? String
        let appStore = FileManager.default.fileExists(atPath: a.url.appendingPathComponent("Contents/_MASReceipt/receipt").path)
        return DettagliApp(dimensione: Pulitore.dimensione(a.url), ultimoUso: ultimo, versione: versione, appStore: appStore)
    }
}

enum ScannerAvanzi {
    static func sembraBundleID(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9_-]+){2,}$", options: .regularExpression) != nil
    }

    static func installata(_ id: String) -> Bool {
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() else { return false }
        return (urls as NSArray).count > 0
    }

    /// Cartelle e file nella Libreria che appartengono ad app non più installate.
    static func cerca(installate: [AppInstallata]) -> [Elemento] {
        let fm = FileManager.default
        let L = NSHomeDirectory() + "/Library/"
        let ids = Set(installate.compactMap { $0.bundleID })
        let cartelle = ["Application Support", "Caches", "Preferences", "Containers", "Saved Application State",
                        "HTTPStorages", "WebKit", "Logs", "Application Scripts", "Cookies"]
        var r: [Elemento] = []
        for c in cartelle {
            guard let figli = try? fm.contentsOfDirectory(atPath: L + c) else { continue }
            for nome in figli {
                if Task.isCancelled { return r }
                var id = nome
                for suffisso in [".plist", ".savedState", ".binarycookies"] where id.hasSuffix(suffisso) {
                    id = String(id.dropLast(suffisso.count))
                }
                let minuscolo = id.lowercased()
                guard sembraBundleID(id), !minuscolo.hasPrefix("com.apple."), !minuscolo.hasPrefix("group."),
                      !minuscolo.hasPrefix("local.pulimac"), !minuscolo.hasPrefix("org.mozilla.") || !installata("org.mozilla.firefox")
                else { continue }
                if ids.contains(id) || ids.contains(where: { id.hasPrefix($0 + ".") }) || installata(id) { continue }
                let url = URL(fileURLWithPath: L + c + "/" + nome)
                guard Sicurezza.cestinabile(url) else { continue }
                r.append(Elemento(url: url, dimensione: max(Pulitore.dimensione(url), 1)))
            }
        }
        return r.sorted { $0.dimensione > $1.dimensione }
    }
}

@MainActor
final class ModelloApp: ObservableObject {
    @Published var app: [AppInstallata] = []
    @Published var dettagli: [String: DettagliApp] = [:]
    @Published var caricamento = false
    @Published var avanzi: [Elemento] = []
    @Published var avanziInCorso = false
    @Published var avanziCercati = false
    private var taskDettagli: Task<Void, Never>?

    func carica() {
        guard !caricamento else { return }
        caricamento = true
        Task {
            let elenco = await Task.detached { Disinstallatore.elenco() }.value
            app = elenco
            caricamento = false
            arricchisci()
        }
    }

    /// Calcola dimensioni e ultimo utilizzo un'app alla volta, senza bloccare la finestra.
    private func arricchisci() {
        taskDettagli?.cancel()
        let elenco = app
        taskDettagli = Task.detached(priority: .utility) { [weak self] in
            for a in elenco {
                if Task.isCancelled { return }
                let d = InfoApp.dettagli(a)
                await self?.imposta(a.id, d)
            }
        }
    }

    private func imposta(_ id: String, _ d: DettagliApp) {
        dettagli[id] = d
    }

    func rimuoviDallElenco(_ a: AppInstallata) {
        app.removeAll { $0.id == a.id }
    }

    func cercaAvanzi() {
        guard !avanziInCorso else { return }
        avanziInCorso = true
        Task {
            if app.isEmpty { app = await Task.detached { Disinstallatore.elenco() }.value }
            let installate = app
            avanzi = await Task.detached(priority: .userInitiated) { ScannerAvanzi.cerca(installate: installate) }.value
            avanziInCorso = false
            avanziCercati = true
        }
    }

    /// Disinstalla (o ripristina) un'app: chiude l'app, ferma i suoi agenti, sposta tutto nel Cestino.
    func disinstalla(_ a: AppInstallata, elementi: [Elemento], motore: Motore, tieniApp: Bool) async -> String {
        if let id = a.bundleID {
            let aperte = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            if !aperte.isEmpty {
                for aperta in aperte { _ = aperta.terminate() }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
        for e in elementi where e.url.path.contains("/Library/LaunchAgents/") {
            let percorso = e.url.path
            _ = await Task.detached { Processi.esegui("/bin/launchctl", ["bootout", "gui/\(getuid())", percorso]) }.value
        }
        let daSpostare = tieniApp ? elementi.filter { $0.url != a.url } : elementi
        let r = await motore.spostaNelCestino(daSpostare)
        Registro.scrivi("\(tieniApp ? "RIPRISTINATA" : "DISINSTALLATA") \(a.nome) (\(a.bundleID ?? "?"))")
        if !tieniApp && r.spostati.contains(a.id) { rimuoviDallElenco(a) }
        if r.nonSpostati == 0 {
            return tieniApp
                ? "\(a.nome) è stata ripristinata: dati e impostazioni nel Cestino (\(Formato.byte(r.byte))). Alla prossima apertura ripartirà da zero."
                : "\(a.nome) è stata disinstallata: \(Formato.elementi(r.spostati.count)) nel Cestino (\(Formato.byte(r.byte)))."
        }
        return "Spostati nel Cestino: \(Formato.elementi(r.spostati.count)). Non spostati: \(Formato.elementi(r.nonSpostati)) (protetti da macOS o in uso)."
    }
}

// MARK: - Vista Disinstalla

enum OrdineApp: String, CaseIterable, Identifiable {
    case nome = "Nome"
    case dimensione = "Dimensione"
    case uso = "Ultimo utilizzo"
    var id: String { rawValue }
}

@MainActor
struct VistaDisinstalla: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var ma: ModelloApp
    @State private var filtro = ""
    @State private var scelta: AppInstallata?
    @State private var ordine: OrdineApp = .nome
    @State private var soloInutilizzate = false

    private var filtrate: [AppInstallata] {
        var l = filtro.isEmpty ? ma.app : ma.app.filter { $0.nome.localizedCaseInsensitiveContains(filtro) }
        if soloInutilizzate {
            let limite = Date().addingTimeInterval(-180 * 86_400)
            l = l.filter { a in
                guard !a.diSistema, let d = ma.dettagli[a.id] else { return false }
                return (d.ultimoUso ?? .distantPast) < limite
            }
        }
        switch ordine {
        case .nome: return l
        case .dimensione: return l.sorted { (ma.dettagli[$0.id]?.dimensione ?? 0) > (ma.dettagli[$1.id]?.dimensione ?? 0) }
        case .uso: return l.sorted { (ma.dettagli[$0.id]?.ultimoUso ?? .distantPast) < (ma.dettagli[$1.id]?.ultimoUso ?? .distantPast) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.disinstalla)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    VStack(spacing: 8) {
                        TextField("Cerca un'app", text: $filtro).textFieldStyle(.roundedBorder)
                        HStack {
                            Picker("Ordina", selection: $ordine) {
                                ForEach(OrdineApp.allCases) { o in Text(o.rawValue).tag(o) }
                            }
                            .labelsHidden()
                            Toggle("Inutilizzate da 6 mesi", isOn: $soloInutilizzate)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                        }
                    }
                    .padding(10)
                    List(selection: Binding(
                        get: { scelta?.id },
                        set: { id in scelta = ma.app.first { $0.id == id } }
                    )) {
                        ForEach(filtrate) { a in
                            RigaApp(a: a, d: ma.dettagli[a.id]).tag(a.id)
                        }
                    }
                    .listStyle(.inset)
                    if ma.caricamento { ProgressView().controlSize(.small).padding(6) }
                }
                .frame(width: 340)
                Divider()
                if let a = scelta {
                    DettaglioApp(app: a, ma: ma).id(a.id)
                } else {
                    VuotoCentrato(testo: ma.app.isEmpty ? "Carico l'elenco delle app…" : "Scegli un'app dall'elenco.",
                                  icona: "xmark.bin")
                }
            }
        }
        .onAppear { if ma.app.isEmpty { ma.carica() } }
    }
}

@MainActor
private struct RigaApp: View {
    let a: AppInstallata
    let d: DettagliApp?

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: a.url.path))
                .resizable()
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(a.nome).lineLimit(1)
                if let d = d {
                    Text("Usata \(Formato.relativa(d.ultimoUso))").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if a.diSistema {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.tertiary)
            } else if let d = d {
                Text(Formato.byte(d.dimensione)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
struct DettaglioApp: View {
    @EnvironmentObject var m: Motore
    let app: AppInstallata
    @ObservedObject var ma: ModelloApp
    @State private var elementi: [Elemento] = []
    @State private var scelti: Set<String> = []
    @State private var calcolo = true
    @State private var conferma = false
    @State private var confermaRipristino = false
    @State private var esito: String?

    private var totale: Int64 { elementi.filter { scelti.contains($0.id) }.reduce(0) { $0 + $1.dimensione } }
    private var dati: [Elemento] { elementi.filter { $0.url != app.url } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.nome).font(.title.bold())
                    Text(app.bundleID ?? "identificativo non trovato")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let d = ma.dettagli[app.id] {
                        HStack(spacing: 6) {
                            if let v = d.versione { Distintivo(testo: "Versione \(v)", colore: .blue) }
                            if d.appStore { Distintivo(testo: "App Store", colore: .cyan) }
                            Distintivo(testo: "Usata \(Formato.relativa(d.ultimoUso))", colore: .gray)
                        }
                    }
                }
            }
            if app.diSistema {
                Label("È un'app di sistema di Apple: macOS non permette di rimuoverla e PuliMac non la tocca.",
                      systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
                Spacer()
            } else if let esito = esito {
                Label(esito, systemImage: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                Text("Se cambi idea, trovi tutto nel Cestino: tasto destro › Rimetti al suo posto.")
                    .foregroundStyle(.secondary)
                Spacer()
            } else if calcolo {
                ProgressView("Cerco i file collegati…")
                Spacer()
            } else {
                Text("Verrà spostato nel Cestino (recuperabile con \"Rimetti al suo posto\"):")
                    .font(.callout)
                List {
                    ForEach(elementi) { e in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { scelti.contains(e.id) },
                                set: { v in if v { scelti.insert(e.id) } else { scelti.remove(e.id) } }
                            ))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                            .disabled(e.url == app.url)
                            Text(Formato.percorsoCorto(e.url.path)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Formato.byte(e.dimensione)).foregroundStyle(.secondary).monospacedDigit()
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([e.url])
                            } label: {
                                Image(systemName: "magnifyingglass.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Mostra nel Finder")
                        }
                    }
                }
                .listStyle(.inset)
                HStack {
                    Text("Totale: \(Formato.byte(totale))").font(.headline)
                    Spacer()
                    Button {
                        confermaRipristino = true
                    } label: {
                        Label("Ripristina app", systemImage: "arrow.counterclockwise")
                    }
                    .help("Cancella dati e impostazioni ma tiene l'app: utile quando un'app non funziona bene")
                    .disabled(dati.isEmpty)
                    Button {
                        conferma = true
                    } label: {
                        Label("Disinstalla", systemImage: "trash")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                }
                Text("Se l'app ha un suo programma di disinstallazione (Adobe, Microsoft, antivirus…), è meglio usare quello.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await carica() }
        .alert("Disinstallare \(app.nome)?", isPresented: $conferma) {
            Button("Disinstalla", role: .destructive) { Task { await esegui(tieniApp: false) } }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Se l'app è aperta verrà chiusa. Tutto finisce nel Cestino.")
        }
        .alert("Ripristinare \(app.nome)?", isPresented: $confermaRipristino) {
            Button("Ripristina", role: .destructive) { Task { await esegui(tieniApp: true) } }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("L'app resta installata ma perde dati e impostazioni, come appena installata. Tutto finisce nel Cestino.")
        }
    }

    private func carica() async {
        guard !app.diSistema else { calcolo = false; return }
        let a = app
        let lista = await Task.detached(priority: .userInitiated) { Disinstallatore.elementi(a) }.value
        elementi = lista
        scelti = Set(lista.map { $0.id })
        calcolo = false
    }

    private func esegui(tieniApp: Bool) async {
        calcolo = true
        let selezionati = elementi.filter { scelti.contains($0.id) }
        esito = await ma.disinstalla(app, elementi: selezionati, motore: m, tieniApp: tieniApp)
        calcolo = false
    }
}

// MARK: - Vista Avanzi

@MainActor
struct VistaAvanzi: View {
    @ObservedObject var ma: ModelloApp
    @State private var scelti: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.avanzi) {
                Button {
                    scelti = []
                    ma.cercaAvanzi()
                } label: {
                    Label(ma.avanziCercati ? "Cerca di nuovo" : "Cerca", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .tint(.brown)
                .disabled(ma.avanziInCorso)
            }
            if ma.avanziInCorso {
                Spacer()
                AnelloRotante(colore: .brown).frame(width: 90, height: 90)
                Text("Confronto la Libreria con le app installate…").foregroundStyle(.secondary).padding(.top, 14)
                Spacer()
            } else if ma.avanzi.isEmpty {
                VuotoCentrato(testo: ma.avanziCercati
                              ? "Nessun avanzo trovato: la Libreria è in ordine."
                              : "Cerco cartelle e impostazioni lasciate da app che non sono più installate.",
                              icona: "puzzlepiece")
            } else {
                Text("Controlla l'elenco prima di procedere: alcuni elementi possono appartenere a programmi installati fuori dalla cartella Applicazioni. Tutto va nel Cestino, quindi è recuperabile.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                ElencoSelezionabile(elementi: ma.avanzi, scelti: $scelti)
                BarraCestino(elementi: ma.avanzi, scelti: $scelti) { spostati in
                    ma.avanzi.removeAll { spostati.contains($0.id) }
                }
            }
        }
    }
}
