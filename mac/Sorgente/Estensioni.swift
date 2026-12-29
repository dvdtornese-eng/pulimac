// Estensioni.swift
// Estensioni dei browser (Safari, Chrome & simili, Firefox) e plug-in di sistema
// (pannelli preferenze, plug-in Internet, Quick Look, Spotlight, salvaschermo).

import SwiftUI
import AppKit

struct Estensione: Identifiable {
    let id: String
    let nome: String
    let dettaglio: String
    let url: URL?
    let rimovibile: Bool
}

struct GruppoEstensioni: Identifiable {
    let id: String
    let titolo: String
    let icona: String
    let nota: String?
    let elementi: [Estensione]
}

enum ScannerEstensioni {
    static var home: String { NSHomeDirectory() }

    static func safari() -> GruppoEstensioni? {
        var el: [Estensione] = []
        for tipo in ["com.apple.Safari.web-extension", "com.apple.Safari.extension", "com.apple.Safari.content-blocker"] {
            let out = Processi.esegui("/usr/bin/pluginkit", ["-mAvvv", "-p", tipo]).uscita
            var id: String?
            var nome: String?
            var percorso: String?
            func chiudi() {
                if let i = id {
                    let p = percorso.map { URL(fileURLWithPath: $0) }
                    var app = ""
                    if let pp = percorso, let r = pp.range(of: ".app/") {
                        app = URL(fileURLWithPath: String(pp[..<r.lowerBound]) + ".app").deletingPathExtension().lastPathComponent
                    }
                    el.append(Estensione(id: i + (percorso ?? ""), nome: nome ?? i,
                                         dettaglio: app.isEmpty ? i : "Fa parte dell'app \(app)", url: p, rimovibile: false))
                }
                id = nil
                nome = nil
                percorso = nil
            }
            for riga in out.split(separator: "\n") {
                let t = riga.trimmingCharacters(in: .whitespaces)
                if let r = t.range(of: " = ") {
                    let chiave = t[..<r.lowerBound]
                    let valore = String(t[r.upperBound...])
                    if chiave == "Path" { percorso = valore }
                    if chiave == "Display Name" { nome = valore }
                } else if !t.isEmpty {
                    chiudi()
                    var s = t
                    while let c = s.first, "+-!=?".contains(c) { s.removeFirst() }
                    s = s.trimmingCharacters(in: .whitespaces)
                    if let par = s.firstIndex(of: "(") { s = String(s[..<par]) }
                    id = s
                }
            }
            chiudi()
        }
        if el.isEmpty { return nil }
        return GruppoEstensioni(id: "safari", titolo: "Safari", icona: "safari",
                                nota: "Le estensioni di Safari fanno parte di un'app: si gestiscono in Safari › Impostazioni › Estensioni o disinstallando l'app.",
                                elementi: el)
    }

    static func nomeChromium(_ cartellaVersione: URL) -> String? {
        guard let d = try? Data(contentsOf: cartellaVersione.appendingPathComponent("manifest.json")),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let nome = j["name"] as? String else { return nil }
        if nome.hasPrefix("__MSG_"), nome.hasSuffix("__") {
            let chiave = String(nome.dropFirst(6).dropLast(2)).lowercased()
            let lingua = (j["default_locale"] as? String) ?? "en"
            for l in ["it", lingua, "en"] {
                let f = cartellaVersione.appendingPathComponent("_locales/\(l)/messages.json")
                guard let md = try? Data(contentsOf: f),
                      let mj = (try? JSONSerialization.jsonObject(with: md)) as? [String: Any] else { continue }
                for (k, v) in mj where k.lowercased() == chiave {
                    if let msg = (v as? [String: Any])?["message"] as? String { return msg }
                }
            }
        }
        return nome
    }

    static func chromium(_ nomeBrowser: String, base: String) -> GruppoEstensioni? {
        let fm = FileManager.default
        let radice = home + "/Library/Application Support/" + base
        guard let profili = try? fm.contentsOfDirectory(atPath: radice) else { return nil }
        var el: [Estensione] = []
        for profilo in profili where profilo == "Default" || profilo.hasPrefix("Profile ") {
            let ext = radice + "/" + profilo + "/Extensions"
            guard let ids = try? fm.contentsOfDirectory(atPath: ext) else { continue }
            for id in ids where id != "Temp" && !id.hasPrefix(".") {
                let cartella = URL(fileURLWithPath: ext + "/" + id)
                let versioni = ((try? fm.contentsOfDirectory(atPath: cartella.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
                guard let ultima = versioni.last, let nome = nomeChromium(cartella.appendingPathComponent(ultima)) else { continue }
                el.append(Estensione(id: cartella.path, nome: nome,
                                     dettaglio: "Profilo \(profilo == "Default" ? "principale" : profilo) · versione \(ultima)",
                                     url: cartella, rimovibile: true))
            }
        }
        if el.isEmpty { return nil }
        return GruppoEstensioni(id: base, titolo: nomeBrowser, icona: "globe",
                                nota: "Puoi rimuoverle anche dal browser (menu Estensioni). Chiudi il browser prima di rimuoverle da qui.",
                                elementi: el.sorted { $0.nome.localizedCaseInsensitiveCompare($1.nome) == .orderedAscending })
    }

    static func firefox() -> GruppoEstensioni? {
        let radice = home + "/Library/Application Support/Firefox/Profiles"
        guard let profili = try? FileManager.default.contentsOfDirectory(atPath: radice) else { return nil }
        var el: [Estensione] = []
        for p in profili {
            let f = URL(fileURLWithPath: radice + "/" + p + "/extensions.json")
            guard let d = try? Data(contentsOf: f),
                  let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let addons = j["addons"] as? [[String: Any]] else { continue }
            for a in addons where (a["location"] as? String) == "app-profile" {
                let id = (a["id"] as? String) ?? "?"
                let nome = ((a["defaultLocale"] as? [String: Any])?["name"] as? String) ?? id
                let percorso = a["path"] as? String
                let attiva = (a["active"] as? Bool) ?? false
                el.append(Estensione(id: p + id, nome: nome, dettaglio: attiva ? "Attiva" : "Disattivata",
                                     url: percorso.map { URL(fileURLWithPath: $0) }, rimovibile: percorso != nil))
            }
        }
        if el.isEmpty { return nil }
        return GruppoEstensioni(id: "firefox", titolo: "Firefox", icona: "flame",
                                nota: "Meglio rimuoverle da Firefox › Componenti aggiuntivi; da qui solo con Firefox chiuso.",
                                elementi: el)
    }

    static func plugin(_ titolo: String, icona: String, cartelle: [String]) -> GruppoEstensioni? {
        var el: [Estensione] = []
        for c in cartelle {
            guard let figli = try? FileManager.default.contentsOfDirectory(atPath: c) else { continue }
            for f in figli.sorted() where !f.hasPrefix(".") {
                let u = URL(fileURLWithPath: c + "/" + f)
                el.append(Estensione(id: u.path, nome: u.deletingPathExtension().lastPathComponent,
                                     dettaglio: Formato.percorsoCorto(c), url: u, rimovibile: true))
            }
        }
        return el.isEmpty ? nil : GruppoEstensioni(id: titolo, titolo: titolo, icona: icona, nota: nil, elementi: el)
    }

    static func tutte() -> [GruppoEstensioni] {
        let h = home
        return [
            safari(),
            chromium("Google Chrome", base: "Google/Chrome"),
            chromium("Microsoft Edge", base: "Microsoft Edge"),
            chromium("Brave", base: "BraveSoftware/Brave-Browser"),
            chromium("Arc", base: "Arc/User Data"),
            firefox(),
            plugin("Pannelli delle preferenze", icona: "gearshape.2", cartelle: [h + "/Library/PreferencePanes", "/Library/PreferencePanes"]),
            plugin("Plug-in Internet", icona: "network", cartelle: [h + "/Library/Internet Plug-Ins", "/Library/Internet Plug-Ins"]),
            plugin("Plug-in Quick Look", icona: "eye", cartelle: [h + "/Library/QuickLook", "/Library/QuickLook"]),
            plugin("Plug-in Spotlight", icona: "magnifyingglass", cartelle: [h + "/Library/Spotlight", "/Library/Spotlight"]),
            plugin("Salvaschermo", icona: "sparkles.tv", cartelle: [h + "/Library/Screen Savers"]),
        ].compactMap { $0 }
    }
}

@MainActor
final class ModelloEstensioni: ObservableObject {
    @Published var gruppi: [GruppoEstensioni] = []
    @Published var inCorso = false
    @Published var fatto = false
    @Published var messaggio: String?

    func cerca() async {
        inCorso = true
        gruppi = await Task.detached(priority: .userInitiated) { ScannerEstensioni.tutte() }.value
        inCorso = false
        fatto = true
    }

    func rimuovi(_ e: Estensione, motore: Motore) async {
        guard let u = e.url else { return }
        let r = await motore.spostaNelCestino([Elemento(url: u, dimensione: max(Pulitore.dimensione(u), 1))])
        messaggio = r.nonSpostati == 0 ? "\(e.nome) è nel Cestino." : "Non sono riuscito a rimuovere \(e.nome)."
        await cerca()
    }
}

@MainActor
struct VistaEstensioni: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var me: ModelloEstensioni
    @State private var daRimuovere: Estensione?

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.estensioni) {
                Button {
                    Task { await me.cerca() }
                } label: {
                    Label("Aggiorna", systemImage: "arrow.clockwise")
                }
                .disabled(me.inCorso)
            }
            if me.inCorso && !me.fatto {
                Spacer()
                AnelloRotante(colore: .indigo).frame(width: 90, height: 90)
                Spacer()
            } else if me.gruppi.isEmpty {
                VuotoCentrato(testo: me.fatto ? "Nessuna estensione o plug-in trovato." : "Carico…", icona: "puzzlepiece.extension")
            } else {
                List {
                    ForEach(me.gruppi) { g in
                        Section {
                            if let n = g.nota {
                                Text(n).font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(g.elementi) { e in
                                HStack(spacing: 10) {
                                    Image(systemName: g.icona).foregroundStyle(Sezione.estensioni.colore).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.nome).font(.headline)
                                        Text(e.dettaglio).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let u = e.url {
                                        Button {
                                            NSWorkspace.shared.activateFileViewerSelecting([u])
                                        } label: {
                                            Image(systemName: "magnifyingglass.circle")
                                        }
                                        .buttonStyle(.borderless)
                                        .help("Mostra nel Finder")
                                    }
                                    if e.rimovibile {
                                        Button("Rimuovi") { daRimuovere = e }
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        } header: {
                            Text(g.titolo)
                        }
                    }
                }
                .listStyle(.inset)
            }
            if let msg = me.messaggio {
                Divider()
                Label(msg, systemImage: "info.circle").foregroundStyle(.secondary).padding(12)
            }
        }
        .task { if !me.fatto { await me.cerca() } }
        .alert("Rimuovere \(daRimuovere?.nome ?? "")?",
               isPresented: Binding(get: { daRimuovere != nil }, set: { if !$0 { daRimuovere = nil } })) {
            Button("Sposta nel Cestino", role: .destructive) {
                if let e = daRimuovere { Task { await me.rimuovi(e, motore: m) } }
                daRimuovere = nil
            }
            Button("Annulla", role: .cancel) { daRimuovere = nil }
        } message: {
            Text("Finisce nel Cestino, quindi puoi recuperarla. Per i plug-in di sistema macOS può chiedere la password.")
        }
    }
}
