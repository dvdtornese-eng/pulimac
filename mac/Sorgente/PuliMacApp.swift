// PuliMacApp.swift
// Punto di partenza: finestra principale con la barra laterale, icona nella
// barra dei menu e finestra Impostazioni (Cmd+,).
// Per aggiungere una sezione: aggiungi un caso a "Sezione" (titolo, icona,
// colore, gruppo) e la sua vista nello "switch" di ContentView.

import SwiftUI
import AppKit

@main
struct PuliMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegato
    @StateObject private var motore = Motore()
    @AppStorage("barraMenu") private var barraMenu = true

    var body: some Scene {
        WindowGroup("PuliMac", id: "principale") {
            ContentView()
                .environmentObject(motore)
                .frame(minWidth: 1020, minHeight: 680)
        }
        .commands {
            CommandGroup(replacing: .newItem) { }
        }

        Settings {
            VistaImpostazioni()
                .environmentObject(motore)
                .frame(width: 620, height: 560)
        }

        MenuBarExtra("PuliMac", systemImage: "sparkles", isInserted: $barraMenu) {
            MenuMonitor()
                .environmentObject(motore)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Se l'icona nella barra dei menu è attiva, l'app resta aperta lì.
        let barra = (UserDefaults.standard.object(forKey: "barraMenu") as? Bool) ?? true
        return !barra
    }
}

// MARK: - Sezioni della barra laterale

enum Gruppo: String, CaseIterable, Identifiable {
    case panoramica = "Panoramica"
    case pulizia = "Pulizia"
    case protezione = "Protezione"
    case velocita = "Velocità"
    case applicazioni = "Applicazioni"
    case file = "File"
    case personalizza = "Personalizza"
    var id: String { rawValue }
}

enum Sezione: String, CaseIterable, Identifiable, Hashable {
    case scansione, monitor
    case sistema, privacy, cestino
    case sicurezza
    case avvio, manutenzione
    case disinstalla, avanzi, aggiornamenti, estensioni
    case spazio, fileGrandi, download, duplicati
    case impostazioni, regole

    var id: String { rawValue }

    var gruppo: Gruppo {
        switch self {
        case .scansione, .monitor: return .panoramica
        case .sistema, .privacy, .cestino: return .pulizia
        case .sicurezza: return .protezione
        case .avvio, .manutenzione: return .velocita
        case .disinstalla, .avanzi, .aggiornamenti, .estensioni: return .applicazioni
        case .spazio, .fileGrandi, .download, .duplicati: return .file
        case .impostazioni, .regole: return .personalizza
        }
    }

    var titolo: String {
        switch self {
        case .scansione: return "Scansione intelligente"
        case .monitor: return "Monitor"
        case .sistema: return "Spazzatura di sistema"
        case .privacy: return "Privacy"
        case .cestino: return "Cestino"
        case .sicurezza: return "Controllo sicurezza"
        case .avvio: return "Avvio e background"
        case .manutenzione: return "Manutenzione"
        case .disinstalla: return "Disinstalla app"
        case .avanzi: return "Avanzi di app"
        case .aggiornamenti: return "Aggiornamenti"
        case .estensioni: return "Estensioni"
        case .spazio: return "Esplora spazio"
        case .fileGrandi: return "File grandi"
        case .download: return "Download vecchi"
        case .duplicati: return "Duplicati"
        case .impostazioni: return "Impostazioni"
        case .regole: return "Regole e codice"
        }
    }

    var sottotitolo: String {
        switch self {
        case .scansione: return "Pulizia, sicurezza e velocità controllate con un clic."
        case .monitor: return "Come sta lavorando il Mac in questo momento."
        case .sistema: return "Cache, log e file temporanei che le app ricreano da sole."
        case .privacy: return "Cronologia, cookie e tracce lasciate dai browser e dal sistema."
        case .cestino: return "Quello che è nel Cestino occupa spazio finché non lo svuoti."
        case .sicurezza: return "Impostazioni di sicurezza e programmi che girano in background."
        case .avvio: return "Programmi che partono da soli: attivali o disattivali."
        case .manutenzione: return "Piccole operazioni che risolvono rallentamenti e anomalie."
        case .disinstalla: return "Rimuovi un'app insieme ai file che lascia in giro."
        case .avanzi: return "File rimasti da app che hai già cancellato."
        case .aggiornamenti: return "App, macOS e Homebrew: cosa c'è di nuovo da installare."
        case .estensioni: return "Estensioni dei browser e plug-in installati."
        case .spazio: return "Dove è finito lo spazio: entra nelle cartelle più pesanti."
        case .fileGrandi: return "I file più ingombranti: decidi tu cosa spostare nel Cestino."
        case .download: return "File e cartelle in Download che non tocchi da tempo."
        case .duplicati: return "File identici salvati più volte."
        case .impostazioni: return "Barra dei menu, lista di esclusione e permessi."
        case .regole: return "Cambia cosa pulisce PuliMac e anche il programma stesso."
        }
    }

    var icona: String {
        switch self {
        case .scansione: return "sparkles"
        case .monitor: return "gauge.with.dots.needle.67percent"
        case .sistema: return "archivebox"
        case .privacy: return "hand.raised"
        case .cestino: return "trash"
        case .sicurezza: return "checkmark.shield"
        case .avvio: return "power"
        case .manutenzione: return "wrench.and.screwdriver"
        case .disinstalla: return "xmark.bin"
        case .avanzi: return "puzzlepiece"
        case .aggiornamenti: return "arrow.triangle.2.circlepath"
        case .estensioni: return "puzzlepiece.extension"
        case .spazio: return "chart.pie"
        case .fileGrandi: return "externaldrive"
        case .download: return "arrow.down.circle"
        case .duplicati: return "doc.on.doc"
        case .impostazioni: return "gearshape"
        case .regole: return "slider.horizontal.3"
        }
    }

    var colore: Color {
        switch self {
        case .scansione: return .purple
        case .monitor: return .teal
        case .sistema: return .blue
        case .privacy: return .pink
        case .cestino: return .gray
        case .sicurezza: return .green
        case .avvio: return .orange
        case .manutenzione: return .mint
        case .disinstalla: return .red
        case .avanzi: return .brown
        case .aggiornamenti: return .cyan
        case .estensioni: return .indigo
        case .spazio: return .blue
        case .fileGrandi: return .teal
        case .download: return .green
        case .duplicati: return .orange
        case .impostazioni: return .gray
        case .regole: return .gray
        }
    }
}

// MARK: - Finestra principale

@MainActor
struct ContentView: View {
    @EnvironmentObject var m: Motore

    var body: some View {
        NavigationSplitView {
            List(selection: $m.sezione) {
                ForEach(Gruppo.allCases) { g in
                    Section(g.rawValue) {
                        ForEach(Sezione.allCases.filter { $0.gruppo == g }) { s in
                            Label {
                                Text(s.titolo)
                            } icon: {
                                Image(systemName: s.icona).foregroundStyle(s.colore)
                            }
                            .tag(s)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
            .safeAreaInset(edge: .bottom) {
                PannelloDisco().padding(14)
            }
        } detail: {
            switch m.sezione ?? .scansione {
            case .scansione: VistaScansione()
            case .monitor: VistaMonitor(mon: m.monitor)
            case .sistema: VistaPulizia()
            case .privacy: VistaPrivacy(p: m.privacy)
            case .cestino: VistaCestino()
            case .sicurezza: VistaSicurezza(p: m.protezione)
            case .avvio: VistaAvvio(p: m.protezione)
            case .manutenzione: VistaManutenzione(mm: m.manutenzione)
            case .disinstalla: VistaDisinstalla(ma: m.applicazioni)
            case .avanzi: VistaAvanzi(ma: m.applicazioni)
            case .aggiornamenti: VistaAggiornamenti(ag: m.aggiornamenti, ma: m.applicazioni)
            case .estensioni: VistaEstensioni(me: m.estensioni)
            case .spazio: VistaSpazio(s: m.spazio)
            case .fileGrandi: VistaFileGrandi()
            case .download: VistaDownload()
            case .duplicati: VistaDuplicati(d: m.duplicati)
            case .impostazioni: VistaImpostazioni()
            case .regole: VistaRegole()
            }
        }
    }
}
