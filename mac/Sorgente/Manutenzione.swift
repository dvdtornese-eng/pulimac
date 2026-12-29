// Manutenzione.swift
// Operazioni di manutenzione. Quelle segnate con il lucchetto chiedono la password
// di amministratore (una volta sola per tutte quelle selezionate).
// Per aggiungerne una: aggiungi una "Operazione" all'elenco in ModelloManutenzione.

import SwiftUI
import AppKit

struct Operazione: Identifiable {
    let id: String
    let titolo: String
    let descrizione: String
    let icona: String
    let amministratore: Bool
    let comando: String
}

@MainActor
final class ModelloManutenzione: ObservableObject {
    let operazioni: [Operazione]
    @Published var scelte: Set<String> = ["dns", "launchservices", "quicklook"]
    @Published var inCorso = false
    @Published var esiti: [(titolo: String, ok: Bool, dettaglio: String)] = []

    init() {
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        var elenco: [Operazione] = [
            Operazione(id: "dns", titolo: "Svuota la cache DNS",
                       descrizione: "Risolve siti che non si aprono o che portano a indirizzi vecchi.",
                       icona: "network", amministratore: true,
                       comando: "dscacheutil -flushcache; killall -HUP mDNSResponder"),
            Operazione(id: "ram", titolo: "Libera la memoria inattiva",
                       descrizione: "Svuota la memoria che macOS tiene di scorta. L'effetto è temporaneo: macOS gestisce già bene la memoria da solo.",
                       icona: "memorychip", amministratore: true, comando: "purge"),
            Operazione(id: "spotlight", titolo: "Reindicizza Spotlight",
                       descrizione: "Utile se la ricerca non trova file che sai di avere. Per un po' il Mac lavorerà di più.",
                       icona: "magnifyingglass", amministratore: true, comando: "mdutil -E /"),
            Operazione(id: "launchservices", titolo: "Ricostruisci il database \"Apri con\"",
                       descrizione: "Toglie le voci doppie o vecchie dal menu \"Apri con\" e sistema le icone sbagliate.",
                       icona: "list.bullet.indent", amministratore: false,
                       comando: "'\(lsregister)' -kill -r -domain local -domain system -domain user"),
            Operazione(id: "quicklook", titolo: "Aggiorna le anteprime Quick Look",
                       descrizione: "Rigenera le anteprime dei file quando sono sbagliate o mancanti.",
                       icona: "eye", amministratore: false, comando: "qlmanage -r cache; qlmanage -r"),
            Operazione(id: "snapshot", titolo: "Riduci le istantanee locali di Time Machine",
                       descrizione: "Libera lo spazio occupato dalle copie temporanee che Time Machine tiene sul disco.",
                       icona: "clock.arrow.circlepath", amministratore: true,
                       comando: "tmutil thinlocalsnapshots / 999999999999 4"),
            Operazione(id: "disco", titolo: "Verifica il disco di avvio",
                       descrizione: "Controlla che il disco non abbia errori. Può richiedere qualche minuto.",
                       icona: "internaldrive", amministratore: true, comando: "diskutil verifyVolume /"),
            Operazione(id: "finder", titolo: "Riavvia Finder e Dock",
                       descrizione: "Rimedio rapido quando Finder, Scrivania o Dock si comportano in modo strano.",
                       icona: "dock.rectangle", amministratore: false, comando: "killall Finder; killall Dock"),
        ]
        if FileManager.default.fileExists(atPath: "/usr/sbin/periodic") {
            elenco.insert(Operazione(id: "periodic", titolo: "Esegui gli script di manutenzione",
                                     descrizione: "Le pulizie giornaliere, settimanali e mensili di macOS (log di sistema e file temporanei).",
                                     icona: "calendar.badge.clock", amministratore: true,
                                     comando: "periodic daily weekly monthly"), at: 3)
        }
        operazioni = elenco
    }

    func esegui() {
        let selezionate = operazioni.filter { scelte.contains($0.id) }
        guard !selezionate.isEmpty, !inCorso else { return }
        inCorso = true
        esiti = []
        Task {
            var risultati: [(titolo: String, ok: Bool, dettaglio: String)] = []
            let admin = selezionate.filter { $0.amministratore }
            if !admin.isEmpty {
                let comando = admin.map { "echo '>> \($0.id)'; \($0.comando)" }.joined(separator: "; ")
                let r = await Task.detached(priority: .userInitiated) { Amministratore.esegui(comando) }.value
                for op in admin {
                    risultati.append((op.titolo, r.ok, r.ok ? "Fatto" : (r.uscita.contains("-128") ? "Annullato: password non inserita" : "Non riuscito")))
                }
                if r.ok, let dettaglio = ultimaRiga(r.uscita) { risultati.append(("Dettagli", true, dettaglio)) }
            }
            for op in selezionate where !op.amministratore {
                let c = op.comando
                let r = await Task.detached(priority: .userInitiated) { Processi.shell(c) }.value
                risultati.append((op.titolo, r.stato == 0 || op.id == "finder", r.stato == 0 ? "Fatto" : "Completato con avvisi"))
            }
            for x in risultati { Registro.scrivi("MANUTENZIONE \(x.titolo): \(x.dettaglio)") }
            esiti = risultati
            inCorso = false
        }
    }

    private func ultimaRiga(_ s: String) -> String? {
        s.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(">>") && !$0.isEmpty }.last
    }
}

@MainActor
struct VistaManutenzione: View {
    @ObservedObject var mm: ModelloManutenzione

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.manutenzione)
            List {
                ForEach(mm.operazioni) { op in
                    HStack(alignment: .top, spacing: 12) {
                        Toggle("", isOn: Binding(
                            get: { mm.scelte.contains(op.id) },
                            set: { v in if v { mm.scelte.insert(op.id) } else { mm.scelte.remove(op.id) } }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        Image(systemName: op.icona)
                            .font(.title3)
                            .foregroundStyle(Sezione.manutenzione.colore)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(op.titolo).font(.headline)
                                if op.amministratore {
                                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                                        .help("Chiede la password di amministratore")
                                }
                            }
                            Text(op.descrizione).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
            .listStyle(.inset)
            if !mm.esiti.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(mm.esiti.enumerated()), id: \.offset) { _, e in
                        Label("\(e.titolo): \(e.dettaglio)", systemImage: e.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(e.ok ? Color.green : Color.orange)
                            .font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            Divider()
            HStack {
                Text("Le operazioni con il lucchetto chiedono la password una sola volta.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if mm.inCorso { ProgressView().controlSize(.small) }
                Button {
                    mm.esegui()
                } label: {
                    Label("Esegui (\(mm.scelte.count))", systemImage: "play.fill").padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.mint)
                .controlSize(.large)
                .disabled(mm.scelte.isEmpty || mm.inCorso)
            }
            .padding(14)
        }
    }
}
