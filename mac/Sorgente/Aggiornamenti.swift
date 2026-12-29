// Aggiornamenti.swift
// Controlla gli aggiornamenti: app che usano il sistema Sparkle (la maggior parte
// delle app scaricate dai siti), app dell'App Store, macOS e Homebrew.

import SwiftUI
import AppKit

struct AggiornamentoApp: Identifiable {
    let app: AppInstallata
    let installata: String
    let disponibile: String
    var id: String { app.id }
}

/// Legge il "feed" Sparkle di un'app e raccoglie le versioni pubblicate.
final class LettoreAppcast: NSObject, XMLParserDelegate {
    var versioni: [(breve: String?, build: String?)] = []
    private var inItem = false
    private var breve: String?
    private var build: String?
    private var canale = false
    private var testo = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        testo = ""
        if elementName == "item" {
            inItem = true
            breve = nil
            build = nil
            canale = false
        }
        if inItem && elementName == "enclosure" {
            if let s = attributeDict["sparkle:shortVersionString"] { breve = s }
            if let v = attributeDict["sparkle:version"] { build = v }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        testo += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let t = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        if inItem {
            switch elementName {
            case "sparkle:shortVersionString": breve = t
            case "sparkle:version": build = t
            case "sparkle:channel": canale = true
            case "item":
                inItem = false
                if !canale && (breve != nil || build != nil) { versioni.append((breve, build)) }
            default: break
            }
        }
        testo = ""
    }
}

enum Sparkle {
    static func piuNuova(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }

    static func verifica(_ a: AppInstallata, feed: URL, breve: String?, build: String?) async -> AggiornamentoApp? {
        var richiesta = URLRequest(url: feed, timeoutInterval: 15)
        richiesta.setValue("PuliMac/2.0 Sparkle", forHTTPHeaderField: "User-Agent")
        guard let risposta = try? await URLSession.shared.data(for: richiesta) else { return nil }
        let lettore = LettoreAppcast()
        let parser = XMLParser(data: risposta.0)
        parser.delegate = lettore
        parser.parse()
        var migliore: (breve: String?, build: String?)?
        for v in lettore.versioni {
            guard let m = migliore else { migliore = v; continue }
            if let vb = v.build, let mb = m.build, piuNuova(vb, mb) { migliore = v }
            else if v.build == nil, let vs = v.breve, let ms = m.breve, piuNuova(vs, ms) { migliore = v }
        }
        guard let m = migliore else { return nil }
        var nuova = false
        if let ms = m.breve, let ib = breve {
            nuova = piuNuova(ms, ib)
        } else if let mb = m.build, let iv = build {
            nuova = piuNuova(mb, iv)
        }
        guard nuova else { return nil }
        return AggiornamentoApp(app: a, installata: breve ?? build ?? "?", disponibile: m.breve ?? m.build ?? "?")
    }
}

@MainActor
final class ModelloAggiornamenti: ObservableObject {
    @Published var app: [AggiornamentoApp] = []
    @Published var appStore: [AppInstallata] = []
    @Published var controllate = 0
    @Published var inCorso = false
    @Published var fatto = false

    @Published var macOS: [String] = []
    @Published var macOSInCorso = false
    @Published var macOSFatto = false

    @Published var brew: [String] = []
    @Published var brewInCorso = false
    @Published var brewFatto = false
    @Published var brewEsito: String?

    func controllaApp(_ elenco: [AppInstallata]) async {
        guard !inCorso else { return }
        inCorso = true
        var candidati: [(AppInstallata, URL, String?, String?)] = []
        var store: [AppInstallata] = []
        for a in elenco where !a.diSistema {
            if FileManager.default.fileExists(atPath: a.url.appendingPathComponent("Contents/_MASReceipt/receipt").path) {
                store.append(a)
                continue
            }
            guard let info = Bundle(url: a.url)?.infoDictionary,
                  let feed = info["SUFeedURL"] as? String, let url = URL(string: feed), url.scheme == "https" else { continue }
            candidati.append((a, url, info["CFBundleShortVersionString"] as? String, info["CFBundleVersion"] as? String))
        }
        controllate = candidati.count
        appStore = store
        let trovati = await withTaskGroup(of: AggiornamentoApp?.self) { gruppo -> [AggiornamentoApp] in
            for (a, feed, breve, build) in candidati {
                gruppo.addTask { await Sparkle.verifica(a, feed: feed, breve: breve, build: build) }
            }
            var r: [AggiornamentoApp] = []
            for await x in gruppo {
                if let x = x { r.append(x) }
            }
            return r
        }
        app = trovati.sorted { $0.app.nome.localizedCaseInsensitiveCompare($1.app.nome) == .orderedAscending }
        inCorso = false
        fatto = true
    }

    func controllaMacOS() async {
        macOSInCorso = true
        let out = await Task.detached(priority: .utility) { Processi.esegui("/usr/sbin/softwareupdate", ["-l"]).uscita }.value
        var r: [String] = []
        for riga in out.split(separator: "\n") {
            let t = riga.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("Title:") {
                let parti = t.dropFirst(6).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                r.append(parti.prefix(2).joined(separator: " · "))
            }
        }
        macOS = r
        macOSInCorso = false
        macOSFatto = true
    }

    func controllaBrew() async {
        guard let b = Homebrew.percorso else {
            brewFatto = true
            return
        }
        brewInCorso = true
        let out = await Task.detached(priority: .utility) { Processi.esegui(b, ["outdated", "--verbose"]).uscita }.value
        brew = out.split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("Warning") && !$0.hasPrefix("==>") }
        brewInCorso = false
        brewFatto = true
    }

    func aggiornaBrew() async {
        guard let b = Homebrew.percorso else { return }
        brewInCorso = true
        brewEsito = "Aggiornamento in corso: può richiedere diversi minuti…"
        let r = await Task.detached(priority: .utility) { Processi.esegui(b, ["upgrade"]) }.value
        Registro.scrivi("HOMEBREW upgrade: stato \(r.stato)")
        brewEsito = r.stato == 0 ? "Pacchetti Homebrew aggiornati." : "Aggiornamento terminato con qualche errore: controlla nel Terminale con \"brew upgrade\"."
        brewInCorso = false
        await controllaBrew()
    }
}

@MainActor
struct VistaAggiornamenti: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var ag: ModelloAggiornamenti
    @ObservedObject var ma: ModelloApp

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.aggiornamenti) {
                Button {
                    Task { await controllaTutto() }
                } label: {
                    Label(ag.fatto ? "Controlla di nuovo" : "Controlla", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .disabled(ag.inCorso)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            if ag.inCorso {
                                HStack { ProgressView().controlSize(.small); Text("Controllo \(ag.controllate) app…").foregroundStyle(.secondary) }
                            } else if !ag.fatto {
                                Text("Premi Controlla per cercare le nuove versioni.").foregroundStyle(.secondary)
                            } else if ag.app.isEmpty {
                                Label("Tutte le \(ag.controllate) app controllate sono aggiornate.", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                            ForEach(ag.app) { u in
                                HStack(spacing: 10) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.app.url.path)).resizable().frame(width: 28, height: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(u.app.nome).font(.headline)
                                        Text("\(u.installata) → \(u.disponibile)").font(.callout).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Apri per aggiornare") { NSWorkspace.shared.open(u.app.url) }
                                }
                                Divider()
                            }
                            Text("Le app si aggiornano da sole quando le apri (di solito dal menu dell'app › Controlla aggiornamenti).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("App scaricate dai siti", systemImage: "app.badge")
                    }

                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(ag.appStore.isEmpty ? "Nessuna app dell'App Store trovata." : "\(ag.appStore.count) app installate dall'App Store: gli aggiornamenti si trovano lì.")
                                .foregroundStyle(.secondary)
                            Button("Apri gli aggiornamenti dell'App Store") {
                                m.apriImpostazioni("macappstore://showUpdatesPage")
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("App Store", systemImage: "bag")
                    }

                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            if ag.macOSInCorso {
                                HStack { ProgressView().controlSize(.small); Text("Chiedo ad Apple… (può richiedere un minuto)").foregroundStyle(.secondary) }
                            } else if ag.macOSFatto {
                                if ag.macOS.isEmpty {
                                    Label("macOS è aggiornato.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                }
                                ForEach(ag.macOS, id: \.self) { t in
                                    Label(t, systemImage: "arrow.down.circle").font(.headline)
                                }
                            }
                            HStack {
                                Button("Controlla macOS") { Task { await ag.controllaMacOS() } }
                                    .disabled(ag.macOSInCorso)
                                Button("Apri Aggiornamento Software") {
                                    m.apriImpostazioni("x-apple.systempreferences:com.apple.Software-Update-Settings.extension")
                                }
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("macOS", systemImage: "desktopcomputer")
                    }

                    if Homebrew.percorso != nil {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                if ag.brewInCorso {
                                    HStack { ProgressView().controlSize(.small); Text(ag.brewEsito ?? "Controllo i pacchetti…").foregroundStyle(.secondary) }
                                } else if ag.brewFatto {
                                    if ag.brew.isEmpty {
                                        Label("Tutti i pacchetti sono aggiornati.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                    }
                                    ForEach(ag.brew, id: \.self) { t in
                                        Text(t).font(.system(.callout, design: .monospaced))
                                    }
                                    if let e = ag.brewEsito { Text(e).font(.callout).foregroundStyle(.secondary) }
                                }
                                HStack {
                                    Button("Controlla Homebrew") { Task { await ag.controllaBrew() } }
                                    Button("Aggiorna tutto") { Task { await ag.aggiornaBrew() } }
                                        .disabled(ag.brew.isEmpty || ag.brewInCorso)
                                }
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            Label("Homebrew", systemImage: "mug")
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }

    private func controllaTutto() async {
        if ma.app.isEmpty {
            ma.carica()
            while ma.app.isEmpty && ma.caricamento {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        await ag.controllaApp(ma.app)
        if Homebrew.percorso != nil && !ag.brewFatto { await ag.controllaBrew() }
    }
}
