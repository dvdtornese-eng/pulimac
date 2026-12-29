// Dashboard.swift
// Scansione intelligente: un solo pulsante che controlla pulizia, sicurezza e velocità,
// poi mostra tre schede riassuntive e permette di pulire tutto in un colpo.

import SwiftUI
import AppKit

@MainActor
struct VistaScansione: View {
    @EnvironmentObject var m: Motore

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.scansione)
            if m.scansioneInCorso {
                Spacer()
                ZStack {
                    AnelloRotante(colore: .purple).frame(width: 170, height: 170)
                    Image(systemName: "sparkles").font(.system(size: 54)).foregroundStyle(.purple)
                }
                Text(m.faseScansione).font(.title3).foregroundStyle(.secondary).padding(.top, 22)
                Spacer()
            } else if m.scansioneFatta {
                Risultati(prot: m.protezione, mon: m.monitor)
            } else {
                Inizio()
            }
        }
    }
}

/// Stato iniziale: grande pulsante "Scansiona".
@MainActor
private struct Inizio: View {
    @EnvironmentObject var m: Motore

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            if let e = m.esitoScansione {
                Label(e, systemImage: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }
            Button {
                m.scansioneIntelligente()
            } label: {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 170, height: 170)
                        .shadow(color: .purple.opacity(0.45), radius: 18, y: 8)
                    VStack(spacing: 6) {
                        Image(systemName: "sparkles").font(.system(size: 44, weight: .semibold))
                        Text("Scansiona").font(.title2.bold())
                    }
                    .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .help("Avvia la Scansione intelligente")
            Text("Controllo completo e di sola lettura: niente viene cancellato senza la tua conferma.")
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Promessa(icona: "archivebox", colore: .blue, titolo: "Pulizia", testo: "Cache, log, file temporanei, elementi danneggiati")
                Promessa(icona: "checkmark.shield", colore: .green, titolo: "Protezione", testo: "Gatekeeper, firewall, FileVault, programmi sospetti")
                Promessa(icona: "gauge.with.dots.needle.67percent", colore: .orange, titolo: "Velocità", testo: "Memoria, CPU e programmi all'avvio")
            }
            .frame(maxWidth: 820)
            .padding(.horizontal, 24)
            Spacer()
        }
    }
}

@MainActor
private struct Promessa: View {
    let icona: String
    let colore: Color
    let titolo: String
    let testo: String

    var body: some View {
        Scheda(titolo, icona: icona, colore: colore) {
            Text(testo).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Risultati della scansione: tre schede e il pulsante "Esegui".
@MainActor
private struct Risultati: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var prot: ModelloProtezione
    @ObservedObject var mon: ModelloMonitor
    @State private var conferma = false

    private var avvisi: Int { prot.numeroAvvisi }
    private var inBackground: Int { prot.elementi.filter { !$0.disattivato }.count }
    private var memoria: Double {
        mon.memoriaTotale > 0 ? Double(mon.memoriaUsata) / Double(mon.memoriaTotale) : 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    Scheda("Pulizia", icona: "archivebox", colore: .blue) {
                        Text(Formato.byte(m.totaleTrovato)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                        Text(m.risultati.count == 1 ? "di file inutili trovati in 1 categoria" : "di file inutili trovati in \(m.risultati.count) categorie")
                            .foregroundStyle(.secondary)
                        if let c = m.cestinoByte, c > 0 {
                            Text("Più \(Formato.byte(c)) nel Cestino").font(.callout).foregroundStyle(.secondary)
                        }
                        Button("Rivedi i dettagli") { m.sezione = .sistema }.buttonStyle(.link)
                    }
                    Scheda("Protezione", icona: avvisi == 0 ? "checkmark.shield" : "exclamationmark.shield", colore: avvisi == 0 ? .green : .orange) {
                        Text(avvisi == 0 ? "Tutto a posto" : (avvisi == 1 ? "1 avviso" : "\(avvisi) avvisi"))
                            .font(.system(size: 34, weight: .bold))
                        Text(avvisi == 0 ? "Impostazioni di sicurezza attive e nessun programma sospetto." : "Controlla le impostazioni o i programmi segnalati.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Rivedi i dettagli") { m.sezione = .sicurezza }.buttonStyle(.link)
                    }
                    Scheda("Velocità", icona: "gauge.with.dots.needle.67percent", colore: .orange) {
                        Text(Formato.percentuale(memoria)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                        Text("di memoria in uso · \(inBackground) programmi in background")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Avvio") { m.sezione = .avvio }.buttonStyle(.link)
                            Button("Manutenzione") { m.sezione = .manutenzione }.buttonStyle(.link)
                        }
                    }
                }
                if !m.risultati.isEmpty {
                    GroupBox {
                        VStack(spacing: 6) {
                            ForEach(m.risultati) { r in
                                HStack {
                                    Toggle("", isOn: Binding(
                                        get: { m.selezionate.contains(r.id) },
                                        set: { v in if v { m.selezionate.insert(r.id) } else { m.selezionate.remove(r.id) } }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                    Image(systemName: r.regola.icona ?? "folder").foregroundStyle(.blue).frame(width: 22)
                                    Text(r.regola.nome)
                                    Spacer()
                                    Text(Formato.byte(r.totale)).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(6)
                    } label: {
                        Text("Cosa verrà pulito")
                    }
                }
                HStack(spacing: 14) {
                    Button("Nuova scansione") { m.scansioneIntelligente() }
                        .controlSize(.large)
                    Button {
                        conferma = true
                    } label: {
                        Label("Esegui pulizia · \(Formato.byte(m.totaleSelezionato))", systemImage: "sparkles")
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .controlSize(.large)
                    .disabled(m.totaleSelezionato == 0)
                }
                .padding(.top, 6)
            }
            .padding(24)
        }
        .alert("Pulire \(Formato.byte(m.totaleSelezionato))?", isPresented: $conferma) {
            Button("Pulisci", role: .destructive) { m.eseguiScansione() }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("Cache e log vengono eliminati (le app li ricreano), gli elementi danneggiati vanno nel Cestino. Consiglio: chiudi prima le app aperte.")
        }
    }
}
