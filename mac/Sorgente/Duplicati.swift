// Duplicati.swift
// Trova i file identici (stesso contenuto, verificato con SHA-256) e ti aiuta
// a tenerne una sola copia. I file rimasti solo su iCloud non vengono scaricati.

import SwiftUI
import AppKit
import CryptoKit

struct GruppoDuplicati: Identifiable {
    let id: String
    let dimensione: Int64
    var file: [Elemento]
    var spreco: Int64 { dimensione * Int64(max(file.count - 1, 0)) }
}

enum ScannerDuplicati {
    static func impronta(_ url: URL, limite: Int?) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var h = SHA256()
        var letti = 0
        while true {
            if Task.isCancelled { return nil }
            var quanti = 1 << 20
            if let l = limite { quanti = min(quanti, l - letti) }
            if quanti <= 0 { break }
            guard let d = try? fh.read(upToCount: quanti), !d.isEmpty else { break }
            h.update(data: d)
            letti += d.count
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func cerca(in cartella: URL, minimo: Int64, fase: @escaping @Sendable (String) -> Void) -> [GruppoDuplicati] {
        let home = NSHomeDirectory()
        let chiavi: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                           .fileSizeKey, .fileAllocatedSizeKey, .creationDateKey]
        guard let en = FileManager.default.enumerator(at: cartella, includingPropertiesForKeys: Array(chiavi),
                                                      options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) else { return [] }
        var perDimensione: [Int64: [URL]] = [:]
        var n = 0
        while let u = en.nextObject() as? URL {
            if Task.isCancelled { return [] }
            guard let rv = try? u.resourceValues(forKeys: chiavi) else { continue }
            if rv.isDirectory == true {
                if rv.isPackage == true || u.path == home + "/Library" || u.lastPathComponent == "node_modules"
                    || Esclusioni.esclusa(u) {
                    en.skipDescendants()
                }
                continue
            }
            guard rv.isRegularFile == true, rv.isSymbolicLink != true, let s = rv.fileSize, Int64(s) >= minimo else { continue }
            if (rv.fileAllocatedSize ?? 0) == 0 { continue }   // solo su iCloud: non lo scarico
            perDimensione[Int64(s), default: []].append(u)
            n += 1
            if n % 2000 == 0 { fase("Esaminati \(n) file…") }
        }
        let candidati = perDimensione.filter { $0.value.count > 1 }
        let totale = candidati.values.reduce(0) { $0 + $1.count }
        var fatti = 0
        var gruppi: [GruppoDuplicati] = []
        for (dimensione, urls) in candidati {
            // 1) confronto veloce sui primi 64 KB
            var rapidi: [String: [URL]] = [:]
            for u in urls {
                if Task.isCancelled { return [] }
                if let h = impronta(u, limite: 65_536) { rapidi[h, default: []].append(u) }
                fatti += 1
                if fatti % 50 == 0 { fase("Confronto i contenuti: \(fatti) di \(totale)…") }
            }
            // 2) confronto completo solo dove serve
            for (_, gruppo) in rapidi where gruppo.count > 1 {
                var completi: [String: [URL]] = [:]
                for u in gruppo {
                    let h = dimensione <= 65_536 ? impronta(u, limite: 65_536) : impronta(u, limite: nil)
                    if let h = h { completi[h, default: []].append(u) }
                }
                for (h, g) in completi where g.count > 1 {
                    let el = g.map { u in
                        Elemento(url: u, dimensione: dimensione,
                                 data: (try? u.resourceValues(forKeys: [.creationDateKey]))?.creationDate)
                    }
                    gruppi.append(GruppoDuplicati(id: h, dimensione: dimensione,
                                                  file: el.sorted { ($0.data ?? .distantFuture) < ($1.data ?? .distantFuture) }))
                }
            }
        }
        return gruppi.sorted { $0.spreco > $1.spreco }
    }
}

@MainActor
final class ModelloDuplicati: ObservableObject {
    @Published var cartella = URL(fileURLWithPath: NSHomeDirectory())
    @Published var minimoKB = 1024
    @Published var gruppi: [GruppoDuplicati] = []
    @Published var scelti: Set<String> = []
    @Published var inCorso = false
    @Published var fatto = false
    @Published var fase = ""
    private var lavoro: Task<[GruppoDuplicati], Never>?

    var tutti: [Elemento] { gruppi.flatMap { $0.file } }
    var recuperabile: Int64 { gruppi.reduce(0) { $0 + $1.spreco } }
    /// Gruppi in cui hai selezionato TUTTE le copie (resterebbe zero copie).
    var gruppiSenzaCopia: Int { gruppi.filter { g in g.file.allSatisfy { scelti.contains($0.id) } }.count }

    func cerca() {
        lavoro?.cancel()
        inCorso = true
        fatto = false
        gruppi = []
        scelti = []
        fase = "Elenco i file…"
        let c = cartella
        let minimo = Int64(minimoKB) * 1024
        let modello = self
        let aggiorna: @Sendable (String) -> Void = { testo in
            Task { @MainActor in modello.fase = testo }
        }
        let t = Task.detached(priority: .userInitiated) { ScannerDuplicati.cerca(in: c, minimo: minimo, fase: aggiorna) }
        lavoro = t
        Task {
            let r = await t.value
            if t.isCancelled { return }
            gruppi = r
            inCorso = false
            fatto = true
        }
    }

    func interrompi() {
        lavoro?.cancel()
        inCorso = false
        fatto = true
    }

    /// Tiene la copia più vecchia (di solito l'originale) e seleziona le altre.
    func selezioneAutomatica() {
        var s = Set<String>()
        for g in gruppi {
            for f in g.file.dropFirst() { s.insert(f.id) }
        }
        scelti = s
    }

    func dopoSpostamento(_ spostati: Set<String>) {
        gruppi = gruppi.compactMap { g in
            var g2 = g
            g2.file.removeAll { spostati.contains($0.id) }
            return g2.file.count > 1 ? g2 : nil
        }
    }
}

@MainActor
struct VistaDuplicati: View {
    @ObservedObject var d: ModelloDuplicati

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.duplicati)
            HStack(spacing: 12) {
                Button {
                    let p = NSOpenPanel()
                    p.canChooseDirectories = true
                    p.canChooseFiles = false
                    if p.runModal() == .OK, let u = p.url { d.cartella = u }
                } label: {
                    Label(Formato.percorsoCorto(d.cartella.path), systemImage: "folder")
                }
                .disabled(d.inCorso)
                Picker("Più grandi di", selection: $d.minimoKB) {
                    Text("100 KB").tag(100)
                    Text("1 MB").tag(1024)
                    Text("10 MB").tag(10_240)
                    Text("100 MB").tag(102_400)
                }
                .frame(width: 200)
                .disabled(d.inCorso)
                if d.inCorso {
                    ProgressView().controlSize(.small)
                    Text(d.fase).foregroundStyle(.secondary).lineLimit(1)
                    Button("Interrompi") { d.interrompi() }
                } else {
                    Button {
                        d.cerca()
                    } label: {
                        Label("Cerca duplicati", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)

            if d.gruppi.isEmpty {
                VuotoCentrato(testo: d.inCorso ? "Sto cercando… con molti file può volerci qualche minuto."
                              : (d.fatto ? "Nessun duplicato trovato." : "Scegli la cartella e premi Cerca duplicati. Per sicurezza la Libreria e le app non vengono esaminate."),
                              icona: "doc.on.doc")
            } else {
                HStack {
                    Text("\(d.gruppi.count) gruppi di file identici · \(Formato.byte(d.recuperabile)) recuperabili")
                        .font(.headline)
                    Spacer()
                    Button("Selezione automatica (tieni la copia più vecchia)") { d.selezioneAutomatica() }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 6)
                if d.gruppiSenzaCopia > 0 {
                    Label("Attenzione: in \(d.gruppiSenzaCopia) gruppi hai selezionato tutte le copie.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 6)
                }
                List {
                    ForEach(d.gruppi) { g in
                        Section {
                            ForEach(g.file) { f in
                                RigaFile(e: f, scelti: $d.scelti, mostraData: true)
                            }
                        } header: {
                            Text("\(g.file.first?.nome ?? "") · \(g.file.count) copie da \(Formato.byte(g.dimensione))")
                        }
                    }
                }
                .listStyle(.inset)
                BarraCestino(elementi: d.tutti, scelti: $d.scelti) { spostati in
                    d.dopoSpostamento(spostati)
                }
            }
        }
    }
}
