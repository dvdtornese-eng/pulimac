// Avvio.swift
// Avvio e background: elementi login (le app che si aprono all'accesso) e
// agenti/servizi in background, con interruttore per attivarli o disattivarli.

import SwiftUI
import AppKit

enum ElementiLogin {
    /// Le app che si aprono all'accesso (richiede il permesso di controllare "Eventi di Sistema").
    static func elenco() -> (nomi: [String], errore: String?) {
        let r = Processi.esegui("/usr/bin/osascript", ["-e", "tell application \"System Events\" to get the name of every login item"])
        if r.stato != 0 {
            return ([], "Per vedere le app all'accesso, consenti a PuliMac di controllare \"Eventi di Sistema\" (Impostazioni di Sistema › Privacy e sicurezza › Automazione).")
        }
        let t = r.uscita.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return ([], nil) }
        return (t.components(separatedBy: ", ").filter { !$0.isEmpty }, nil)
    }

    static func rimuovi(_ nome: String) -> Bool {
        let r = Processi.esegui("/usr/bin/osascript", [
            "-e", "on run argv",
            "-e", "tell application \"System Events\" to delete login item (item 1 of argv)",
            "-e", "end run", nome,
        ])
        return r.stato == 0
    }
}

@MainActor
struct VistaAvvio: View {
    @EnvironmentObject var m: Motore
    @ObservedObject var p: ModelloProtezione
    @State private var login: [String] = []
    @State private var erroreLogin: String?
    @State private var caricato = false

    private func gruppo(_ d: Dominio) -> [ElementoAvvio] { p.elementi.filter { $0.dominio == d } }

    var body: some View {
        VStack(spacing: 0) {
            Intestazione(.avvio) {
                Button {
                    m.apriImpostazioni("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
                } label: {
                    Label("Elementi login di macOS", systemImage: "gearshape")
                }
                Button {
                    Task { await ricarica() }
                } label: {
                    Label("Aggiorna", systemImage: "arrow.clockwise")
                }
            }
            List {
                Section {
                    if let e = erroreLogin {
                        Label(e, systemImage: "lock").foregroundStyle(.secondary)
                    } else if login.isEmpty {
                        Text(caricato ? "Nessuna app si apre all'accesso." : "Carico…").foregroundStyle(.secondary)
                    }
                    ForEach(login, id: \.self) { nome in
                        HStack {
                            Image(systemName: "person.crop.circle.badge.checkmark").foregroundStyle(.orange)
                            Text(nome)
                            Spacer()
                            Button("Togli dall'avvio") {
                                Task {
                                    let ok = await Task.detached { ElementiLogin.rimuovi(nome) }.value
                                    if ok { login.removeAll { $0 == nome } }
                                    Registro.scrivi("ELEMENTO LOGIN rimosso \(nome): \(ok)")
                                }
                            }
                        }
                    }
                } header: {
                    Text("App che si aprono all'accesso")
                }

                ForEach([Dominio.utente, Dominio.tutti, Dominio.sistema], id: \.self) { d in
                    let elenco = gruppo(d)
                    if !elenco.isEmpty {
                        Section {
                            ForEach(elenco) { e in
                                RigaAvvio(e: e, p: p)
                            }
                        } header: {
                            Text(d.rawValue + (d == .sistema ? " · servono i permessi di amministratore" : ""))
                        }
                    }
                }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                if let msg = p.messaggio {
                    Label(msg, systemImage: "info.circle").foregroundStyle(.secondary)
                } else {
                    Text("Disattivare un elemento non disinstalla il programma: smette solo di partire da solo. Se un nome non ti dice nulla, cercalo prima su internet.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.callout)
            .padding(14)
        }
        .task {
            if !caricato { await ricarica() }
        }
    }

    private func ricarica() async {
        if !p.fatto { await p.analizza() } else { await p.ricaricaElementi() }
        let r = await Task.detached { ElementiLogin.elenco() }.value
        login = r.nomi
        erroreLogin = r.errore
        caricato = true
    }
}
