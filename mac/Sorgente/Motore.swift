// Motore.swift
// Lo "stato" principale dell'app: sezione aperta, disco, regole, pulizia,
// file grandi, download, Cestino e Scansione intelligente.
// Ogni altro modulo ha il suo modello (es. ModelloPrivacy in Privacy.swift),
// creato qui sotto così i risultati restano anche cambiando sezione.

import SwiftUI
import AppKit

@MainActor
final class Motore: ObservableObject {
    // Navigazione
    @Published var sezione: Sezione? = .scansione

    // Moduli
    let monitor: ModelloMonitor
    let protezione: ModelloProtezione
    let manutenzione: ModelloManutenzione
    let privacy: ModelloPrivacy
    let applicazioni: ModelloApp
    let aggiornamenti: ModelloAggiornamenti
    let estensioni: ModelloEstensioni
    let spazio: ModelloSpazio
    let duplicati: ModelloDuplicati

    // Disco e totali della sessione
    @Published var discoTotale: Int64 = 0
    @Published var discoLibero: Int64 = 0
    @Published var liberatiSessione: Int64 = 0
    @Published var nelCestinoSessione: Int64 = 0

    // Regole (regole.json)
    @Published var regole: [Regola] = []
    @Published var erroreRegole: String?

    // Pulizia di sistema
    @Published var risultati: [RisultatoCategoria] = []
    @Published var selezionate: Set<String> = []
    @Published var analisiInCorso = false
    @Published var analisiFatta = false
    @Published var puliziaInCorso = false
    @Published var stato = ""
    @Published var esitoPulizia: String?

    // Scansione intelligente
    @Published var scansioneInCorso = false
    @Published var scansioneFatta = false
    @Published var faseScansione = ""
    @Published var esitoScansione: String?

    // File grandi
    @Published var fileGrandi: [Elemento] = []
    @Published var fileGrandiCercati = false
    @Published var scansioneGrandiInCorso = false
    @Published var contatoreScansione = 0
    private var taskGrandi: Task<[Elemento], Never>?
    private var generazioneGrandi = 0

    // Download vecchi
    @Published var downloadVecchi: [Elemento] = []
    @Published var downloadCercati = false
    @Published var scansioneDownloadInCorso = false
    @Published var erroreDownload: String?

    // Cestino
    @Published var cestinoDescrizione = ""
    @Published var cestinoByte: Int64?

    init() {
        monitor = ModelloMonitor()
        protezione = ModelloProtezione()
        manutenzione = ModelloManutenzione()
        privacy = ModelloPrivacy()
        applicazioni = ModelloApp()
        aggiornamenti = ModelloAggiornamenti()
        estensioni = ModelloEstensioni()
        spazio = ModelloSpazio()
        duplicati = ModelloDuplicati()
        aggiornaDisco()
        caricaRegole()
        Registro.scrivi("AVVIO PuliMac")
    }

    // MARK: Disco

    func aggiornaDisco() {
        let chiavi: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                           .volumeAvailableCapacityKey]
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: chiavi) {
            discoTotale = Int64(v.volumeTotalCapacity ?? 0)
            discoLibero = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
        }
    }

    var frazioneDisco: Double {
        discoTotale > 0 ? Double(max(0, discoTotale - discoLibero)) / Double(discoTotale) : 0
    }

    // MARK: Regole

    func caricaRegole() {
        let r = Regole.carica()
        regole = r.regole
        erroreRegole = r.errore
        selezionate = Set(regole.filter { $0.attiva ?? true }.map { $0.id })
        risultati = []
        analisiFatta = false
    }

    func apriRegole() {
        if !FileManager.default.fileExists(atPath: Regole.file.path) { Regole.scriviPredefinite() }
        NSWorkspace.shared.open(Regole.file)
    }

    func mostraRegoleNelFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Regole.file])
    }

    func ripristinaRegole() {
        Regole.scriviPredefinite()
        caricaRegole()
    }

    var cartellaSorgente: URL? {
        let f = Regole.cartella.appendingPathComponent("sorgente.txt")
        guard let t = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        let p = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.fileExists(atPath: p) ? URL(fileURLWithPath: p) : nil
    }

    // MARK: Pulizia di sistema

    func analizza() {
        Task { await analizzaAsync() }
    }

    func analizzaAsync() async {
        guard !analisiInCorso, !puliziaInCorso else { return }
        analisiInCorso = true
        esitoPulizia = nil
        var nuovi: [RisultatoCategoria] = []
        for r in regole {
            stato = r.nome
            let ris = await Task.detached(priority: .userInitiated) { Pulitore.analizza(regola: r) }.value
            if ris.totale > 0 { nuovi.append(ris) }
        }
        risultati = nuovi
        analisiInCorso = false
        analisiFatta = true
        aggiornaDisco()
    }

    var totaleSelezionato: Int64 {
        risultati.filter { selezionate.contains($0.id) }.reduce(0) { $0 + $1.totale }
    }

    var totaleTrovato: Int64 { risultati.reduce(0) { $0 + $1.totale } }

    func pulisci() {
        Task { _ = await pulisciAsync() }
    }

    /// Pulisce le categorie selezionate e restituisce il testo dell'esito.
    func pulisciAsync() async -> String {
        let scelte = risultati.filter { selezionate.contains($0.id) }
        guard !scelte.isEmpty, !puliziaInCorso else { return "Niente da pulire." }
        puliziaInCorso = true
        var liberati: Int64 = 0
        var saltati = 0
        for c in scelte {
            stato = c.regola.nome
            let (l, s) = await Task.detached(priority: .userInitiated) { Pulitore.pulisci(c) }.value
            liberati += l
            saltati += s
        }
        liberatiSessione += liberati
        var testo = "Liberati \(Formato.byte(liberati))."
        if saltati > 0 { testo += " \(Formato.elementi(saltati)) protetti da macOS o in uso sono stati lasciati stare." }
        esitoPulizia = testo
        puliziaInCorso = false
        analisiFatta = false
        risultati = []
        aggiornaDisco()
        return testo
    }

    // MARK: Scansione intelligente

    func scansioneIntelligente() {
        guard !scansioneInCorso else { return }
        scansioneInCorso = true
        scansioneFatta = false
        esitoScansione = nil
        Task {
            faseScansione = "Cerco file inutili e temporanei…"
            await analizzaAsync()
            faseScansione = "Controllo la sicurezza del Mac…"
            await protezione.analizza()
            faseScansione = "Controllo memoria e programmi all'avvio…"
            monitor.aggiorna()
            aggiornaCestino()
            aggiornaDisco()
            try? await Task.sleep(nanoseconds: 400_000_000)
            scansioneInCorso = false
            scansioneFatta = true
        }
    }

    func eseguiScansione() {
        guard !scansioneInCorso else { return }
        scansioneInCorso = true
        faseScansione = "Pulisco…"
        Task {
            let testo = await pulisciAsync()
            esitoScansione = testo
            scansioneInCorso = false
            scansioneFatta = false
        }
    }

    // MARK: File grandi

    func cercaFileGrandi(sogliaMB: Int) {
        taskGrandi?.cancel()
        generazioneGrandi += 1
        let generazione = generazioneGrandi
        scansioneGrandiInCorso = true
        fileGrandi = []
        contatoreScansione = 0
        let motore = self
        let progresso: @Sendable (Int) -> Void = { n in
            Task { @MainActor in motore.contatoreScansione = n }
        }
        let t = Task.detached(priority: .utility) { Pulitore.fileGrandi(sogliaMB: sogliaMB, progresso: progresso) }
        taskGrandi = t
        Task {
            let ris = await t.value
            guard generazione == generazioneGrandi else { return }
            fileGrandi = ris
            fileGrandiCercati = true
            scansioneGrandiInCorso = false
        }
    }

    func interrompiFileGrandi() {
        taskGrandi?.cancel()   // i risultati trovati fin qui vengono comunque mostrati
    }

    // MARK: Download vecchi

    func cercaDownload(giorni: Int) {
        scansioneDownloadInCorso = true
        downloadVecchi = []
        erroreDownload = nil
        Task {
            let (el, err) = await Task.detached(priority: .userInitiated) { Pulitore.downloadVecchi(giorni: giorni) }.value
            downloadVecchi = el
            erroreDownload = err
            downloadCercati = true
            scansioneDownloadInCorso = false
        }
    }

    // MARK: Cestino

    /// Sposta nel Cestino e restituisce gli id spostati, quanti non spostati e i byte.
    func spostaNelCestino(_ elementi: [Elemento]) async -> (spostati: Set<String>, nonSpostati: Int, byte: Int64) {
        var spostati = Set<String>()
        var ko = 0
        var byte: Int64 = 0
        for e in elementi {
            if await Cestino.sposta(e.url) {
                spostati.insert(e.id)
                byte += e.dimensione
            } else {
                ko += 1
            }
        }
        nelCestinoSessione += byte
        aggiornaDisco()
        return (spostati, ko, byte)
    }

    func aggiornaCestino() {
        let url = Pulitore.cartellaCestino
        guard let f = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
            cestinoDescrizione = "macOS non lascia leggere il contenuto del Cestino, ma puoi svuotarlo lo stesso."
            cestinoByte = nil
            return
        }
        let visibili = f.filter { !$0.lastPathComponent.hasPrefix(".") }
        if visibili.isEmpty {
            cestinoDescrizione = "Il Cestino è vuoto. ✨"
            cestinoByte = 0
            return
        }
        cestinoDescrizione = "Nel Cestino: \(Formato.elementi(visibili.count)) · calcolo lo spazio…"
        Task {
            let d = await Task.detached { visibili.reduce(Int64(0)) { $0 + Pulitore.dimensione($1) } }.value
            cestinoByte = d
            cestinoDescrizione = "Nel Cestino: \(Formato.elementi(visibili.count)) · \(Formato.byte(d))"
        }
    }

    func svuotaCestino() -> String {
        var errore: NSDictionary?
        _ = NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&errore)
        aggiornaDisco()
        aggiornaCestino()
        if errore == nil {
            liberatiSessione += max(nelCestinoSessione, cestinoByte ?? 0)
            nelCestinoSessione = 0
            Registro.scrivi("CESTINO svuotato")
            return "Cestino svuotato."
        }
        return "Non sono riuscito a svuotarlo. Se macOS ha chiesto il permesso di controllare il Finder, consentilo in Impostazioni di Sistema › Privacy e sicurezza › Automazione."
    }

    func apriCestino() {
        NSWorkspace.shared.open(Pulitore.cartellaCestino)
    }

    // MARK: Collegamenti a Impostazioni di Sistema

    func apriImpostazioni(_ indirizzo: String) {
        if let u = URL(string: indirizzo) { NSWorkspace.shared.open(u) }
    }
}
