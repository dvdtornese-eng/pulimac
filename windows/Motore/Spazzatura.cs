// Motore/Spazzatura.cs
// Le categorie della "Spazzatura di sistema" e delle tracce della "Privacy".
// Ogni categoria dice DOVE cercare (radici) e COSA prendere. Si cancella solo dentro le radici.
// Per aggiungere una categoria: copia un blocco in Categorie.Tutte() e cambia percorsi e testi.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace PuliPC
{
    internal class Categoria
    {
        public string Id, Nome, Descrizione;
        public bool Consigliata = true;
        public bool RichiedeAdmin;
        public string[] Processi = new string[0];        // programmi da chiudere prima (nomi senza .exe)
        public Func<IEnumerable<string>> Radici;           // cartelle dentro cui si può cancellare
        public Func<IEnumerable<string>> Elementi;         // cosa cancellare (file o cartelle)
        public List<Voce> Trovati = new List<Voce>();
        public long Totale;
        public bool Disponibile => !RichiedeAdmin || Sistema.Amministratore;

        public void Analizza(CancellationToken stop)
        {
            Trovati = new List<Voce>();
            Totale = 0;
            if (!Disponibile) return;
            var radici = Radici().Where(r => !string.IsNullOrEmpty(r)).ToList();
            var visti = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            IEnumerable<string> elementi;
            try { elementi = Elementi().ToList(); } catch { return; }
            foreach (var e in elementi)
            {
                if (stop.IsCancellationRequested) return;
                if (!visti.Add(e) || !Sicurezza.Eliminabile(e, radici)) continue;
                var b = Pulitore.Dimensione(e, stop);
                if (b <= 0) continue;
                Trovati.Add(new Voce { Percorso = e, Byte = b });
                Totale += b;
            }
            Trovati.Sort((a, b) => b.Byte.CompareTo(a.Byte));
        }

        /// <summary>Cancella definitivamente. Restituisce (byte liberati, elementi saltati).</summary>
        public (long liberati, int saltati) Pulisci()
        {
            long lib = 0;
            int salt = 0;
            var radici = Radici().ToList();
            foreach (var v in Trovati)
            {
                if (!Sicurezza.Eliminabile(v.Percorso, radici)) { salt++; continue; }
                Pulitore.EliminaMeglioPossibile(v.Percorso);
                if (Pulitore.Esiste(v.Percorso))
                {
                    var resto = Pulitore.Dimensione(v.Percorso);
                    lib += Math.Max(0, v.Byte - resto);
                    salt++;
                    Registro.Scrivi("PARZIALE (in uso o protetto) " + v.Percorso);
                }
                else
                {
                    lib += v.Byte;
                    Registro.Scrivi("ELIMINATO " + v.Percorso);
                }
            }
            return (lib, salt);
        }
    }

    internal static class Categorie
    {
        private static string L(params string[] p) => Path.Combine(new[] { Percorsi.Locale }.Concat(p).ToArray());
        private static string R(params string[] p) => Path.Combine(new[] { Percorsi.AppData }.Concat(p).ToArray());

        /// <summary>Profili dei browser basati su Chromium (Chrome, Edge, Brave, Vivaldi, Opera).</summary>
        public static IEnumerable<(string browser, string processo, string profilo)> ProfiliChromium()
        {
            var basi = new List<(string, string, string)>
            {
                ("Google Chrome", "chrome", L("Google", "Chrome", "User Data")),
                ("Microsoft Edge", "msedge", L("Microsoft", "Edge", "User Data")),
                ("Brave", "brave", L("BraveSoftware", "Brave-Browser", "User Data")),
                ("Vivaldi", "vivaldi", L("Vivaldi", "User Data")),
            };
            foreach (var (nome, proc, b) in basi)
                foreach (var d in Pulitore.Figli(b))
                {
                    var n = Path.GetFileName(d);
                    if (n == "Default" || n.StartsWith("Profile ")) yield return (nome, proc, d);
                }
            var opera = R("Opera Software", "Opera Stable");
            if (Directory.Exists(opera)) yield return ("Opera", "opera", opera);
        }

        public static IEnumerable<string> ProfiliFirefox()
        {
            return Pulitore.Figli(R("Mozilla", "Firefox", "Profiles")).Where(Directory.Exists);
        }

        private static IEnumerable<string> FigliPiuVecchiDi(string cartella, double ore)
        {
            var limite = DateTime.Now.AddHours(-ore);
            foreach (var f in Pulitore.Figli(cartella))
            {
                DateTime t;
                try { t = File.GetLastWriteTime(f); } catch { continue; }
                if (t < limite) yield return f;
            }
        }

        private static IEnumerable<string> Esistenti(IEnumerable<string> p) => p.Where(Pulitore.Esiste);

        public static List<Categoria> Tutte()
        {
            string win = Percorsi.Windows;
            var l = new List<Categoria>
            {
                new Categoria
                {
                    Id = "temp", Nome = "File temporanei dell'utente",
                    Descrizione = "File lasciati da installazioni e programmi. Tengo quelli delle ultime 24 ore, che potrebbero servire ancora.",
                    Radici = () => new[] { Percorsi.Temp },
                    Elementi = () => FigliPiuVecchiDi(Percorsi.Temp, 24),
                },
                new Categoria
                {
                    Id = "browser", Nome = "Cache dei browser",
                    Descrizione = "Copie temporanee delle pagine di Chrome, Edge, Brave, Vivaldi, Opera e Firefox. Non tocca cronologia, password e preferiti.",
                    Processi = new[] { "chrome", "msedge", "brave", "vivaldi", "opera", "firefox" },
                    Radici = () => ProfiliChromium().Select(p => p.profilo).Concat(ProfiliFirefox()).Concat(new[] { L("Mozilla", "Firefox", "Profiles") }),
                    Elementi = () => Esistenti(ProfiliChromium().SelectMany(p => new[] { "Cache", "Code Cache", "GPUCache", "Service Worker\\CacheStorage", "Service Worker\\ScriptCache" }
                                                                    .Select(x => Path.Combine(p.profilo, x))))
                        .Concat(Pulitore.Figli(L("Mozilla", "Firefox", "Profiles")).Select(p => Path.Combine(p, "cache2")).Where(Directory.Exists)),
                },
                new Categoria
                {
                    Id = "miniature", Nome = "Cache delle miniature",
                    Descrizione = "Le anteprime delle immagini in Esplora file: Windows le ricrea quando servono. Alcune restano finché Esplora le usa.",
                    Radici = () => new[] { L("Microsoft", "Windows", "Explorer") },
                    Elementi = () => Pulitore.Figli(L("Microsoft", "Windows", "Explorer"))
                        .Where(f => { var n = Path.GetFileName(f).ToLowerInvariant(); return (n.StartsWith("thumbcache_") || n.StartsWith("iconcache_")) && n.EndsWith(".db"); }),
                },
                new Categoria
                {
                    Id = "errori", Nome = "Rapporti di errore e dump",
                    Descrizione = "Rapporti di arresti anomali già inviati o mai serviti. Servono solo per analizzare problemi passati.",
                    Radici = () => new[] { L("Microsoft", "Windows", "WER"), L("CrashDumps") },
                    Elementi = () => Pulitore.Figli(L("Microsoft", "Windows", "WER", "ReportArchive"))
                        .Concat(Pulitore.Figli(L("Microsoft", "Windows", "WER", "ReportQueue")))
                        .Concat(Pulitore.Figli(L("CrashDumps"))),
                },
                new Categoria
                {
                    Id = "app", Nome = "Cache di Teams, Discord, Slack, VS Code, Spotify",
                    Descrizione = "File temporanei delle app di chat e lavoro. Non tocca messaggi, account o impostazioni. Chiudi prima queste app.",
                    Processi = new[] { "Teams", "ms-teams", "Discord", "slack", "Code", "Spotify" },
                    Radici = () => new[] { R("Microsoft", "Teams"), R("discord"), R("Slack"), R("Code"), L("Spotify") },
                    Elementi = () => Esistenti(new[]
                    {
                        R("Microsoft", "Teams", "Cache"), R("Microsoft", "Teams", "Code Cache"), R("Microsoft", "Teams", "GPUCache"),
                        R("Microsoft", "Teams", "Service Worker", "CacheStorage"), R("Microsoft", "Teams", "tmp"),
                        R("discord", "Cache"), R("discord", "Code Cache"), R("discord", "GPUCache"),
                        R("Slack", "Cache"), R("Slack", "Code Cache"), R("Slack", "GPUCache"), R("Slack", "Service Worker", "CacheStorage"),
                        R("Code", "Cache"), R("Code", "CachedData"), R("Code", "CachedExtensionVSIXs"), R("Code", "Code Cache"), R("Code", "GPUCache"),
                        L("Spotify", "Data"),
                    }),
                },
                new Categoria
                {
                    Id = "sviluppo", Nome = "Cache per sviluppatori",
                    Descrizione = "npm, pip, NuGet, Yarn e Gradle: i pacchetti verranno riscaricati quando servono.",
                    Radici = () => new[] { L("npm-cache"), L("pip"), L("NuGet"), L("Yarn"), Path.Combine(Percorsi.Utente, ".gradle") },
                    Elementi = () => Esistenti(new[]
                    {
                        L("npm-cache", "_cacache"), L("pip", "Cache"), L("NuGet", "v3-cache"), L("NuGet", "plugins-cache"), L("Yarn", "Cache"),
                    }).Concat(Pulitore.Figli(Path.Combine(Percorsi.Utente, ".gradle", "caches"))),
                },
                new Categoria
                {
                    Id = "wintemp", Nome = "File temporanei di Windows", RichiedeAdmin = true,
                    Descrizione = "La cartella Temp di sistema. Tengo i file delle ultime 24 ore.",
                    Radici = () => new[] { Path.Combine(win, "Temp") },
                    Elementi = () => FigliPiuVecchiDi(Path.Combine(win, "Temp"), 24),
                },
                new Categoria
                {
                    Id = "update", Nome = "Download di Windows Update", RichiedeAdmin = true,
                    Descrizione = "Pacchetti di aggiornamento già installati. Se un aggiornamento è in corso, Windows riscarica ciò che serve.",
                    Radici = () => new[] { Path.Combine(win, "SoftwareDistribution", "Download") },
                    Elementi = () => Pulitore.Figli(Path.Combine(win, "SoftwareDistribution", "Download")),
                },
                new Categoria
                {
                    Id = "ottimizzazione", Nome = "Cache di Ottimizzazione recapito", RichiedeAdmin = true,
                    Descrizione = "Copie degli aggiornamenti condivise con altri PC: si ricreano da sole.",
                    Radici = () => new[] { Path.Combine(win, "ServiceProfiles", "NetworkService", "AppData", "Local", "Microsoft", "Windows", "DeliveryOptimization", "Cache") },
                    Elementi = () => Pulitore.Figli(Path.Combine(win, "ServiceProfiles", "NetworkService", "AppData", "Local", "Microsoft", "Windows", "DeliveryOptimization", "Cache")),
                },
                new Categoria
                {
                    Id = "errorisistema", Nome = "Rapporti di errore di sistema", RichiedeAdmin = true,
                    Descrizione = "Rapporti di errore comuni a tutti gli utenti.",
                    Radici = () => new[] { Path.Combine(Percorsi.Comune, "Microsoft", "Windows", "WER") },
                    Elementi = () => Pulitore.Figli(Path.Combine(Percorsi.Comune, "Microsoft", "Windows", "WER", "ReportArchive"))
                        .Concat(Pulitore.Figli(Path.Combine(Percorsi.Comune, "Microsoft", "Windows", "WER", "ReportQueue"))),
                },
            };
            return l;
        }

        // ---------------- Privacy ----------------

        public static List<Categoria> Privacy()
        {
            var l = new List<Categoria>();
            foreach (var gruppo in ProfiliChromium().GroupBy(p => p.browser))
            {
                var profili = gruppo.Select(p => p.profilo).ToList();
                var proc = gruppo.First().processo;
                IEnumerable<string> Nomi(params string[] n) => Esistenti(profili.SelectMany(p => n.Select(x => Path.Combine(p, x))));
                l.Add(new Categoria
                {
                    Id = gruppo.Key + ".cronologia", Nome = gruppo.Key + " · Cronologia",
                    Descrizione = "Siti visitati, download e suggerimenti della barra degli indirizzi.",
                    Processi = new[] { proc }, Radici = () => profili,
                    Elementi = () => Nomi("History", "History-journal", "Visited Links", "Top Sites", "Top Sites-journal", "Shortcuts", "Shortcuts-journal"),
                });
                l.Add(new Categoria
                {
                    Id = gruppo.Key + ".cookie", Nome = gruppo.Key + " · Cookie", Consigliata = false,
                    Descrizione = "Ti disconnette dai siti: dovrai rifare l'accesso.",
                    Processi = new[] { proc }, Radici = () => profili,
                    Elementi = () => Nomi("Network\\Cookies", "Network\\Cookies-journal", "Cookies", "Cookies-journal"),
                });
                l.Add(new Categoria
                {
                    Id = gruppo.Key + ".sessioni", Nome = gruppo.Key + " · Schede e sessioni", Consigliata = false,
                    Descrizione = "Le schede aperte e chiuse di recente: al riavvio non verranno riaperte.",
                    Processi = new[] { proc }, Radici = () => profili,
                    Elementi = () => Nomi("Sessions", "Current Session", "Current Tabs", "Last Session", "Last Tabs"),
                });
            }
            var ff = ProfiliFirefox().ToList();
            if (ff.Count > 0)
            {
                IEnumerable<string> Ff(params string[] n) => Esistenti(ff.SelectMany(p => n.Select(x => Path.Combine(p, x))));
                l.Add(new Categoria
                {
                    Id = "firefox.cookie", Nome = "Firefox · Cookie", Consigliata = false, Processi = new[] { "firefox" },
                    Descrizione = "Ti disconnette dai siti. (La cronologia di Firefox sta insieme ai preferiti: per sicurezza non la tocco.)",
                    Radici = () => ff, Elementi = () => Ff("cookies.sqlite", "cookies.sqlite-wal", "cookies.sqlite-shm"),
                });
                l.Add(new Categoria
                {
                    Id = "firefox.moduli", Nome = "Firefox · Dati dei moduli", Processi = new[] { "firefox" },
                    Descrizione = "Testi digitati in passato nei campi dei siti.",
                    Radici = () => ff, Elementi = () => Ff("formhistory.sqlite"),
                });
            }
            var recenti = Path.Combine(Percorsi.AppData, "Microsoft", "Windows", "Recent");
            l.Add(new Categoria
            {
                Id = "recenti", Nome = "Windows · Elementi recenti",
                Descrizione = "L'elenco dei file aperti di recente e le jump list della barra delle applicazioni.",
                Radici = () => new[] { recenti },
                Elementi = () => Pulitore.Figli(recenti).Where(File.Exists)
                    .Concat(Pulitore.Figli(Path.Combine(recenti, "AutomaticDestinations")))
                    .Concat(Pulitore.Figli(Path.Combine(recenti, "CustomDestinations"))),
            });
            return l;
        }
    }
}
