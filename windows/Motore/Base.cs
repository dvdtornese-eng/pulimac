// Motore/Base.cs
// Le fondamenta: percorsi, registro delle operazioni, lista di esclusione, formattazione,
// calcolo delle dimensioni, cancellazione sicura e spostamento nel Cestino.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;

namespace PuliPC
{
    /// <summary>Un file o una cartella trovata, con la sua dimensione.</summary>
    internal class Voce
    {
        public string Percorso;
        public long Byte;
        public DateTime? Data;
        public string Nota;
        public string Nome => Path.GetFileName(Percorso.TrimEnd('\\')) is string n && n.Length > 0 ? n : Percorso;
        public string Cartella => Path.GetDirectoryName(Percorso.TrimEnd('\\')) ?? "";
    }

    internal static class Percorsi
    {
        public static readonly string Utente = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        public static readonly string AppData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        public static readonly string Locale = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        public static readonly string Comune = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        public static readonly string Windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        public static readonly string Temp = Path.GetTempPath().TrimEnd('\\');

        /// <summary>Il disco dove è installato Windows (di solito C:\).</summary>
        public static string Disco
        {
            get
            {
                try { var r = Path.GetPathRoot(Windows); if (!string.IsNullOrEmpty(r)) return r; } catch { }
                return "C:\\";
            }
        }

        public static string Dati
        {
            get
            {
                var d = Path.Combine(AppData, "PuliPC");
                try { Directory.CreateDirectory(d); } catch { }
                return d;
            }
        }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid rfid, uint flags, IntPtr token, out IntPtr path);

        /// <summary>La cartella Download vera (anche se è stata spostata su un altro disco).</summary>
        public static string Download
        {
            get
            {
                try
                {
                    if (SHGetKnownFolderPath(new Guid("374DE290-123F-4565-9164-39C4925E467B"), 0, IntPtr.Zero, out var p) == 0)
                    {
                        var s = Marshal.PtrToStringUni(p);
                        Marshal.FreeCoTaskMem(p);
                        if (!string.IsNullOrEmpty(s)) return s;
                    }
                }
                catch { }
                return Path.Combine(Utente, "Downloads");
            }
        }

        public static string Normalizza(string p)
        {
            try { return Path.GetFullPath(p).TrimEnd('\\'); } catch { return p.TrimEnd('\\'); }
        }

        /// <summary>Vero se "p" sta DENTRO "radice" (non è la radice stessa).</summary>
        public static bool Dentro(string p, string radice)
        {
            var a = Normalizza(p);
            var r = Normalizza(radice);
            return a.Length > r.Length + 1 && a.StartsWith(r + "\\", StringComparison.OrdinalIgnoreCase);
        }

        public static string Corto(string p)
        {
            if (p.StartsWith(Utente, StringComparison.OrdinalIgnoreCase)) return "%UTENTE%" + p.Substring(Utente.Length);
            return p;
        }
    }

    /// <summary>Registro di tutte le operazioni: %AppData%\PuliPC\PuliPC.log</summary>
    internal static class Registro
    {
        private static readonly object _blocco = new object();
        public static string File => Path.Combine(Percorsi.Dati, "PuliPC.log");

        public static void Scrivi(string testo)
        {
            try
            {
                lock (_blocco)
                    System.IO.File.AppendAllText(File, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + testo + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
        }
    }

    /// <summary>File e cartelle che PuliPC non deve mai toccare (scelti in Impostazioni).</summary>
    internal static class Esclusioni
    {
        private static string File => Path.Combine(Percorsi.Dati, "esclusioni.txt");
        private static List<string> _cache;

        public static List<string> Lista()
        {
            if (_cache != null) return _cache;
            try { _cache = System.IO.File.Exists(File) ? System.IO.File.ReadAllLines(File).Where(x => x.Trim().Length > 0).Select(x => x.Trim()).ToList() : new List<string>(); }
            catch { _cache = new List<string>(); }
            return _cache;
        }

        public static void Salva(IEnumerable<string> l)
        {
            _cache = l.ToList();
            try { System.IO.File.WriteAllLines(File, _cache, Encoding.UTF8); } catch { }
        }

        public static bool Esclusa(string p)
        {
            var n = Percorsi.Normalizza(p);
            foreach (var e in Lista())
            {
                var b = Percorsi.Normalizza(e);
                if (n.Equals(b, StringComparison.OrdinalIgnoreCase) || n.StartsWith(b + "\\", StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }
    }

    internal static class Formato
    {
        private static readonly CultureInfo It = new CultureInfo("it-IT");

        public static string Byte(long b)
        {
            if (b < 1024) return b + " B";
            string[] u = { "KB", "MB", "GB", "TB" };
            double v = b / 1024.0;
            int i = 0;
            while (v >= 1024 && i < u.Length - 1) { v /= 1024; i++; }
            return v.ToString(v < 10 ? "0.0" : "0", It) + " " + u[i];
        }

        public static string Elementi(int n) => n == 1 ? "1 elemento" : n + " elementi";
        public static string Percento(double x) => Math.Round(x * 100) + "%";
        public static string Data(DateTime? d) => d.HasValue ? d.Value.ToString("d MMM yyyy", It) : "";

        public static string Fa(DateTime? d)
        {
            if (!d.HasValue) return "mai";
            var giorni = (DateTime.Now - d.Value).TotalDays;
            if (giorni < 1) return "oggi";
            if (giorni < 2) return "ieri";
            if (giorni < 31) return (int)giorni + " giorni fa";
            if (giorni < 365) return (int)(giorni / 30) + " mesi fa";
            return (int)(giorni / 365) == 1 ? "1 anno fa" : (int)(giorni / 365) + " anni fa";
        }
    }

    /// <summary>Totali della sessione, mostrati nella barra laterale.</summary>
    internal static class Sessione
    {
        public static long Liberati, NelCestino;
        public static event Action Cambiata;
        public static void Aggiorna() => Cambiata?.Invoke();
    }

    internal static class Pulitore
    {
        /// <summary>Dimensione di un file o di una cartella (non segue i collegamenti/junction).</summary>
        public static long Dimensione(string p, CancellationToken stop = default)
        {
            try
            {
                var attr = File.GetAttributes(p);
                if ((attr & FileAttributes.ReparsePoint) != 0) return 0;
                if ((attr & FileAttributes.Directory) == 0) return new FileInfo(p).Length;
            }
            catch { return 0; }
            long tot = 0;
            var pila = new Stack<string>();
            pila.Push(p);
            while (pila.Count > 0)
            {
                if (stop.IsCancellationRequested) break;
                var d = pila.Pop();
                IEnumerable<FileSystemInfo> figli;
                try { figli = new DirectoryInfo(d).EnumerateFileSystemInfos(); }
                catch { continue; }
                try
                {
                    foreach (var f in figli)
                    {
                        try
                        {
                            if ((f.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            if ((f.Attributes & FileAttributes.Directory) != 0) pila.Push(f.FullName);
                            else tot += ((FileInfo)f).Length;
                        }
                        catch { }
                    }
                }
                catch { }
            }
            return tot;
        }

        /// <summary>Figli diretti di una cartella (vuoto se non esiste o non è leggibile).</summary>
        public static IEnumerable<string> Figli(string cartella)
        {
            try { return Directory.Exists(cartella) ? Directory.EnumerateFileSystemEntries(cartella).ToList() : new List<string>(); }
            catch { return new List<string>(); }
        }

        /// <summary>Cancellazione DEFINITIVA, al meglio: se qualcosa è in uso lo salta e cancella il resto.
        /// Non entra mai nei collegamenti (junction/symlink): li rimuove senza toccare la destinazione.</summary>
        public static void EliminaMeglioPossibile(string p)
        {
            FileAttributes attr;
            try { attr = File.GetAttributes(p); } catch { return; }
            try
            {
                if ((attr & FileAttributes.ReparsePoint) != 0)
                {
                    if ((attr & FileAttributes.Directory) != 0) Directory.Delete(p, false); else File.Delete(p);
                    return;
                }
                if ((attr & FileAttributes.Directory) != 0)
                {
                    foreach (var f in Figli(p)) EliminaMeglioPossibile(f);
                    try { Directory.Delete(p, false); } catch { }
                }
                else
                {
                    if ((attr & FileAttributes.ReadOnly) != 0) File.SetAttributes(p, FileAttributes.Normal);
                    File.Delete(p);
                }
            }
            catch { }
        }

        public static bool Esiste(string p) => File.Exists(p) || Directory.Exists(p);

        // ---- Cestino di Windows (recuperabile con "Ripristina") ----
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct SHFILEOPSTRUCT
        {
            public IntPtr hwnd;
            public uint wFunc;
            [MarshalAs(UnmanagedType.LPWStr)] public string pFrom;
            [MarshalAs(UnmanagedType.LPWStr)] public string pTo;
            public ushort fFlags;
            [MarshalAs(UnmanagedType.Bool)] public bool fAnyOperationsAborted;
            public IntPtr hNameMappings;
            [MarshalAs(UnmanagedType.LPWStr)] public string lpszProgressTitle;
        }

        // Su Windows a 32 bit la struttura è "impacchettata" a 1 byte
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode, Pack = 1)]
        private struct SHFILEOPSTRUCT32
        {
            public IntPtr hwnd;
            public uint wFunc;
            [MarshalAs(UnmanagedType.LPWStr)] public string pFrom;
            [MarshalAs(UnmanagedType.LPWStr)] public string pTo;
            public ushort fFlags;
            [MarshalAs(UnmanagedType.Bool)] public bool fAnyOperationsAborted;
            public IntPtr hNameMappings;
            [MarshalAs(UnmanagedType.LPWStr)] public string lpszProgressTitle;
        }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHFileOperationW")]
        private static extern int SHFileOperation(ref SHFILEOPSTRUCT op);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHFileOperationW")]
        private static extern int SHFileOperation32(ref SHFILEOPSTRUCT32 op);

        /// <summary>Sposta nel Cestino. Restituisce true se l'elemento non c'è più al suo posto.</summary>
        public static bool Cestina(string p)
        {
            if (!Sicurezza.Cestinabile(p))
            {
                Registro.Scrivi("RIFIUTATO (percorso protetto) " + p);
                return false;
            }
            try
            {
                // FO_DELETE con FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_NOERRORUI | FOF_SILENT
                const ushort opzioni = 0x40 | 0x10 | 0x400 | 0x4;
                var da = Percorsi.Normalizza(p) + "\0\0";
                if (IntPtr.Size == 8)
                {
                    var op = new SHFILEOPSTRUCT { wFunc = 3, pFrom = da, fFlags = opzioni };
                    SHFileOperation(ref op);
                }
                else
                {
                    var op = new SHFILEOPSTRUCT32 { wFunc = 3, pFrom = da, fFlags = opzioni };
                    SHFileOperation32(ref op);
                }
            }
            catch (Exception ex) { Registro.Scrivi("ERRORE Cestino " + p + ": " + ex.Message); }
            bool ok = !Esiste(p);
            Registro.Scrivi((ok ? "NEL CESTINO " : "NON SPOSTATO ") + p);
            return ok;
        }

        /// <summary>Sposta nel Cestino un gruppo di voci e aggiorna i totali della sessione.</summary>
        public static (List<Voce> spostate, int nonSpostate) CestinaTutte(IEnumerable<Voce> voci)
        {
            var ok = new List<Voce>();
            int ko = 0;
            foreach (var v in voci)
            {
                if (Cestina(v.Percorso)) { ok.Add(v); Sessione.NelCestino += v.Byte; } else ko++;
            }
            return (ok, ko);
        }
    }

    /// <summary>Limiti che valgono SEMPRE, qualunque cosa chieda il resto del programma.</summary>
    internal static class Sicurezza
    {
        private static readonly string[] Vietati =
        {
            Percorsi.Utente, Percorsi.AppData, Percorsi.Locale, Percorsi.Comune, Percorsi.Windows,
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
            Environment.GetFolderPath(Environment.SpecialFolder.Desktop),
            Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
            Environment.GetFolderPath(Environment.SpecialFolder.MyMusic),
            Environment.GetFolderPath(Environment.SpecialFolder.MyVideos),
            Path.Combine(Percorsi.Utente, "Downloads"),
            Path.Combine(Percorsi.Utente, "OneDrive"),
        };

        /// <summary>Spostamento nel Cestino: vietato su dischi interi, cartelle principali e Windows.</summary>
        public static bool Cestinabile(string p)
        {
            if (string.IsNullOrWhiteSpace(p) || Esclusioni.Esclusa(p)) return false;
            var n = Percorsi.Normalizza(p);
            if (n.Length <= 3) return false; // C:\
            foreach (var v in Vietati)
                if (!string.IsNullOrEmpty(v) && n.Equals(Percorsi.Normalizza(v), StringComparison.OrdinalIgnoreCase)) return false;
            if (n.Equals(Percorsi.Download, StringComparison.OrdinalIgnoreCase)) return false;
            if (Percorsi.Dentro(n, Percorsi.Windows) || n.Equals(Percorsi.Windows, StringComparison.OrdinalIgnoreCase)) return false;
            if (n.IndexOf("\\$Recycle.Bin", StringComparison.OrdinalIgnoreCase) >= 0) return false;
            if (n.StartsWith(Percorsi.Dati, StringComparison.OrdinalIgnoreCase)) return false;
            var padre = Path.GetDirectoryName(n);
            // le cartelle di primo livello dentro AppData e simili (Roaming, Local…) restano dove sono
            if (padre != null && (padre.Equals(Percorsi.Utente, StringComparison.OrdinalIgnoreCase)
                                  || padre.Equals(Path.GetDirectoryName(Percorsi.AppData), StringComparison.OrdinalIgnoreCase)))
            {
                var nome = Path.GetFileName(n);
                if (nome.Equals("AppData", StringComparison.OrdinalIgnoreCase) || nome.StartsWith("NTUSER", StringComparison.OrdinalIgnoreCase)) return false;
            }
            return true;
        }

        /// <summary>Cancellazione DEFINITIVA: solo dentro una delle radici indicate (mai la radice stessa).</summary>
        public static bool Eliminabile(string p, IEnumerable<string> radici)
        {
            if (string.IsNullOrWhiteSpace(p) || Esclusioni.Esclusa(p)) return false;
            return radici.Any(r => !string.IsNullOrEmpty(r) && Percorsi.Dentro(p, r));
        }
    }

    internal static class Sistema
    {
        public static readonly bool Amministratore = Calcola();

        private static bool Calcola()
        {
            try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); }
            catch { return false; }
        }

        /// <summary>Riapre PuliPC chiedendo i permessi di amministratore (finestra di Controllo account).</summary>
        public static bool RiavviaComeAmministratore()
        {
            try
            {
                Process.Start(new ProcessStartInfo(Process.GetCurrentProcess().MainModule.FileName) { UseShellExecute = true, Verb = "runas" });
                return true;
            }
            catch { return false; } // l'utente ha detto no
        }

        /// <summary>Esegue un comando e ne restituisce l'uscita (senza finestra).</summary>
        public static (int stato, string uscita) Esegui(string file, string argomenti, int timeoutMs = 120000)
        {
            try
            {
                var psi = new ProcessStartInfo(file, argomenti)
                {
                    UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true,
                    StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
                };
                using (var p = Process.Start(psi))
                {
                    var sb = new StringBuilder();
                    p.OutputDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                    p.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                    p.BeginOutputReadLine();
                    p.BeginErrorReadLine();
                    if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } return (-2, sb.ToString()); }
                    p.WaitForExit();
                    return (p.ExitCode, sb.ToString());
                }
            }
            catch (Exception ex) { return (-1, ex.Message); }
        }

        /// <summary>Apre un comando in una finestra del Prompt dei comandi visibile (eventualmente come amministratore).</summary>
        public static bool ApriConsole(string comandi, bool amministratore)
        {
            try
            {
                Process.Start(new ProcessStartInfo("cmd.exe", "/k " + comandi)
                {
                    UseShellExecute = true, Verb = amministratore ? "runas" : "",
                });
                return true;
            }
            catch { return false; }
        }

        public static void Apri(string indirizzo)
        {
            try { Process.Start(new ProcessStartInfo(indirizzo) { UseShellExecute = true }); } catch { }
        }

        public static void MostraInEsplora(string p)
        {
            try { Process.Start("explorer.exe", "/select,\"" + p + "\""); } catch { }
        }
    }
}
