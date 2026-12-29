// SpazioDisco.swift
// Esplora spazio: mostra quanto pesa ogni cartella, con una barra colorata,
// e permette di entrarci per capire dove è finito lo spazio.

import SwiftUI
import AppKit

struct VoceSpazio: Identifiable, Hashable {
    let url: URL
    var dimensione: Int64?
    let cartella: Bool
    var id: String { url.path }
    var nome: String { url.lastPathComponent }
}

@MainActor
final class ModelloSpazio: ObservableObject {
    @Published var percorso: [URL] = [URL(fileURLWithPath: NSHomeDirectory())]
    @Published var voci: [VoceSpazio] = []
    @Published var calcolo = false
    private var memoria: [String: Int64] = [:]
    private var lavoro: Task<Void, Never>?
    private var calcoloCorrente: Task<Int64, Never>?

    var corrente: URL { percorso.last ?? URL(fileURLWithPath: NSHomeDirectory()) }
    var totale: Int64 { voci.reduce(0) { $0 + ($1.dimensione ?? 0) } }

    func inizia(da url: URL) {
        percorso = [url]
        carica()
    }

    func apri(_ url: URL) {
        percorso.append(url)
        carica()
    }

    func torna(a indice: Int) {
        guard indice < percorso.count else { return }
        percorso = Array(percorso.prefix(indice + 1))
        carica()
    }

    func dimentica(_ url: URL) {
        memoria = memoria.filter { !$0.key.hasPrefix(url.path) }
        var p = url.deletingLastPathComponent()
        while p.path.count > 1 {
            memoria[p.path] = nil
            p = p.deletingLastPathComponent()
        }
    }

    func carica() {
        lavoro?.cancel()
        calcoloCorrente?.cancel()
        let dir = corrente
        let chiavi: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        let figli = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(chiavi), options: [])) ?? []
        voci = figli.compactMap { u in
            let rv = try? u.resourceValues(forKeys: chiavi)
            if rv?.isSymbolicLink == true { return nil }
            return VoceSpazio(url: u, dimensione: memoria[u.path],
                              cartella: rv?.isDirectory == true && rv?.isPackage != true)
        }
        ordina()
        let daCalcolare = voci.filter { $0.dimensione == nil }.map { $0.url }
        calcolo = !daCalcolare.isEmpty
        lavoro = Task { [weak self] in
            for u in daCalcolare {
                if Task.isCancelled { return }
                let t = Task.detached(priority: .userInitiated) { Pulitore.dimensione(u) }
                self?.calcoloCorrente = t
                let d = await t.value
                if Task.isCancelled { return }
                self?.imposta(u, d)
            }
            self?.calcolo = false
        }
    }

    private func imposta(_ u: URL, _ d: Int64) {
        memoria[u.path] = d
        if let i = voci.firstIndex(where: { $0.url == u }) { voci[i].dimensione = d }
        ordina()
    }

    private func ordina() {
        voci.sort { ($0.dimensione ?? -1) > ($1.dimensione ?? -1) }
    }
}

@MainActor
struct VistaSpazio: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var s: ModelloSpazio
    @State private var daCestinare: VoceSpazio?
    private let colori: [Color] = [.blue, .purple, .pink, .orange, .yellow, .green, .teal, .indigo]

    private var principali: [VoceSpazio] { Array(s.voci.filter { ($0.dimensione ?? 0) > 0 }.prefix(8)) }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.spazio) {
                Menu {
                    Button("Cartella utente") { s.inizia(da: URL(fileURLWithPath: NSHomeDirectory())) }
                    Button("Disco intero") { s.inizia(da: URL(fileURLWithPath: "/")) }
                    Button("Applicazioni") { s.inizia(da: URL(fileURLWithPath: "/Applications")) }
                    Divider()
                    Button("Scegli una cartella…") { scegli() }
                } label: {
                    Label("Parti da…", systemImage: "folder")
                }
                .frame(width: 140)
            }
            // Percorso (clic per tornare indietro)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(s.percorso.enumerated()), id: \.offset) { i, u in
                        if i > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                        Button(i == 0 ? Formato.percorsoCorto(u.path) : u.lastPathComponent) { s.torna(a: i) }
                            .buttonStyle(.link)
                    }
                    if s.calcolo { ProgressView().controlSize(.small).padding(.leading, 6) }
                    Spacer()
                    Text("Totale: \(Formato.byte(s.totale))").foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 8)
            // Barra colorata delle cartelle più pesanti
            if s.totale > 0 {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(Array(principali.enumerated()), id: \.offset) { i, v in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(colori[i % colori.count])
                                .frame(width: max(2, g.size.width * CGFloat(Double(v.dimensione ?? 0) / Double(max(s.totale, 1))) - 2))
                                .help("\(v.nome): \(Formato.byte(v.dimensione ?? 0))")
                        }
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 22)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
            List {
                ForEach(s.voci) { v in
                    let i = principali.firstIndex(of: v)
                    HStack(spacing: 10) {
                        Circle().fill(i.map { colori[$0 % colori.count] } ?? Color.secondary.opacity(0.3)).frame(width: 8, height: 8)
                        Image(nsImage: NSWorkspace.shared.icon(forFile: v.url.path)).resizable().frame(width: 24, height: 24)
                        Text(v.nome).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if let d = v.dimensione {
                            ProgressView(value: s.totale > 0 ? Double(d) / Double(s.totale) : 0)
                                .frame(width: 120)
                                .tint(i.map { colori[$0 % colori.count] } ?? .gray)
                            Text(Formato.byte(d)).monospacedDigit().frame(width: 90, alignment: .trailing)
                        } else {
                            ProgressView().controlSize(.small).frame(width: 210, alignment: .trailing)
                        }
                        Image(systemName: "chevron.right")
                            .foregroundStyle(v.cartella ? Color.secondary : Color.clear)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { if v.cartella { s.apri(v.url) } }
                    .contextMenu {
                        if v.cartella { Button("Apri") { s.apri(v.url) } }
                        Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([v.url]) }
                        Divider()
                        Button("Sposta nel Cestino…") { daCestinare = v }
                    }
                }
            }
            .listStyle(.inset)
            Divider()
            Text("Doppio clic per entrare in una cartella · tasto destro per altre azioni.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
        .onAppear { if s.voci.isEmpty { s.carica() } }
        .alert("Spostare \(daCestinare?.nome ?? "") nel Cestino?",
               isPresented: Binding(get: { daCestinare != nil }, set: { if !$0 { daCestinare = nil } })) {
            Button("Sposta nel Cestino", role: .destructive) {
                if let v = daCestinare {
                    Task {
                        let r = await m.spostaNelCestino([Elemento(url: v.url, dimensione: v.dimensione ?? 0)])
                        if r.nonSpostati == 0 {
                            s.dimentica(v.url)
                            s.carica()
                        }
                    }
                }
                daCestinare = nil
            }
            Button("Annulla", role: .cancel) { daCestinare = nil }
        } message: {
            Text("Potrai recuperarlo dal Cestino finché non lo svuoti. Le cartelle principali e i dati di sistema sono comunque protetti.")
        }
    }

    private func scegli() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { s.inizia(da: u) }
    }
}
