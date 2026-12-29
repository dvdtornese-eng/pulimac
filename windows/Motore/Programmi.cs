// Motore/Programmi.cs
// Programmi installati (dal registro di Windows), disinstallazione con il programma
// di disinstallazione di ciascuno, ricerca degli avanzi e aggiornamenti con winget.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using Microsoft.Win32;

namespace PuliPC
{
    internal class Programma
    {
        public string Nome, Editore, Versione, Disinstalla, Cartella, Chiave;
        public long Byte;
        public DateTime? Installato;
        public bool PerUtente;
    }

    internal static class Programmi
    {
        public static List<Programma> Elenco()
        {
            var r = new Dictionary<string, Programma>(StringComparer.OrdinalIgnoreCase);
            var fonti = new[]
            {
                (RegistryHive.LocalMachine, RegistryView.Registry64, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"),
                (RegistryHive.LocalMachine, RegistryView.Registry32, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"),
                (RegistryHive.CurrentUser, RegistryView.Registry64, @"Software\Microsoft\Windows\CurrentVersion\Uninstall"),
            };
            foreach (var (hive, vista, percorso) in fonti)
            {
                try
                {
                    using (var b = RegistryKey.OpenBaseKey(hive, vista))
                    using (var k = b.OpenSubKey(percorso))
                    {
                        if (k == null) continue;
                        foreach (var sub in k.GetSubKeyNames())
                        {
                            try
                            {
                                using (var s = k.OpenSubKey(sub))
                                {
                                    var nome = s?.GetValue("DisplayName") as string;
                                    if (string.IsNullOrWhiteSpace(nome)) continue;
                                    if (Convert.ToInt32(s.GetValue("SystemComponent") ?? 0) == 1) continue;
                                    if (s.GetValue("ParentKeyName") != null) continue;
                                    var tipo = s.GetValue("ReleaseType") as string;
                                    if (tipo != null && (tipo.Contains("Update") || tipo == "Hotfix")) continue;
                                    var dis = s.GetValue("UninstallString") as string;
                                    if (string.IsNullOrWhiteSpace(dis)) continue;
                                    var p = new Programma
                                    {
                                        Nome = nome.Trim(), Editore = (s.GetValue("Publisher") as string)?.Trim(), Versione = s.GetValue("DisplayVersion") as string,
                                        Disinstalla = dis, Cartella = s.GetValue("InstallLocation") as string, Chiave = hive + "\\" + percorso + "\\" + sub,
                                        PerUtente = hive == RegistryHive.CurrentUser,
                                    };
                                    var kb = s.GetValue("EstimatedSize");
                                    if (kb is int i) p.Byte = (long)i * 1024;
                                    var data = s.GetValue("InstallDate") as string;
                                    if (data != null && DateTime.TryParseExact(data, "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)) p.Installato = d;
                                    var chiave = p.Nome + "|" + p.Versione;
                                    if (!r.ContainsKey(chiave)) r[chiave] = p;
                                }
                            }
                            catch { }
                        }
                    }
                }
                catch { }
            }
            return r.Values.OrderBy(p => p.Nome, StringComparer.CurrentCultureIgnoreCase).ToList();
        }

        /// <summary>
        /// Il comando di un programma installato solo per l'utente sta in una parte del registro che qualunque programma può
        /// riscrivere: con PuliPC aperto come amministratore non si esegue, altrimenti girerebbe con gli stessi permessi.
        /// </summary>
        public static bool SoloDaImpostazioni(Programma p) => p.PerUtente && Sistema.Amministratore;

        /// <summary>Avvia il programma di disinstallazione del programma (Windows può chiedere conferma).</summary>
        public static bool AvviaDisinstallazione(Programma p)
        {
            if (SoloDaImpostazioni(p)) return false;
            var c = Environment.ExpandEnvironmentVariables(p.Disinstalla.Trim());
            string file, argomenti;
            if (c.IndexOf("msiexec", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                file = "msiexec.exe";
                var i = c.IndexOf('/');
                argomenti = i >= 0 ? c.Substring(i) : "";
                argomenti = argomenti.Replace("/I{", "/X{").Replace("/i{", "/X{");
            }
            else
            {
                file = Protezione.EseguibileDa(c);
                argomenti = c.StartsWith("\"") ? c.Substring(Math.Min(c.Length, file.Length + 2)) : c.Substring(Math.Min(c.Length, file.Length));
            }
            try
            {
                using (var proc = Process.Start(new ProcessStartInfo(file, argomenti.Trim()) { UseShellExecute = true }))
                    proc?.WaitForExit();
                Registro.Scrivi("DISINSTALLAZIONE avviata: " + p.Nome);
                return true;
            }
            catch (Exception ex)
            {
                Registro.Scrivi("ERRORE disinstallazione " + p.Nome + ": " + ex.Message);
                return false;
            }
        }

        public static bool AncoraInstallato(Programma p) => Elenco().Any(x => x.Nome == p.Nome);

        /// <summary>Cartelle che portano il nome del programma rimaste dopo la disinstallazione.</summary>
        public static List<Voce> Avanzi(Programma p)
        {
            var nomi = new List<string> { p.Nome };
            // "Pippo 2.3 (64-bit)" → anche "Pippo"
            var semplice = new string(p.Nome.TakeWhile(ch => !char.IsDigit(ch) && ch != '(').ToArray()).Trim();
            if (semplice.Length >= 4 && !nomi.Contains(semplice)) nomi.Add(semplice);
            var basi = new[]
            {
                Percorsi.AppData, Percorsi.Locale, Percorsi.Comune,
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            }.Where(x => !string.IsNullOrEmpty(x)).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
            var candidati = new List<string>();
            foreach (var b in basi)
            {
                foreach (var n in nomi)
                {
                    candidati.Add(Path.Combine(b, n));
                    if (!string.IsNullOrWhiteSpace(p.Editore)) candidati.Add(Path.Combine(b, p.Editore, n));
                }
            }
            if (!string.IsNullOrWhiteSpace(p.Cartella)) candidati.Add(p.Cartella.Trim('"'));
            var r = new List<Voce>();
            foreach (var c in candidati.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                try
                {
                    if (!Directory.Exists(c) || !Sicurezza.Cestinabile(c)) continue;
                    // mai le cartelle di base o quelle condivise da tutto l'editore
                    if (basi.Any(b => Percorsi.Normalizza(b).Equals(Percorsi.Normalizza(c), StringComparison.OrdinalIgnoreCase))) continue;
                    r.Add(new Voce { Percorso = c, Byte = Pulitore.Dimensione(c) });
                }
                catch { }
            }
            return r;
        }
    }

    internal class Aggiornabile
    {
        public string Nome, Id, Versione, Disponibile;
    }

    internal static class Winget
    {
        public static string Percorso
        {
            get
            {
                var p = Path.Combine(Percorsi.Locale, "Microsoft", "WindowsApps", "winget.exe");
                return File.Exists(p) ? p : "winget";
            }
        }

        public static bool Presente => File.Exists(Path.Combine(Percorsi.Locale, "Microsoft", "WindowsApps", "winget.exe"));

        /// <summary>Elenco dei programmi da aggiornare. Se l'uscita non si riesce a leggere, "grezzo" contiene il testo.</summary>
        public static (List<Aggiornabile> elenco, string grezzo) Elenco()
        {
            var (stato, uscita) = Sistema.Esegui(Percorso, "upgrade --include-unknown --accept-source-agreements --disable-interactivity", 180000);
            var righe = uscita.Replace("\r", "\n").Split('\n').Select(Pulisci).ToList();
            int sep = righe.FindIndex(x => x.Length > 10 && x.Trim().All(ch => ch == '-' || ch == '─'));
            if (sep < 1) return (new List<Aggiornabile>(), uscita);
            var intest = righe[sep - 1];
            var inizi = new List<int>();
            for (int i = 0; i < intest.Length; i++)
                if (intest[i] != ' ' && (i == 0 || intest[i - 1] == ' ')) inizi.Add(i);
            if (inizi.Count < 4) return (new List<Aggiornabile>(), uscita);
            var r = new List<Aggiornabile>();
            for (int i = sep + 1; i < righe.Count; i++)
            {
                var x = righe[i];
                if (x.Trim().Length == 0) continue;
                if (x.Length < inizi[3]) break; // fine della tabella ("N aggiornamenti disponibili")
                string Col(int c) => c + 1 < inizi.Count
                    ? (x.Length > inizi[c] ? x.Substring(inizi[c], Math.Min(inizi[c + 1], x.Length) - inizi[c]).Trim() : "")
                    : (x.Length > inizi[c] ? x.Substring(inizi[c]).Trim() : "");
                var a = new Aggiornabile { Nome = Col(0), Id = Col(1), Versione = Col(2), Disponibile = Col(3) };
                if (a.Id.Length > 0 && !a.Id.Contains(" ")) r.Add(a);
            }
            return (r, uscita);
        }

        // toglie i caratteri della "rotella" che winget stampa mentre lavora
        private static string Pulisci(string s)
        {
            var sb = new StringBuilder();
            foreach (var ch in s) if (ch >= ' ' || ch == '\t') sb.Append(ch);
            var t = sb.ToString();
            int k = 0;
            while (k < t.Length && (t[k] == '-' || t[k] == '\\' || t[k] == '|' || t[k] == '/') && k + 1 < t.Length && t[k + 1] == ' ') k += 2;
            return t.Substring(k).TrimEnd();
        }
    }
}
