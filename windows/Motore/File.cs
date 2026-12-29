// Motore/File.cs
// Ricerca dei file grandi, dei download vecchi e dei duplicati (con impronta SHA-256).
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Threading;

namespace PuliPC
{
    internal class GruppoDuplicati
    {
        public string Impronta;
        public long Byte;
        public List<Voce> File = new List<Voce>();
        public long Spreco => Byte * Math.Max(0, File.Count - 1);
    }

    internal static class CercaFile
    {
        /// <summary>Cammina tra i file di una cartella saltando collegamenti, file di sistema e (se chiesto) AppData.</summary>
        public static IEnumerable<FileInfo> Cammina(string radice, bool saltaAppData, CancellationToken stop, Action<int> progresso = null)
        {
            var pila = new Stack<string>();
            pila.Push(radice);
            int n = 0;
            var appData = Path.Combine(Percorsi.Utente, "AppData");
            while (pila.Count > 0)
            {
                if (stop.IsCancellationRequested) yield break;
                var d = pila.Pop();
                if (Esclusioni.Esclusa(d)) continue;
                List<FileSystemInfo> figli;
                try { figli = new DirectoryInfo(d).EnumerateFileSystemInfos().ToList(); }
                catch { continue; }
                foreach (var f in figli)
                {
                    FileAttributes a;
                    try { a = f.Attributes; } catch { continue; }
                    if ((a & FileAttributes.ReparsePoint) != 0) continue;
                    if ((a & FileAttributes.Directory) != 0)
                    {
                        var nome = f.Name;
                        if ((a & FileAttributes.System) != 0 || nome.StartsWith("$") || nome == "node_modules" || nome == ".git") continue;
                        if (saltaAppData && f.FullName.Equals(appData, StringComparison.OrdinalIgnoreCase)) continue;
                        pila.Push(f.FullName);
                        continue;
                    }
                    if ((a & FileAttributes.System) != 0) continue;
                    // file solo su OneDrive (non scaricati): li salto per non farli scaricare
                    if ((a & (FileAttributes)0x400000) != 0 || (a & FileAttributes.Offline) != 0) continue;
                    n++;
                    if (progresso != null && n % 2000 == 0) progresso(n);
                    yield return (FileInfo)f;
                }
            }
            progresso?.Invoke(n);
        }

        public static List<Voce> Grandi(long sogliaByte, CancellationToken stop, Action<int> progresso)
        {
            var r = new List<Voce>();
            foreach (var f in Cammina(Percorsi.Utente, true, stop, progresso))
            {
                long len;
                try { len = f.Length; } catch { continue; }
                if (len >= sogliaByte && !Esclusioni.Esclusa(f.FullName))
                {
                    DateTime? t = null;
                    try { t = f.LastWriteTime; } catch { }
                    r.Add(new Voce { Percorso = f.FullName, Byte = len, Data = t });
                }
            }
            return r.OrderByDescending(v => v.Byte).Take(500).ToList();
        }

        public static (List<Voce> elenco, string errore) DownloadVecchi(int giorni)
        {
            var dl = Percorsi.Download;
            if (!Directory.Exists(dl)) return (new List<Voce>(), "La cartella Download non esiste.");
            var limite = DateTime.Now.AddDays(-giorni);
            var r = new List<Voce>();
            foreach (var p in Pulitore.Figli(dl))
            {
                try
                {
                    var a = File.GetAttributes(p);
                    if ((a & (FileAttributes.Hidden | FileAttributes.System)) != 0 || Esclusioni.Esclusa(p)) continue;
                    // la data di creazione nella cartella Download è il momento in cui il file è arrivato
                    var t = File.GetCreationTime(p);
                    var m = File.GetLastWriteTime(p);
                    var data = t > m ? t : m;
                    if (data < limite) r.Add(new Voce { Percorso = p, Byte = Pulitore.Dimensione(p), Data = data });
                }
                catch { }
            }
            return (r.OrderByDescending(v => v.Byte).ToList(), null);
        }

        private static string Impronta(string file, long limite)
        {
            try
            {
                using (var sha = SHA256.Create())
                using (var fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 16))
                {
                    var buf = new byte[1 << 20];
                    long letti = 0;
                    int n;
                    while ((n = fs.Read(buf, 0, (int)Math.Min(buf.Length, limite > 0 ? limite - letti : buf.Length))) > 0)
                    {
                        sha.TransformBlock(buf, 0, n, null, 0);
                        letti += n;
                        if (limite > 0 && letti >= limite) break;
                    }
                    sha.TransformFinalBlock(new byte[0], 0, 0);
                    return BitConverter.ToString(sha.Hash).Replace("-", "");
                }
            }
            catch { return null; }
        }

        public static List<GruppoDuplicati> Duplicati(string cartella, long minimo, CancellationToken stop, Action<string> fase)
        {
            var perDim = new Dictionary<long, List<FileInfo>>();
            foreach (var f in Cammina(cartella, true, stop, n => fase("Esaminati " + n + " file…")))
            {
                long len;
                try { len = f.Length; } catch { continue; }
                if (len < minimo) continue;
                if (!perDim.TryGetValue(len, out var l)) perDim[len] = l = new List<FileInfo>();
                l.Add(f);
            }
            var candidati = perDim.Where(x => x.Value.Count > 1).ToList();
            int totale = candidati.Sum(x => x.Value.Count), fatti = 0;
            var gruppi = new List<GruppoDuplicati>();
            foreach (var c in candidati)
            {
                if (stop.IsCancellationRequested) return new List<GruppoDuplicati>();
                // 1) confronto veloce sui primi 64 KB, 2) confronto completo solo dove serve
                var rapidi = new Dictionary<string, List<FileInfo>>();
                foreach (var f in c.Value)
                {
                    var h = Impronta(f.FullName, 65536);
                    fatti++;
                    if (fatti % 25 == 0) fase("Confronto i contenuti: " + fatti + " di " + totale + "…");
                    if (h == null) continue;
                    if (!rapidi.TryGetValue(h, out var l)) rapidi[h] = l = new List<FileInfo>();
                    l.Add(f);
                }
                foreach (var g in rapidi.Values.Where(x => x.Count > 1))
                {
                    var completi = new Dictionary<string, List<FileInfo>>();
                    foreach (var f in g)
                    {
                        if (stop.IsCancellationRequested) return new List<GruppoDuplicati>();
                        var h = c.Key <= 65536 ? Impronta(f.FullName, 65536) : Impronta(f.FullName, 0);
                        if (h == null) continue;
                        if (!completi.TryGetValue(h, out var l)) completi[h] = l = new List<FileInfo>();
                        l.Add(f);
                    }
                    foreach (var kv in completi.Where(x => x.Value.Count > 1))
                    {
                        var gd = new GruppoDuplicati { Impronta = kv.Key, Byte = c.Key };
                        foreach (var f in kv.Value)
                        {
                            DateTime? t = null;
                            try { t = f.CreationTime < f.LastWriteTime ? f.CreationTime : f.LastWriteTime; } catch { }
                            gd.File.Add(new Voce { Percorso = f.FullName, Byte = c.Key, Data = t });
                        }
                        gd.File.Sort((a, b) => (a.Data ?? DateTime.MaxValue).CompareTo(b.Data ?? DateTime.MaxValue));
                        gruppi.Add(gd);
                    }
                }
            }
            return gruppi.OrderByDescending(g => g.Spreco).ToList();
        }
    }
}
