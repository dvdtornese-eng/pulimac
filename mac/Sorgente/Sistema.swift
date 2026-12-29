// Sistema.swift
// Monitor: CPU, memoria, disco, batteria e programmi che consumano di più.
// Contiene anche il pannello che si apre dall'icona nella barra dei menu.

import SwiftUI
import AppKit
import Darwin
import IOKit.ps

// MARK: - Letture di sistema

struct Processo: Identifiable, Hashable {
    let pid: Int32
    let cpu: Double
    let memoria: UInt64
    let nome: String
    var id: Int32 { pid }
}

struct SaluteBatteria {
    var cicli: String?
    var condizione: String?
    var capacitaMassima: String?
}

/// Calcola l'uso della CPU confrontando due letture successive.
final class LettoreCPU {
    private var precedente: [UInt32]?

    func campiona() -> Double {
        var info = host_cpu_load_info()
        var quanti = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let esito = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(quanti)) { q in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, q, &quanti)
            }
        }
        guard esito == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks
        let attuale: [UInt32] = [t.0, t.1, t.2, t.3]   // utente, sistema, inattivo, nice
        defer { precedente = attuale }
        guard let p = precedente else { return 0 }
        let d = zip(attuale, p).map { Double($0 &- $1) }
        let totale = d.reduce(0, +)
        return totale > 0 ? (d[0] + d[1] + d[3]) / totale : 0
    }
}

enum Sistema {
    /// Memoria usata come la calcola Monitoraggio Attività (app + wired + compressa).
    static func memoriaUsata() -> UInt64 {
        var stats = vm_statistics64()
        var quanti = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let esito = withUnsafeMutablePointer(to: &stats) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(quanti)) { q in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, q, &quanti)
            }
        }
        guard esito == KERN_SUCCESS else { return 0 }
        let pagina = UInt64(getpagesize())
        let interne = UInt64(stats.internal_page_count)
        let eliminabili = UInt64(stats.purgeable_count)
        let app = interne > eliminabili ? interne - eliminabili : 0
        return (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * pagina
    }

    static func batteria() -> (percentuale: Int, inCarica: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let lista = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else { return nil }
        let fonti = lista as Array
        for fonte in fonti {
            guard let d = IOPSGetPowerSourceDescription(info, fonte)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let cap = d[kIOPSCurrentCapacityKey] as? Int, let mass = d[kIOPSMaxCapacityKey] as? Int, mass > 0 {
                let carica = (d[kIOPSIsChargingKey] as? Bool) ?? false
                return (cap * 100 / mass, carica)
            }
        }
        return nil
    }

    static func saluteBatteria() -> SaluteBatteria? {
        let out = Processi.esegui("/usr/sbin/system_profiler", ["SPPowerDataType"]).uscita
        guard out.contains("Cycle Count") else { return nil }
        var s = SaluteBatteria()
        for riga in out.split(separator: "\n") {
            let t = riga.trimmingCharacters(in: .whitespaces)
            func valore() -> String { String(t.split(separator: ":", maxSplits: 1).last ?? "").trimmingCharacters(in: .whitespaces) }
            if t.hasPrefix("Cycle Count:") { s.cicli = valore() }
            if t.hasPrefix("Condition:") { s.condizione = valore() }
            if t.hasPrefix("Maximum Capacity:") { s.capacitaMassima = valore() }
        }
        return s
    }

    /// I programmi che consumano di più (CPU oppure memoria).
    static func processi(perMemoria: Bool) -> [Processo] {
        let out = Processi.esegui("/bin/ps", ["-Aceo", "pid,pcpu,rss,comm", perMemoria ? "-m" : "-r"]).uscita
        var r: [Processo] = []
        for riga in out.split(separator: "\n").dropFirst() {
            let parti = riga.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parti.count == 4, let pid = Int32(parti[0]), let cpu = Double(parti[1].replacingOccurrences(of: ",", with: ".")),
                  let rss = UInt64(parti[2]) else { continue }
            r.append(Processo(pid: pid, cpu: cpu, memoria: rss * 1024, nome: String(parti[3])))
            if r.count >= 12 { break }
        }
        return r
    }

    static var avviatoDa: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

// MARK: - Modello

@MainActor
final class ModelloMonitor: ObservableObject {
    @Published var cpu: Double = 0
    @Published var cronologiaCPU: [Double] = []
    @Published var memoriaUsata: UInt64 = 0
    let memoriaTotale = ProcessInfo.processInfo.physicalMemory
    @Published var batteria: (percentuale: Int, inCarica: Bool)?
    @Published var salute: SaluteBatteria?
    @Published var processi: [Processo] = []
    @Published var perMemoria = false
    @Published var messaggio: String?
    private let lettore = LettoreCPU()

    func aggiorna() {
        cpu = lettore.campiona()
        cronologiaCPU.append(cpu)
        if cronologiaCPU.count > 60 { cronologiaCPU.removeFirst(cronologiaCPU.count - 60) }
        memoriaUsata = Sistema.memoriaUsata()
        batteria = Sistema.batteria()
    }

    func aggiornaProcessi() async {
        let m = perMemoria
        processi = await Task.detached(priority: .utility) { Sistema.processi(perMemoria: m) }.value
    }

    func caricaSalute() async {
        if salute != nil || batteria == nil { return }
        salute = await Task.detached(priority: .utility) { Sistema.saluteBatteria() }.value
    }

    func chiudi(_ p: Processo, forzato: Bool) {
        if let app = NSRunningApplication(processIdentifier: p.pid) {
            _ = forzato ? app.forceTerminate() : app.terminate()
        } else {
            _ = kill(p.pid, forzato ? SIGKILL : SIGTERM)
        }
        messaggio = forzato ? "Chiusura forzata inviata a \(p.nome)." : "Richiesta di chiusura inviata a \(p.nome)."
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await aggiornaProcessi()
        }
    }

    var frazioneMemoria: Double { memoriaTotale > 0 ? Double(memoriaUsata) / Double(memoriaTotale) : 0 }
}

// MARK: - Viste

/// Piccolo grafico a linea dell'uso della CPU.
@MainActor
struct Linea: View {
    let valori: [Double]
    let colore: Color

    var body: some View {
        GeometryReader { g in
            let n = max(valori.count, 2)
            Path { path in
                for (i, v) in valori.enumerated() {
                    let x = g.size.width * CGFloat(i) / CGFloat(n - 1)
                    let y = g.size.height * (1 - CGFloat(min(max(v, 0), 1)))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(colore, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

@MainActor
struct Indicatore: View {
    let titolo: String
    let valore: Double
    let testo: String
    let dettaglio: String
    let colore: Color

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Anello(valore: valore, colore: colore, spessore: 12)
                Text(testo).font(.title2.bold()).monospacedDigit()
            }
            .frame(width: 110, height: 110)
            Text(titolo).font(.headline)
            Text(dettaglio).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

@MainActor
struct VistaMonitor: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var mon: ModelloMonitor

    private var coloreCPU: Color { mon.cpu > 0.8 ? .red : (mon.cpu > 0.5 ? .orange : .teal) }
    private var coloreMemoria: Color { mon.frazioneMemoria > 0.85 ? .red : (mon.frazioneMemoria > 0.7 ? .orange : .blue) }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.monitor)
            ScrollView {
                VStack(spacing: 18) {
                    HStack(spacing: 16) {
                        Indicatore(titolo: "CPU", valore: mon.cpu, testo: Formato.percentuale(mon.cpu),
                                   dettaglio: "\(ProcessInfo.processInfo.activeProcessorCount) core", colore: coloreCPU)
                        Indicatore(titolo: "Memoria", valore: mon.frazioneMemoria, testo: Formato.percentuale(mon.frazioneMemoria),
                                   dettaglio: "\(Formato.memoria(mon.memoriaUsata)) di \(Formato.memoria(mon.memoriaTotale))", colore: coloreMemoria)
                        Indicatore(titolo: "Disco", valore: m.frazioneDisco, testo: Formato.percentuale(m.frazioneDisco),
                                   dettaglio: "\(Formato.byte(m.discoLibero)) liberi", colore: .purple)
                        if let b = mon.batteria {
                            Indicatore(titolo: "Batteria", valore: Double(b.percentuale) / 100, testo: "\(b.percentuale)%",
                                       dettaglio: b.inCarica ? "In carica" : "A batteria", colore: b.percentuale < 20 ? .red : .green)
                        }
                    }
                    .padding(.vertical, 8)

                    HStack(alignment: .top, spacing: 16) {
                        Scheda("Andamento CPU (ultimi 2 minuti)", icona: "waveform.path.ecg", colore: .teal) {
                            Linea(valori: mon.cronologiaCPU, colore: .teal).frame(height: 70)
                        }
                        Scheda("Sistema", icona: "desktopcomputer", colore: .gray) {
                            Text("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)").font(.callout)
                            Text("Acceso da \(durata(Sistema.avviatoDa))").font(.callout).foregroundStyle(.secondary)
                            if let s = mon.salute {
                                Text("Batteria: \(s.cicli ?? "?") cicli · condizione \(s.condizione ?? "?") · capacità \(s.capacitaMassima ?? "?")")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Picker("", selection: $mon.perMemoria) {
                                    Text("Per CPU").tag(false)
                                    Text("Per memoria").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 240)
                                Spacer()
                                if let msg = mon.messaggio { Text(msg).font(.caption).foregroundStyle(.secondary) }
                            }
                            ForEach(mon.processi) { p in
                                HStack(spacing: 10) {
                                    if let app = NSRunningApplication(processIdentifier: p.pid), let ic = app.icon {
                                        Image(nsImage: ic).resizable().frame(width: 20, height: 20)
                                    } else {
                                        Image(systemName: "gearshape").frame(width: 20, height: 20).foregroundStyle(.secondary)
                                    }
                                    Text(p.nome).lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.1f%%", p.cpu)).monospacedDigit().frame(width: 70, alignment: .trailing)
                                    Text(Formato.memoria(p.memoria)).monospacedDigit().frame(width: 90, alignment: .trailing)
                                    Menu {
                                        Button("Chiudi") { mon.chiudi(p, forzato: false) }
                                        Button("Forza chiusura") { mon.chiudi(p, forzato: true) }
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 34)
                                }
                                .font(.callout)
                                Divider()
                            }
                        }
                        .padding(6)
                    } label: {
                        Label("Programmi che consumano di più", systemImage: "list.number")
                    }
                    Text("Chiudi solo i programmi che riconosci: quelli di sistema si riaprono da soli o servono a macOS.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .task {
            await mon.caricaSalute()
            var giro = 0
            while !Task.isCancelled {
                mon.aggiorna()
                m.aggiornaDisco()
                if giro % 3 == 0 { await mon.aggiornaProcessi() }
                giro += 1
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .onChange(of: mon.perMemoria) { _ in
            Task { await mon.aggiornaProcessi() }
        }
    }

    private func durata(_ t: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.day, .hour, .minute]
        f.unitsStyle = .full
        f.maximumUnitCount = 2
        return f.string(from: t) ?? "-"
    }
}

// MARK: - Barra dei menu

@MainActor
struct MenuMonitor: View {
    @EnvironmentObject var m: Motore
    @Environment(\.openWindow) private var apriFinestra

    var body: some View {
        PannelloMenu(mon: m.monitor)
            .environmentObject(m)
            .environment(\.apriPrincipale, {
                apriFinestra(id: "principale")
                NSApp.activate(ignoringOtherApps: true)
            })
    }
}

private struct ChiaveApriPrincipale: EnvironmentKey {
    static let defaultValue: () -> Void = { }
}

extension EnvironmentValues {
    var apriPrincipale: () -> Void {
        get { self[ChiaveApriPrincipale.self] }
        set { self[ChiaveApriPrincipale.self] = newValue }
    }
}

@MainActor
private struct PannelloMenu: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var mon: ModelloMonitor
    @Environment(\.apriPrincipale) private var apriPrincipale

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                IconaSezione(sezione: .scansione, lato: 26)
                Text("PuliMac").font(.headline)
                Spacer()
            }
            HStack(spacing: 14) {
                mini("CPU", mon.cpu, .teal)
                mini("Memoria", mon.frazioneMemoria, .blue)
                mini("Disco", m.frazioneDisco, .purple)
            }
            if let b = mon.batteria {
                let testo: String = "Batteria " + String(b.percentuale) + "%" + (b.inCarica ? " · in carica" : "")
                Label(testo, systemImage: b.inCarica ? "battery.100.bolt" : "battery.75")
                    .font(.callout)
            }
            Text("\(Formato.byte(m.discoLibero)) liberi sul disco").font(.callout).foregroundStyle(.secondary)
            Divider()
            Button {
                m.sezione = .scansione
                apriPrincipale()
            } label: {
                Label("Apri PuliMac", systemImage: "macwindow")
            }
            .buttonStyle(.borderless)
            Button {
                m.sezione = .scansione
                apriPrincipale()
                m.scansioneIntelligente()
            } label: {
                Label("Scansione intelligente", systemImage: "sparkles")
            }
            .buttonStyle(.borderless)
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Esci da PuliMac", systemImage: "power")
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 300)
        .task {
            while !Task.isCancelled {
                mon.aggiorna()
                m.aggiornaDisco()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func mini(_ titolo: String, _ valore: Double, _ colore: Color) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Anello(valore: valore, colore: colore, spessore: 6)
                Text(Formato.percentuale(valore)).font(.caption.bold()).monospacedDigit()
            }
            .frame(width: 58, height: 58)
            Text(titolo).font(.caption)
        }
        .frame(maxWidth: .infinity)
    }
}
