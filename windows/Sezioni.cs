// Sezioni.cs
// L'elenco delle sezioni della barra laterale: titolo, descrizione, icona, colore e gruppo.
// Per aggiungerne una: aggiungi una riga qui e il suo modulo in FinestraPrincipale.CreaModulo().
using System.Collections.Generic;
using System.Drawing;

namespace PuliPC
{
    internal class Sezione
    {
        public string Id, Titolo, Sottotitolo, Glifo, Gruppo;
        public Color Colore;

        public static readonly List<Sezione> Tutte = new List<Sezione>
        {
            new Sezione { Id = "scansione", Gruppo = "Panoramica", Titolo = "Scansione intelligente", Glifo = PuliPC.Glifo.Scansione, Colore = Tema.Viola,
                          Sottotitolo = "Pulizia, sicurezza e velocità controllate con un clic." },
            new Sezione { Id = "monitor", Gruppo = "Panoramica", Titolo = "Monitor", Glifo = PuliPC.Glifo.Monitor, Colore = Tema.Hex("#0F9AA8"),
                          Sottotitolo = "Come sta lavorando il PC in questo momento." },
            new Sezione { Id = "spazzatura", Gruppo = "Pulizia", Titolo = "Spazzatura di sistema", Glifo = PuliPC.Glifo.Spazzatura, Colore = Tema.Blu,
                          Sottotitolo = "File temporanei, cache e rapporti che Windows e le app ricreano da soli." },
            new Sezione { Id = "privacy", Gruppo = "Pulizia", Titolo = "Privacy", Glifo = PuliPC.Glifo.Privacy, Colore = Tema.Hex("#C2387A"),
                          Sottotitolo = "Cronologia, cookie e tracce lasciate dai browser e da Windows." },
            new Sezione { Id = "cestino", Gruppo = "Pulizia", Titolo = "Cestino", Glifo = PuliPC.Glifo.Cestino, Colore = Tema.Hex("#6B7280"),
                          Sottotitolo = "Quello che è nel Cestino occupa spazio finché non lo svuoti." },
            new Sezione { Id = "sicurezza", Gruppo = "Protezione", Titolo = "Controllo sicurezza", Glifo = PuliPC.Glifo.Scudo, Colore = Tema.Verde,
                          Sottotitolo = "Antivirus, firewall, aggiornamenti e programmi che partono da soli." },
            new Sezione { Id = "avvio", Gruppo = "Velocità", Titolo = "Avvio automatico", Glifo = PuliPC.Glifo.Avvio, Colore = Tema.Arancio,
                          Sottotitolo = "Programmi che partono all'accensione: attivali o disattivali." },
            new Sezione { Id = "manutenzione", Gruppo = "Velocità", Titolo = "Manutenzione", Glifo = PuliPC.Glifo.Manutenzione, Colore = Tema.Hex("#16A085"),
                          Sottotitolo = "Riparazioni e controlli di Windows, con un clic." },
            new Sezione { Id = "programmi", Gruppo = "Applicazioni", Titolo = "Disinstalla programmi", Glifo = PuliPC.Glifo.Programmi, Colore = Tema.Rosso,
                          Sottotitolo = "Rimuovi un programma e poi i file che lascia in giro." },
            new Sezione { Id = "aggiornamenti", Gruppo = "Applicazioni", Titolo = "Aggiornamenti", Glifo = PuliPC.Glifo.Aggiornamenti, Colore = Tema.Hex("#0B8FD6"),
                          Sottotitolo = "Programmi da aggiornare (con winget) e Windows Update." },
            new Sezione { Id = "spazio", Gruppo = "File", Titolo = "Esplora spazio", Glifo = PuliPC.Glifo.Spazio, Colore = Tema.Hex("#3A56D4"),
                          Sottotitolo = "Dove è finito lo spazio: entra nelle cartelle più pesanti." },
            new Sezione { Id = "grandi", Gruppo = "File", Titolo = "File grandi", Glifo = PuliPC.Glifo.FileGrandi, Colore = Tema.Hex("#0F9AA8"),
                          Sottotitolo = "I file più ingombranti: decidi tu cosa spostare nel Cestino." },
            new Sezione { Id = "download", Gruppo = "File", Titolo = "Download vecchi", Glifo = PuliPC.Glifo.Download, Colore = Tema.Verde,
                          Sottotitolo = "File nella cartella Download che non tocchi da tempo." },
            new Sezione { Id = "duplicati", Gruppo = "File", Titolo = "Duplicati", Glifo = PuliPC.Glifo.Duplicati, Colore = Tema.Arancio,
                          Sottotitolo = "File identici salvati più volte." },
            new Sezione { Id = "impostazioni", Gruppo = "Personalizza", Titolo = "Impostazioni", Glifo = PuliPC.Glifo.Impostazioni, Colore = Tema.Hex("#6B7280"),
                          Sottotitolo = "Lista di esclusione, permessi e registro delle operazioni." },
        };

        public static Sezione Di(string id) => Tutte.Find(s => s.Id == id);
    }
}
