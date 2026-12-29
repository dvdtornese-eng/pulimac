// Protezione.swift
// Controllo sicurezza: impostazioni di protezione di macOS e analisi dei programmi
// che partono in background (firma digitale, posizione, nomi di adware noti).
// Non è un antivirus: macOS ha già XProtect integrato. Questo modulo ti mostra
// cosa gira sul tuo Mac e ti segnala ciò che merita un'occhiata.

import SwiftUI
import AppKit
import Security

// MARK: - Modelli

enum Livello { case ok, avviso, info }

struct Controllo: Identifiable {
    let id: String
    let titolo: String
    let livello: Livello
    let dettaglio: String
    var impostazioni: String? = nil   // indirizzo della pagina di Impostazioni di Sistema
}

enum Dominio: String {
    case utente = "Solo per il tuo utente"
    case tutti = "Per tutti gli utenti"
    case sistema = "Servizi di sistema (di altre aziende)"
}

struct ElementoAvvio: Identifiable, Hashable {
    let url: URL
    let label: String
    let eseguibile: String?
    let dominio: Dominio
    let nome: String
    let esiste: Bool
    let firmaValida: Bool
    let firmatario: String?
    let motivi: [String]
    let adware: Bool
    var disattivato: Bool
    var id: String { url.path }
    var sospetto: Bool { adware || !motivi.isEmpty }
}

// MARK: - Firma digitale

enum FirmaCodice {
    static func verifica(_ percorso: String) -> (valida: Bool, chi: String?) {
        var codice: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: percorso) as CFURL, SecCSFlags(rawValue: 0), &codice) == errSecSuccess,
              let c = codice else { return (false, nil) }
        // 4 = kSecCSDoNotValidateResources: controllo veloce, senza rileggere tutte le risorse
        let valida = SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: 4), nil) == errSecSuccess
        var info: CFDictionary?
        // 2 = kSecCSSigningInformation
        _ = SecCodeCopySigningInformation(c, SecCSFlags(rawValue: 2), &info)
        var chi: String?
        if let d = info as? [String: Any] {
            if let certificati = d[kSecCodeInfoCertificates as String] as? [SecCertificate], let primo = certificati.first {
                chi = SecCertificateCopySubjectSummary(primo) as String?
            }
            if chi == nil, let team = d[kSecCodeInfoTeamIdentifier as String] as? String {
                chi = "Team \(team)"
            }
        }
        return (valida, chi)
    }
}

// MARK: - Programmi in background

enum ScannerAvvio {
    /// Nomi associati a famiglie di adware e "ottimizzatori" indesiderati noti.
    static let nomiAdware = ["genieo", "vsearch", "pirrit", "bundlore", "shlayer", "adload", "mughthesec",
                             "spigot", "conduit", "installmac", "advancedmaccleaner", "macautofixer",
                             "mac auto fixer", "searchbaron", "searchmine", "searchpulse", "chumsearch",
                             "safefinder", "mycouponsmart", "crossrider", "operatormac", "weknow",
                             "pcvark", "macsafety", "smartsearch", "topsearch", "searchmarquis",
                             "mackeeper", "zeoticus", "silverspar", "xcsset", "loudminer"]
    static let interpreti = ["/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/python", "/usr/bin/python3",
                             "/usr/bin/osascript", "/usr/bin/perl", "/usr/bin/ruby", "/usr/bin/env", "/usr/local/bin/node",
                             "/opt/homebrew/bin/node"]

    static func disattivati(_ dominio: String) -> Set<String> {
        let out = Processi.esegui("/bin/launchctl", ["print-disabled", dominio]).uscita
        var r = Set<String>()
        for riga in out.split(separator: "\n") {
            let t = riga.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("\""), let fine = t.dropFirst().firstIndex(of: "\"") else { continue }
            let label = String(t[t.index(after: t.startIndex)..<fine])
            if t.hasSuffix("disabled") || t.hasSuffix("true") { r.insert(label) }
        }
        return r
    }

    static func elenco() -> [ElementoAvvio] {
        let uid = getuid()
        let disGui = disattivati("gui/\(uid)")
        let disSistema = disattivati("system")
        let cartelle: [(String, Dominio)] = [
            (NSHomeDirectory() + "/Library/LaunchAgents", .utente),
            ("/Library/LaunchAgents", .tutti),
            ("/Library/LaunchDaemons", .sistema),
        ]
        var firme: [String: (Bool, String?)] = [:]
        var r: [ElementoAvvio] = []
        for (cartella, dominio) in cartelle {
            guard let file = try? FileManager.default.contentsOfDirectory(atPath: cartella) else { continue }
            for f in file.sorted() where f.hasSuffix(".plist") {
                let url = URL(fileURLWithPath: cartella).appendingPathComponent(f)
                guard let info = Diagnosi.leggiPlistAvvio(url) else { continue }
                if info.label.hasPrefix("com.apple.") { continue }
                var eseguibile = info.eseguibile
                // Se è un interprete (bash, python…), il "vero" programma è il primo argomento-file.
                var script: String?
                if let e = eseguibile, interpreti.contains(e) {
                    script = info.argomenti.dropFirst().first { $0.hasPrefix("/") }
                }
                if let e = eseguibile, !e.hasPrefix("/") { eseguibile = nil }   // comando cercato nel PATH
                let daControllare = script ?? eseguibile
                let esiste = daControllare.map { FileManager.default.fileExists(atPath: $0) } ?? true
                var valida = true
                var chi: String?
                if let p = eseguibile, esiste, script == nil {
                    if let c = firme[p] {
                        valida = c.0
                        chi = c.1
                    } else {
                        let v = FirmaCodice.verifica(p)
                        firme[p] = (v.valida, v.chi)
                        valida = v.valida
                        chi = v.chi
                    }
                }
                var motivi: [String] = []
                if !esiste { motivi.append("Il programma che dovrebbe avviare non esiste più") }
                if esiste && eseguibile != nil && script == nil && !valida { motivi.append("Programma non firmato o con firma non valida") }
                if script != nil { motivi.append("Avvia uno script") }
                let percorso = (daControllare ?? "").lowercased()
                if percorso.hasPrefix("/tmp/") || percorso.hasPrefix("/private/tmp/") || percorso.hasPrefix("/users/shared/")
                    || percorso.contains("/.") {
                    motivi.append("Si trova in una posizione insolita o nascosta")
                }
                let testo = (info.label + " " + percorso).lowercased()
                let adware = nomiAdware.contains { testo.contains($0) }
                if adware { motivi.insert("Nome associato ad adware noti", at: 0) }
                let disattivato = dominio == .sistema ? disSistema.contains(info.label) : disGui.contains(info.label)
                r.append(ElementoAvvio(url: url, label: info.label, eseguibile: daControllare, dominio: dominio,
                                       nome: nomeLeggibile(label: info.label, percorso: daControllare),
                                       esiste: esiste, firmaValida: valida, firmatario: chi,
                                       motivi: motivi, adware: adware, disattivato: disattivato))
            }
        }
        return r
    }

    /// "/Applications/Zoom.app/Contents/..." -> "Zoom"; altrimenti l'etichetta.
    static func nomeLeggibile(label: String, percorso: String?) -> String {
        if let p = percorso, let r = p.range(of: ".app/") {
            let primaApp = p[..<r.lowerBound]
            if let barra = primaApp.lastIndex(of: "/") {
                return String(primaApp[primaApp.index(after: barra)...])
            }
        }
        return label
    }
}

// MARK: - Controlli delle impostazioni

enum Controlli {
    static func plist(_ percorso: String) -> [String: Any] {
        (NSDictionary(contentsOfFile: percorso) as? [String: Any]) ?? [:]
    }

    static func esegui() -> [Controllo] {
        var r: [Controllo] = []
        let sicurezza = "x-apple.systempreferences:com.apple.preference.security"

        let gk = Processi.esegui("/usr/sbin/spctl", ["--status"]).uscita
        r.append(gk.contains("assessments enabled")
                 ? Controllo(id: "gatekeeper", titolo: "Gatekeeper", livello: .ok, dettaglio: "Attivo: si aprono solo app verificate da Apple.")
                 : Controllo(id: "gatekeeper", titolo: "Gatekeeper", livello: .avviso,
                             dettaglio: "Disattivato: qualunque app può essere aperta senza controlli.", impostazioni: sicurezza))

        let sip = Processi.esegui("/usr/bin/csrutil", ["status"]).uscita
        if sip.contains("enabled") || sip.contains("disabled") {
            r.append(sip.contains("status: enabled")
                     ? Controllo(id: "sip", titolo: "Protezione dell'integrità di sistema (SIP)", livello: .ok, dettaglio: "Attiva: i file di sistema non possono essere modificati.")
                     : Controllo(id: "sip", titolo: "Protezione dell'integrità di sistema (SIP)", livello: .avviso,
                                 dettaglio: "Disattivata o parziale. Si riattiva dalla modalità di recupero con: csrutil enable"))
        }

        let fv = Processi.esegui("/usr/bin/fdesetup", ["status"]).uscita
        if fv.contains("FileVault is On") {
            r.append(Controllo(id: "filevault", titolo: "FileVault", livello: .ok, dettaglio: "Attivo: il disco è cifrato."))
        } else if fv.contains("FileVault is Off") {
            r.append(Controllo(id: "filevault", titolo: "FileVault", livello: .avviso,
                               dettaglio: "Disattivato: se perdi il Mac, i dati sono leggibili da chiunque.",
                               impostazioni: "x-apple.systempreferences:com.apple.preference.security?FDE"))
        } else if !fv.isEmpty {
            r.append(Controllo(id: "filevault", titolo: "FileVault", livello: .info, dettaglio: fv.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        let fw = Processi.esegui("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]).uscita.lowercased()
        if fw.contains("enabled") {
            r.append(Controllo(id: "firewall", titolo: "Firewall", livello: .ok, dettaglio: "Attivo: blocca le connessioni in entrata non autorizzate."))
        } else if fw.contains("disabled") {
            r.append(Controllo(id: "firewall", titolo: "Firewall", livello: .avviso,
                               dettaglio: "Disattivato. Consigliato soprattutto su reti pubbliche (hotel, treni, bar).",
                               impostazioni: "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall"))
        }

        let su = plist("/Library/Preferences/com.apple.SoftwareUpdate.plist")
        let controlloAuto = (su["AutomaticCheckEnabled"] as? Bool) ?? true
        let risposte = (su["CriticalUpdateInstall"] as? Bool) ?? true
        let dati = (su["ConfigDataInstall"] as? Bool) ?? true
        if controlloAuto && risposte && dati {
            r.append(Controllo(id: "aggiornamenti", titolo: "Aggiornamenti di sicurezza automatici", livello: .ok,
                               dettaglio: "Il Mac controlla e installa da solo le correzioni di sicurezza."))
        } else {
            r.append(Controllo(id: "aggiornamenti", titolo: "Aggiornamenti di sicurezza automatici", livello: .avviso,
                               dettaglio: "Alcuni aggiornamenti di sicurezza (risposte rapide o file di sistema) non si installano da soli.",
                               impostazioni: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"))
        }

        let login = plist("/Library/Preferences/com.apple.loginwindow.plist")
        if let utente = login["autoLoginUser"] as? String, !utente.isEmpty {
            r.append(Controllo(id: "autologin", titolo: "Accesso automatico", livello: .avviso,
                               dettaglio: "Il Mac si apre senza password sull'utente \"\(utente)\".",
                               impostazioni: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension"))
        } else {
            r.append(Controllo(id: "autologin", titolo: "Accesso automatico", livello: .ok, dettaglio: "Disattivato: all'avvio serve la password."))
        }
        if (login["GuestEnabled"] as? Bool) == true {
            r.append(Controllo(id: "ospite", titolo: "Utente ospite", livello: .info,
                               dettaglio: "L'utente ospite è attivo. Se non lo usi, puoi disattivarlo.",
                               impostazioni: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension"))
        }

        let rete = Processi.esegui("/usr/sbin/netstat", ["-an", "-p", "tcp"]).uscita
        var servizi: [String] = []
        for riga in rete.split(separator: "\n") where riga.contains("LISTEN") {
            let campi = riga.split(separator: " ", omittingEmptySubsequences: true)
            guard campi.count > 3 else { continue }
            let locale = String(campi[3])
            if locale.hasSuffix(".22") && !servizi.contains("Login remoto (SSH)") { servizi.append("Login remoto (SSH)") }
            if locale.hasSuffix(".5900") && !servizi.contains("Condivisione schermo") { servizi.append("Condivisione schermo") }
            if locale.hasSuffix(".445") && !servizi.contains("Condivisione file (SMB)") { servizi.append("Condivisione file (SMB)") }
        }
        if servizi.isEmpty {
            r.append(Controllo(id: "condivisioni", titolo: "Condivisioni di rete", livello: .ok, dettaglio: "Nessun servizio di accesso remoto in ascolto."))
        } else {
            r.append(Controllo(id: "condivisioni", titolo: "Condivisioni di rete", livello: .info,
                               dettaglio: "Attivi: \(servizi.joined(separator: ", ")). Va bene se li usi, altrimenti spegnili.",
                               impostazioni: "x-apple.systempreferences:com.apple.Sharing-Settings.extension"))
        }

        let profili = Processi.esegui("/usr/bin/profiles", ["list"]).uscita
        if profili.contains("profileIdentifier") {
            r.append(Controllo(id: "profili", titolo: "Profili di configurazione", livello: .info,
                               dettaglio: "Sono installati profili di configurazione. È normale sui Mac aziendali; altrimenti controlla di riconoscerli.",
                               impostazioni: "x-apple.systempreferences:com.apple.Profiles-Settings.extension"))
        }

        let xp = plist("/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist")
        if let v = xp["CFBundleShortVersionString"] as? String {
            r.append(Controllo(id: "xprotect", titolo: "XProtect (antimalware di Apple)", livello: .info,
                               dettaglio: "Definizioni versione \(v). Si aggiornano da sole se gli aggiornamenti automatici sono attivi."))
        }
        return r
    }
}

// MARK: - Modello

@MainActor
final class ModelloProtezione: ObservableObject {
    @Published var controlli: [Controllo] = []
    @Published var elementi: [ElementoAvvio] = []
    @Published var inCorso = false
    @Published var fatto = false
    @Published var messaggio: String?

    var numeroAvvisi: Int {
        controlli.filter { $0.livello == .avviso }.count + elementi.filter { $0.adware || (!$0.firmaValida && $0.esiste && !$0.disattivato) }.count
    }

    func analizza() async {
        guard !inCorso else { return }
        inCorso = true
        let (c, e) = await Task.detached(priority: .userInitiated) { (Controlli.esegui(), ScannerAvvio.elenco()) }.value
        controlli = c
        elementi = e
        inCorso = false
        fatto = true
    }

    func ricaricaElementi() async {
        elementi = await Task.detached(priority: .userInitiated) { ScannerAvvio.elenco() }.value
    }

    /// Attiva o disattiva un elemento di avvio.
    func imposta(_ e: ElementoAvvio, attivo: Bool) async {
        guard Amministratore.etichettaValida(e.label) else {
            messaggio = "Etichetta non valida: operazione annullata."
            return
        }
        let uid = getuid()
        let percorso = e.url.path
        let label = e.label
        let esito: Bool
        if e.dominio == .sistema {
            let comando = attivo
                ? "launchctl enable system/\(label); launchctl bootstrap system '\(percorso)'"
                : "launchctl disable system/\(label); launchctl bootout system/\(label)"
            esito = await Task.detached { Amministratore.esegui(comando).ok }.value
        } else {
            esito = await Task.detached { () -> Bool in
                if attivo {
                    let a = Processi.esegui("/bin/launchctl", ["enable", "gui/\(uid)/\(label)"])
                    _ = Processi.esegui("/bin/launchctl", ["bootstrap", "gui/\(uid)", percorso])
                    return a.stato == 0
                } else {
                    let a = Processi.esegui("/bin/launchctl", ["disable", "gui/\(uid)/\(label)"])
                    _ = Processi.esegui("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"])
                    return a.stato == 0
                }
            }.value
        }
        Registro.scrivi("\(attivo ? "ATTIVATO" : "DISATTIVATO") avvio \(label): \(esito ? "ok" : "non riuscito")")
        messaggio = esito ? "\(e.nome): \(attivo ? "attivato" : "disattivato")." : "Non sono riuscito a modificare \(e.nome)."
        await ricaricaElementi()
    }

    /// Disattiva e sposta nel Cestino il file di avvio.
    func rimuovi(_ e: ElementoAvvio, motore: Motore) async {
        if !e.disattivato { await imposta(e, attivo: false) }
        let r = await motore.spostaNelCestino([Elemento(url: e.url, dimensione: max(Pulitore.dimensione(e.url), 1))])
        messaggio = r.nonSpostati == 0 ? "\(e.nome): rimosso (è nel Cestino)." : "Non sono riuscito a rimuovere \(e.nome)."
        await ricaricaElementi()
    }
}

// MARK: - Vista Controllo sicurezza

@MainActor
struct VistaSicurezza: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var p: ModelloProtezione

    private var sospetti: [ElementoAvvio] { p.elementi.filter { $0.sospetto } }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.sicurezza) {
                Button {
                    Task { await p.analizza() }
                } label: {
                    Label(p.fatto ? "Controlla di nuovo" : "Controlla", systemImage: "checkmark.shield")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(p.inCorso)
            }
            if p.inCorso {
                Spacer()
                AnelloRotante(colore: .green).frame(width: 90, height: 90)
                Text("Controllo impostazioni e programmi in background…").foregroundStyle(.secondary).padding(.top, 14)
                Spacer()
            } else if !p.fatto {
                Spacer()
                VStack(spacing: 14) {
                    IconaSezione(sezione: .sicurezza, lato: 96)
                    Text("Controllo di sola lettura delle protezioni di macOS e dei programmi che partono da soli.")
                        .foregroundStyle(.secondary)
                    Text("Non sostituisce un antivirus: macOS ha già XProtect integrato.")
                        .font(.callout).foregroundStyle(.tertiary)
                }
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Riepilogo(avvisi: p.numeroAvvisi)
                        GroupBox {
                            VStack(spacing: 0) {
                                ForEach(p.controlli) { c in
                                    RigaControllo(c: c)
                                    Divider()
                                }
                            }
                        } label: {
                            Label("Impostazioni di sicurezza", systemImage: "lock.shield")
                        }
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                if sospetti.isEmpty {
                                    Label("Nessun programma in background sospetto tra \(p.elementi.count) controllati.", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else {
                                    Text("Questi elementi meritano un'occhiata. Non è detto che siano dannosi: se li riconosci, va bene così.")
                                        .font(.callout).foregroundStyle(.secondary)
                                    ForEach(sospetti) { e in
                                        RigaAvvio(e: e, p: p)
                                        Divider()
                                    }
                                }
                                Button("Vedi tutti i programmi in background") { m.sezione = .avvio }
                                    .buttonStyle(.link)
                            }
                            .padding(6)
                        } label: {
                            Label("Programmi in background", systemImage: "gearshape.2")
                        }
                        if let msg = p.messaggio {
                            Text(msg).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
        .task { if !p.fatto && !p.inCorso { await p.analizza() } }
    }
}

@MainActor
private struct Riepilogo: View {
    let avvisi: Int

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: avvisi == 0 ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 42))
                .foregroundStyle(avvisi == 0 ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(avvisi == 0 ? "Il tuo Mac è ben protetto" : (avvisi == 1 ? "C'è 1 cosa da controllare" : "Ci sono \(avvisi) cose da controllare"))
                    .font(.title2.bold())
                Text("Controllo eseguito ora. Le voci in arancione hanno un pulsante per sistemarle.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

@MainActor
private struct RigaControllo: View {
    @EnvironmentObject var m: Motore
    let c: Controllo

    private var icona: String {
        switch c.livello {
        case .ok: return "checkmark.circle.fill"
        case .avviso: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
    private var colore: Color {
        switch c.livello {
        case .ok: return .green
        case .avviso: return .orange
        case .info: return .blue
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icona).foregroundStyle(colore).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.titolo).font(.headline)
                Text(c.dettaglio).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let i = c.impostazioni, c.livello != .ok {
                Button("Apri impostazioni") { m.apriImpostazioni(i) }
            }
        }
        .padding(.vertical, 8)
    }
}

/// Riga di un programma in background (usata anche in "Avvio e background").
@MainActor
struct RigaAvvio: View {
    @EnvironmentObject var m: Motore
    let e: ElementoAvvio
    @ObservedObject var p: ModelloProtezione
    @State private var confermaRimozione = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: Binding(
                get: { !e.disattivato },
                set: { v in Task { await p.imposta(e, attivo: v) } }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .help(e.dominio == .sistema ? "Richiede la password di amministratore" : "Attiva o disattiva l'avvio automatico")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(e.nome).font(.headline)
                    if e.adware { Distintivo(testo: "Adware noto", colore: .red) }
                    if !e.esiste { Distintivo(testo: "Rotto", colore: .gray) }
                    else if !e.firmaValida && e.eseguibile != nil { Distintivo(testo: "Non firmato", colore: .orange) }
                    if e.disattivato { Distintivo(testo: "Disattivato", colore: .secondary) }
                }
                Text(e.label).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                if let f = e.firmatario {
                    Text("Firmato da: \(f)").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(e.motivi, id: \.self) { motivo in
                    Label(motivo, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([e.url])
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help("Mostra il file di avvio nel Finder")
            Button {
                confermaRimozione = true
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Disattiva e sposta nel Cestino")
        }
        .padding(.vertical, 6)
        .alert("Rimuovere \(e.nome) dall'avvio automatico?", isPresented: $confermaRimozione) {
            Button("Rimuovi", role: .destructive) { Task { await p.rimuovi(e, motore: m) } }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Il file di avvio viene disattivato e spostato nel Cestino. Il programma resta installato ma non partirà più da solo.")
        }
    }
}
