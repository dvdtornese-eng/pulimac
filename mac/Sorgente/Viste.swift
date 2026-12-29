// Viste.swift
// Pezzi grafici riutilizzabili (intestazione, anelli, schede, elenchi con caselle,
// barra del Cestino) e le schermate: Spazzatura di sistema, File grandi,
// Download vecchi, Cestino, Regole e codice, Impostazioni.

import SwiftUI
import AppKit

// MARK: - Pezzi comuni

/// Intestazione colorata di ogni sezione, con spazio a destra per i pulsanti.
@MainActor
struct Intestazione<Extra: View>: View {
    let sezione: Sezione
    let extra: Extra

    init(_ sezione: Sezione, @ViewBuilder extra: () -> Extra) {
        self.sezione = sezione
        self.extra = extra()
    }

    var body: some View {
        HStack(spacing: 14) {
            IconaSezione(sezione: sezione, lato: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(sezione.titolo).font(.title.bold())
                Text(sezione.sottotitolo).foregroundStyle(.secondary)
            }
            Spacer()
            extra
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }
}

extension Intestazione where Extra == EmptyView {
    init(_ sezione: Sezione) {
        self.init(sezione) { EmptyView() }
    }
}

@MainActor
struct IconaSezione: View {
    let sezione: Sezione
    var lato: CGFloat = 48

    var body: some View {
        RoundedRectangle(cornerRadius: lato * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [sezione.colore.opacity(0.7), sezione.colore],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: lato, height: lato)
            .overlay(
                Image(systemName: sezione.icona)
                    .font(.system(size: lato * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: sezione.colore.opacity(0.35), radius: 6, y: 3)
    }
}

/// Anello di avanzamento (CPU, memoria, disco…).
@MainActor
struct Anello: View {
    let valore: Double
    let colore: Color
    var spessore: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(colore.opacity(0.15), lineWidth: spessore)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(valore, 0), 1)))
                .stroke(AngularGradient(colors: [colore.opacity(0.6), colore], center: .center),
                        style: StrokeStyle(lineWidth: spessore, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.6), value: valore)
        }
    }
}

/// Anello che gira durante le scansioni.
@MainActor
struct AnelloRotante: View {
    var colore: Color = .purple
    @State private var gira = false

    var body: some View {
        Circle()
            .trim(from: 0.05, to: 0.8)
            .stroke(AngularGradient(colors: [colore.opacity(0.05), colore], center: .center),
                    style: StrokeStyle(lineWidth: 12, lineCap: .round))
            .rotationEffect(.degrees(gira ? 360 : 0))
            .animation(.linear(duration: 1.1).repeatForever(autoreverses: false), value: gira)
            .onAppear { gira = true }
    }
}

/// Scheda riassuntiva (usata nella Scansione intelligente e nel Monitor).
@MainActor
struct Scheda<Contenuto: View>: View {
    let titolo: String
    let icona: String
    let colore: Color
    let contenuto: Contenuto

    init(_ titolo: String, icona: String, colore: Color, @ViewBuilder contenuto: () -> Contenuto) {
        self.titolo = titolo
        self.icona = icona
        self.colore = colore
        self.contenuto = contenuto()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(titolo, systemImage: icona)
                .font(.headline)
                .foregroundStyle(colore)
            contenuto
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colore.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(colore.opacity(0.2), lineWidth: 1)
        )
    }
}

/// Piccola etichetta colorata ("Non firmato", "App Store"…).
@MainActor
struct Distintivo: View {
    let testo: String
    let colore: Color

    var body: some View {
        Text(testo)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(colore.opacity(0.18)))
            .foregroundStyle(colore)
    }
}

@MainActor
struct PannelloDisco: View {
    @EnvironmentObject var m: Motore

    var body: some View {
        let frazione = m.frazioneDisco
        let colore: Color = frazione > 0.9 ? .red : (frazione > 0.75 ? .orange : .accentColor)
        VStack(alignment: .leading, spacing: 6) {
            Label("Disco", systemImage: "internaldrive").font(.caption.bold())
            ProgressView(value: frazione).tint(colore)
            Text("\(Formato.byte(m.discoLibero)) liberi su \(Formato.byte(m.discoTotale))")
                .font(.caption).foregroundStyle(.secondary)
            if m.liberatiSessione > 0 {
                Text("Liberati ora: \(Formato.byte(m.liberatiSessione))").font(.caption).foregroundStyle(.green)
            }
            if m.nelCestinoSessione > 0 {
                Text("Nel Cestino: \(Formato.byte(m.nelCestinoSessione))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
struct VuotoCentrato: View {
    let testo: String
    var icona: String = "sparkles"

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icona).font(.system(size: 40)).foregroundStyle(.tertiary)
            Text(testo).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}

/// Riga con casella, icona, nome, percorso, dimensione e "Mostra nel Finder".
@MainActor
struct RigaFile: View {
    let e: Elemento
    @Binding var scelti: Set<String>
    var mostraData = false

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { scelti.contains(e.id) },
                set: { v in if v { scelti.insert(e.id) } else { scelti.remove(e.id) } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.nome).lineLimit(1).truncationMode(.middle)
                Text(Formato.percorsoCorto(e.url.deletingLastPathComponent().path))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if mostraData, let d = e.data {
                Text(d.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(Formato.byte(e.dimensione))
                .monospacedDigit()
                .frame(minWidth: 80, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([e.url])
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help("Mostra nel Finder")
        }
        .padding(.vertical, 2)
    }
}

@MainActor
struct ElencoSelezionabile: View {
    let elementi: [Elemento]
    @Binding var scelti: Set<String>
    var mostraData = false

    var body: some View {
        List {
            ForEach(elementi) { e in
                RigaFile(e: e, scelti: $scelti, mostraData: mostraData)
            }
        }
        .listStyle(.inset)
    }
}

/// Barra in fondo: totale selezionato e "Sposta nel Cestino" (con conferma).
@MainActor
struct BarraCestino: View {
    @EnvironmentObject var m: Motore
    let elementi: [Elemento]
    @Binding var scelti: Set<String>
    let dopo: (Set<String>) -> Void

    @State private var conferma = false
    @State private var lavoro = false
    @State private var esito: String?

    private var selezionati: [Elemento] { elementi.filter { scelti.contains($0.id) } }
    private var totale: Int64 { selezionati.reduce(0) { $0 + $1.dimensione } }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if let esito = esito {
                    Label(esito, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text("Selezionati: \(Formato.elementi(selezionati.count)) · \(Formato.byte(totale))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Seleziona tutto") { scelti = Set(elementi.map { $0.id }) }
                    .disabled(elementi.isEmpty)
                Button("Nessuno") { scelti = [] }
                    .disabled(scelti.isEmpty)
                Button {
                    esito = nil
                    conferma = true
                } label: {
                    Label("Sposta nel Cestino", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selezionati.isEmpty || lavoro)
            }
            .padding(14)
        }
        .alert("Spostare \(Formato.elementi(selezionati.count)) nel Cestino?", isPresented: $conferma) {
            Button("Sposta nel Cestino", role: .destructive) {
                let lista = selezionati
                lavoro = true
                Task {
                    let r = await m.spostaNelCestino(lista)
                    scelti.subtract(r.spostati)
                    dopo(r.spostati)
                    esito = r.nonSpostati == 0
                        ? "Nel Cestino: \(Formato.elementi(r.spostati.count)) (\(Formato.byte(r.byte)))"
                        : "Spostati \(r.spostati.count), non spostati \(r.nonSpostati) (permessi o file in uso)"
                    lavoro = false
                }
            }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Occupano \(Formato.byte(totale)). Restano recuperabili dal Cestino con \"Rimetti al suo posto\" finché non lo svuoti.")
        }
    }
}

// MARK: - Spazzatura di sistema

@MainActor
struct VistaPulizia: View {
    @EnvironmentObject var m: Motore
    @State private var conferma = false

    private var testoStato: String { m.puliziaInCorso ? "Pulisco: \(m.stato)…" : "Analizzo: \(m.stato)…" }
    private var testoAnalizza: String { m.esitoPulizia == nil ? "Analizza il Mac" : "Analizza di nuovo" }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.sistema)
            if m.analisiInCorso || m.puliziaInCorso {
                Spacer()
                AnelloRotante(colore: Sezione.sistema.colore).frame(width: 90, height: 90)
                Text(testoStato)
                    .foregroundStyle(.secondary)
                    .padding(.top, 14)
                Spacer()
            } else if !m.analisiFatta {
                Spacer()
                VStack(spacing: 18) {
                    if let e = m.esitoPulizia {
                        Label(e, systemImage: "checkmark.seal.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                            .multilineTextAlignment(.center)
                    }
                    IconaSezione(sezione: .sistema, lato: 96)
                    Button {
                        m.analizza()
                    } label: {
                        Label(testoAnalizza, systemImage: "magnifyingglass")
                            .font(.title3)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Text("L'analisi è di sola lettura: non cancella nulla.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding()
                Spacer()
            } else if m.risultati.isEmpty {
                VuotoCentrato(testo: "Niente da pulire: è già tutto in ordine.", icona: "checkmark.seal")
                Button("Analizza di nuovo") { m.analizza() }.padding(.bottom, 30)
            } else {
                List {
                    ForEach(m.risultati) { r in
                        RigaCategoria(risultato: r)
                    }
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Selezionato").font(.caption).foregroundStyle(.secondary)
                        Text(Formato.byte(m.totaleSelezionato)).font(.title2.bold()).monospacedDigit()
                    }
                    Spacer()
                    Button("Analizza di nuovo") { m.analizza() }
                    Button {
                        conferma = true
                    } label: {
                        Label("Pulisci", systemImage: "sparkles").padding(.horizontal, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(m.totaleSelezionato == 0)
                }
                .padding(16)
            }
        }
        .alert("Pulire \(Formato.byte(m.totaleSelezionato))?", isPresented: $conferma) {
            Button("Pulisci", role: .destructive) { m.pulisci() }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Cache e log vengono eliminati definitivamente (le app li ricreano); gli elementi danneggiati vanno nel Cestino. Consiglio: chiudi prima le app aperte.")
        }
    }
}

@MainActor
struct RigaCategoria: View {
    @EnvironmentObject var m: Motore
    let risultato: RisultatoCategoria
    @State private var aperto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Toggle("", isOn: Binding(
                    get: { m.selezionate.contains(risultato.id) },
                    set: { v in if v { m.selezionate.insert(risultato.id) } else { m.selezionate.remove(risultato.id) } }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                Image(systemName: risultato.regola.icona ?? "folder")
                    .font(.title2)
                    .frame(width: 34)
                    .foregroundStyle(Sezione.sistema.colore)
                VStack(alignment: .leading, spacing: 2) {
                    Text(risultato.regola.nome).font(.headline)
                    Text(risultato.regola.descrizione)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(Formato.byte(risultato.totale)).font(.headline).monospacedDigit()
            }
            if !risultato.elementi.isEmpty {
                DisclosureGroup(isExpanded: $aperto) {
                    ForEach(Array(risultato.elementi.prefix(40))) { e in
                        HStack {
                            Text(Formato.percorsoCorto(e.url.path)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Formato.byte(e.dimensione)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.caption)
                    }
                    if risultato.elementi.count > 40 {
                        Text("…e altri \(risultato.elementi.count - 40)").font(.caption).foregroundStyle(.secondary)
                    }
                } label: {
                    Text("Mostra cosa contiene (\(Formato.elementi(risultato.elementi.count)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.leading, 68)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - File grandi

enum TipoFile: String, CaseIterable, Identifiable {
    case tutti = "Tutti"
    case video = "Video"
    case archivi = "Archivi e immagini disco"
    case audio = "Audio"
    case immagini = "Immagini"
    case documenti = "Documenti"
    case altro = "Altro"
    var id: String { rawValue }

    static func di(_ url: URL) -> TipoFile {
        switch url.pathExtension.lowercased() {
        case "mov", "mp4", "m4v", "mkv", "avi", "wmv", "webm", "mts", "mpg", "mpeg", "braw", "r3d": return .video
        case "zip", "dmg", "iso", "pkg", "rar", "7z", "tar", "gz", "tgz", "xip", "ipsw", "img", "bz2", "xz", "sparseimage", "sparsebundle": return .archivi
        case "mp3", "wav", "aif", "aiff", "flac", "m4a", "aac", "caf", "logicx": return .audio
        case "jpg", "jpeg", "png", "heic", "tif", "tiff", "raw", "cr2", "cr3", "nef", "arw", "dng", "psd", "gif": return .immagini
        case "pdf", "doc", "docx", "ppt", "pptx", "xls", "xlsx", "key", "pages", "numbers", "txt", "csv", "epub": return .documenti
        default: return .altro
        }
    }
}

@MainActor
struct VistaFileGrandi: View {
    @EnvironmentObject var m: Motore
    @State private var soglia = 500
    @State private var tipo: TipoFile = .tutti
    @State private var scelti: Set<String> = []

    private var filtrati: [Elemento] {
        tipo == .tutti ? m.fileGrandi : m.fileGrandi.filter { TipoFile.di($0.url) == tipo }
    }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.fileGrandi)
            HStack(spacing: 12) {
                Picker("Più grandi di", selection: $soglia) {
                    Text("100 MB").tag(100)
                    Text("250 MB").tag(250)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                    Text("5 GB").tag(5120)
                }
                .frame(width: 220)
                .disabled(m.scansioneGrandiInCorso)
                Picker("Tipo", selection: $tipo) {
                    ForEach(TipoFile.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .frame(width: 260)
                if m.scansioneGrandiInCorso {
                    ProgressView().controlSize(.small)
                    Text("\(m.contatoreScansione) file esaminati…").foregroundStyle(.secondary).monospacedDigit()
                    Button("Interrompi") { m.interrompiFileGrandi() }
                } else {
                    Button {
                        scelti = []
                        m.cercaFileGrandi(sogliaMB: soglia)
                    } label: {
                        Label("Cerca", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)

            if filtrati.isEmpty {
                VuotoCentrato(testo: m.scansioneGrandiInCorso
                              ? "Sto cercando… se macOS chiede l'accesso a Documenti o Scrivania puoi consentirlo: PuliMac legge solo nomi e dimensioni."
                              : (m.fileGrandiCercati ? "Nessun file di questo tipo sopra questa dimensione." : "Scegli la dimensione e premi Cerca."),
                              icona: "externaldrive")
            } else {
                ElencoSelezionabile(elementi: filtrati, scelti: $scelti, mostraData: true)
                BarraCestino(elementi: filtrati, scelti: $scelti) { spostati in
                    m.fileGrandi.removeAll { spostati.contains($0.id) }
                }
            }
        }
    }
}

// MARK: - Download vecchi

@MainActor
struct VistaDownload: View {
    @EnvironmentObject var m: Motore
    @State private var giorni = 90
    @State private var scelti: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.download)
            HStack(spacing: 12) {
                Picker("Più vecchi di", selection: $giorni) {
                    Text("30 giorni").tag(30)
                    Text("60 giorni").tag(60)
                    Text("90 giorni").tag(90)
                    Text("6 mesi").tag(180)
                    Text("1 anno").tag(365)
                }
                .frame(width: 230)
                Button {
                    scelti = []
                    m.cercaDownload(giorni: giorni)
                } label: {
                    Label("Cerca", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(m.scansioneDownloadInCorso)
                if m.scansioneDownloadInCorso { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)

            if let e = m.erroreDownload {
                VuotoCentrato(testo: e, icona: "lock")
            } else if m.downloadVecchi.isEmpty {
                VuotoCentrato(testo: m.downloadCercati ? "Nessun download così vecchio." : "Scegli il periodo e premi Cerca.",
                              icona: "arrow.down.circle")
            } else {
                ElencoSelezionabile(elementi: m.downloadVecchi, scelti: $scelti, mostraData: true)
                BarraCestino(elementi: m.downloadVecchi, scelti: $scelti) { spostati in
                    m.downloadVecchi.removeAll { spostati.contains($0.id) }
                }
            }
        }
    }
}

// MARK: - Cestino

@MainActor
struct VistaCestino: View {
    @EnvironmentObject var m: Motore
    @State private var conferma = false
    @State private var esito: String?

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.cestino)
            Spacer()
            VStack(spacing: 16) {
                IconaSezione(sezione: .cestino, lato: 96)
                Text(m.cestinoDescrizione).font(.title3).multilineTextAlignment(.center)
                if m.nelCestinoSessione > 0 {
                    Text("In questa sessione PuliMac ci ha messo \(Formato.byte(m.nelCestinoSessione)).")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Button("Apri il Cestino") { m.apriCestino() }
                    Button {
                        esito = nil
                        conferma = true
                    } label: {
                        Label("Svuota il Cestino", systemImage: "trash.slash")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                }
                if let esito = esito {
                    Text(esito).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 480)
                }
            }
            .padding()
            Spacer()
        }
        .onAppear { m.aggiornaCestino() }
        .alert("Svuotare il Cestino?", isPresented: $conferma) {
            Button("Svuota", role: .destructive) { esito = m.svuotaCestino() }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("L'operazione è definitiva: i file non si potranno più recuperare.")
        }
    }
}

// MARK: - Regole e codice (la parte "modificabile")

@MainActor
struct VistaRegole: View {
    @EnvironmentObject var m: Motore
    @State private var confermaRipristino = false

    private static let esempio = """
    {
      "id": "spotify",
      "nome": "Cache di Spotify",
      "descrizione": "Brani salvati temporaneamente durante l'ascolto.",
      "icona": "music.note",
      "attiva": true,
      "percorsi": ["~/Library/Caches/com.spotify.client/*"],
      "escludi": []
    }
    """

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Intestazione(.regole)
                    .padding(.horizontal, -24)

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: "Le categorie della Spazzatura di sistema sono scritte nel file regole.json. Puoi aggiungerne, toglierne o modificarle senza ricompilare nulla: apri il file, salva e premi Ricarica.")
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: Formato.percorsoCorto(Regole.file.path))
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                        HStack {
                            Button("Apri regole.json") { m.apriRegole() }
                            Button("Ricarica") { m.caricaRegole() }
                            Button("Mostra nel Finder") { m.mostraRegoleNelFinder() }
                            Spacer()
                            Button("Ripristina predefinite", role: .destructive) { confermaRipristino = true }
                        }
                        if let e = m.erroreRegole {
                            Label(e, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Label("\(m.regole.count) regole caricate correttamente", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                } label: {
                    Label("Regole di pulizia", systemImage: "list.bullet.rectangle")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: "Esempio: per aggiungere la cache di Spotify, copia questo blocco dentro \"categorie\" (separalo dagli altri con una virgola):")
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: Self.esempio)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.08))
                            .cornerRadius(8)
                        Text(verbatim: "• percorsi: ~ è la tua cartella utente; /* alla fine vuol dire \"tutto il contenuto\"; l'asterisco vale come jolly.\n• escludi: nomi da saltare.\n• attiva: true se deve essere già spuntata.\n• icona: il nome di un simbolo dell'app gratuita SF Symbols di Apple.\n• Se scrivi con TextEdit, le virgolette \"intelligenti\" vengono corrette in automatico.")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                } label: {
                    Label("Come si scrive una regola", systemImage: "pencil")
                }

                GroupBox {
                    Text(verbatim: "Qualunque cosa scrivi nelle regole, PuliMac cancella definitivamente solo dentro ~/Library/Caches, ~/Library/Logs, ~/Library/Developer, le sottocartelle di ~/Library/Application Support, le cache dei Container, ~/.npm e ~/.gradle. Tutto il resto viene rifiutato. I tuoi file vanno sempre nel Cestino e la lista di esclusione (Impostazioni) viene sempre rispettata. Ogni operazione è annotata in ~/Library/Logs/PuliMac.log.")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                } label: {
                    Label("Limiti di sicurezza", systemImage: "lock.shield")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: "PuliMac è scritto in Swift e il codice è nella cartella PuliMac (sottocartella Sorgente): un file per ogni modulo. Puoi modificarlo con qualunque editor; poi fai doppio clic su \"Crea PuliMac\" per ricostruire e reinstallare l'app.")
                            .fixedSize(horizontal: false, vertical: true)
                        if let s = m.cartellaSorgente {
                            Button("Apri la cartella del codice") { NSWorkspace.shared.open(s) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                } label: {
                    Label("Codice sorgente", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            .padding(24)
        }
        .alert("Ripristinare le regole predefinite?", isPresented: $confermaRipristino) {
            Button("Ripristina", role: .destructive) { m.ripristinaRegole() }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Il file attuale viene salvato come regole-copia-precedente.json nella stessa cartella.")
        }
    }
}

// MARK: - Impostazioni

@MainActor
struct VistaImpostazioni: View {
    @EnvironmentObject var m: Motore
    @AppStorage("barraMenu") private var barraMenu = true
    @State private var esclusioni: [String] = Esclusioni.lista()
    @State private var sceltaEsclusione: String?

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.impostazioni)
            Form {
                Section("Generale") {
                    Toggle("Mostra PuliMac nella barra dei menu (CPU, memoria, disco a colpo d'occhio)", isOn: $barraMenu)
                }
                Section {
                    List(selection: $sceltaEsclusione) {
                        ForEach(esclusioni, id: \.self) { e in
                            Label(Formato.percorsoCorto(e), systemImage: "folder.badge.minus").tag(e)
                        }
                    }
                    .frame(minHeight: 120)
                    HStack {
                        Button("Aggiungi…") { aggiungi() }
                        Button("Rimuovi") {
                            if let s = sceltaEsclusione {
                                esclusioni.removeAll { $0 == s }
                                Esclusioni.salva(esclusioni)
                                sceltaEsclusione = nil
                            }
                        }
                        .disabled(sceltaEsclusione == nil)
                    }
                } header: {
                    Text("Lista di esclusione")
                } footer: {
                    Text("PuliMac non tocca mai questi file e cartelle: né pulizia, né Cestino.")
                        .foregroundStyle(.secondary)
                }
                Section("Permessi") {
                    Text("Senza \"Accesso completo al disco\" alcune aree (Safari, Mail, backup di iPhone) restano invisibili. Puoi darlo a PuliMac in Impostazioni di Sistema › Privacy e sicurezza.")
                        .foregroundStyle(.secondary)
                    Button("Apri Accesso completo al disco") {
                        m.apriImpostazioni("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
                    }
                }
                Section("Registro") {
                    Button("Apri il registro delle operazioni") { NSWorkspace.shared.open(Registro.url) }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func aggiungi() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.allowsMultipleSelection = true
        p.prompt = "Escludi"
        if p.runModal() == .OK {
            for u in p.urls where !esclusioni.contains(u.path) { esclusioni.append(u.path) }
            Esclusioni.salva(esclusioni)
        }
    }
}
