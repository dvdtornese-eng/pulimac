// Motore/Prestazioni.cs
// Letture per il Monitor (CPU, memoria, batteria, programmi) e funzioni del Cestino di Windows.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace PuliPC
{
    internal class Processo
    {
        public int Pid;
        public string Nome;
        public double Cpu;
        public long Memoria;
    }

    internal class LettoreCpu
    {
        [DllImport("kernel32.dll")]
        private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

        private long _idle, _kernel, _user;
        private bool _primo = true;

        /// <summary>Uso della CPU (0-1) dall'ultima lettura.</summary>
        public double Campiona()
        {
            long i, k, u;
            try { if (!GetSystemTimes(out i, out k, out u)) return 0; } catch { return 0; }
            double di = i - _idle, dk = k - _kernel, du = u - _user;
            _idle = i; _kernel = k; _user = u;
            if (_primo) { _primo = false; return 0; }
            var tot = dk + du; // il tempo "kernel" comprende già quello inattivo
            return tot > 0 ? Math.Max(0, Math.Min(1, 1 - di / tot)) : 0;
        }
    }

    internal static class Prestazioni
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct MEMORYSTATUSEX
        {
            public uint dwLength, dwMemoryLoad;
            public ulong ullTotalPhys, ullAvailPhys, ullTotalPageFile, ullAvailPageFile, ullTotalVirtual, ullAvailVirtual, ullAvailExtendedVirtual;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX m);

        [DllImport("kernel32.dll")]
        private static extern ulong GetTickCount64();

        public static (long usata, long totale) Memoria()
        {
            var m = new MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX)) };
            try { if (!GlobalMemoryStatusEx(ref m)) return (0, 0); } catch { return (0, 0); }
            return ((long)(m.ullTotalPhys - m.ullAvailPhys), (long)m.ullTotalPhys);
        }

        public static TimeSpan Acceso
        {
            get { try { return TimeSpan.FromMilliseconds(GetTickCount64()); } catch { return TimeSpan.FromMilliseconds(Environment.TickCount & int.MaxValue); } }
        }

        public static (int percento, bool inCarica)? Batteria()
        {
            PowerStatus p;
            try { p = SystemInformation.PowerStatus; } catch { return null; }
            if ((p.BatteryChargeStatus & BatteryChargeStatus.NoSystemBattery) != 0 || p.BatteryLifePercent > 1.0f) return null;
            return ((int)Math.Round(p.BatteryLifePercent * 100), p.PowerLineStatus == PowerLineStatus.Online);
        }

        public static (long libero, long totale) Disco()
        {
            try
            {
                var d = new DriveInfo(Percorsi.Disco);
                return (d.AvailableFreeSpace, d.TotalSize);
            }
            catch { return (0, 0); }
        }

        // tempo CPU di ogni processo alla lettura precedente
        private static Dictionary<int, TimeSpan> _tempi = new Dictionary<int, TimeSpan>();
        private static DateTime _ultima = DateTime.MinValue;

        /// <summary>I programmi che consumano di più (CPU oppure memoria).</summary>
        public static List<Processo> Processi(bool perMemoria)
        {
            var ora = DateTime.UtcNow;
            double sec = _ultima == DateTime.MinValue ? 0 : (ora - _ultima).TotalSeconds;
            _ultima = ora;
            var nuovi = new Dictionary<int, TimeSpan>();
            var r = new List<Processo>();
            int core = Environment.ProcessorCount;
            foreach (var p in Process.GetProcesses())
            {
                try
                {
                    if (p.Id == 0) continue;
                    var x = new Processo { Pid = p.Id, Nome = p.ProcessName, Memoria = p.WorkingSet64 };
                    try
                    {
                        var t = p.TotalProcessorTime;
                        nuovi[p.Id] = t;
                        if (sec > 0 && _tempi.TryGetValue(p.Id, out var prima))
                            x.Cpu = Math.Max(0, (t - prima).TotalSeconds / sec / core);
                    }
                    catch { }
                    r.Add(x);
                }
                catch { }
                finally { p.Dispose(); }
            }
            _tempi = nuovi;
            // stesso programma con più processi (es. browser): li raggruppo per nome
            var gruppi = r.GroupBy(x => x.Nome, StringComparer.OrdinalIgnoreCase)
                          .Select(g => new Processo { Pid = g.OrderByDescending(x => x.Memoria).First().Pid, Nome = g.Key + (g.Count() > 1 ? " (" + g.Count() + ")" : ""),
                                                      Cpu = g.Sum(x => x.Cpu), Memoria = g.Sum(x => x.Memoria) });
            return (perMemoria ? gruppi.OrderByDescending(x => x.Memoria) : gruppi.OrderByDescending(x => x.Cpu).ThenByDescending(x => x.Memoria))
                   .Where(x => !x.Nome.StartsWith("Idle", StringComparison.OrdinalIgnoreCase)).Take(14).ToList();
        }

        public static string Chiudi(Processo x, bool forzato)
        {
            string nome = x.Nome;
            var par = nome.IndexOf(" (", StringComparison.Ordinal);
            if (par > 0) nome = nome.Substring(0, par);
            int ok = 0, ko = 0;
            foreach (var p in Process.GetProcessesByName(nome))
            {
                try
                {
                    if (!forzato && p.MainWindowHandle != IntPtr.Zero) p.CloseMainWindow(); else p.Kill();
                    ok++;
                }
                catch { ko++; }
                finally { p.Dispose(); }
            }
            Registro.Scrivi((forzato ? "CHIUSURA FORZATA " : "CHIUSURA ") + nome + ": " + ok + " ok, " + ko + " negati");
            if (ok == 0 && ko > 0) return "Windows non permette di chiudere " + nome + " (processo di sistema o di un altro utente).";
            return (forzato ? "Chiusura forzata inviata a " : "Richiesta di chiusura inviata a ") + nome + ".";
        }
    }

    internal static class CestinoWindows
    {
        // shellapi.h usa l'allineamento a 8 byte a 64 bit e a 1 byte a 32 bit: servono due versioni
        [StructLayout(LayoutKind.Sequential, Pack = 8)]
        private struct SHQUERYRBINFO64 { public int cbSize; public long i64Size; public long i64NumItems; }

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct SHQUERYRBINFO32 { public int cbSize; public long i64Size; public long i64NumItems; }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHQueryRecycleBinW")]
        private static extern int SHQueryRecycleBin64(string pszRootPath, ref SHQUERYRBINFO64 info);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHQueryRecycleBinW")]
        private static extern int SHQueryRecycleBin32(string pszRootPath, ref SHQUERYRBINFO32 info);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHEmptyRecycleBin(IntPtr hwnd, string pszRootPath, uint dwFlags);

        public static (long byteTotali, long elementi) Stato()
        {
            try
            {
                if (IntPtr.Size == 8)
                {
                    var i = new SHQUERYRBINFO64 { cbSize = Marshal.SizeOf(typeof(SHQUERYRBINFO64)) };
                    if (SHQueryRecycleBin64(null, ref i) == 0) return (i.i64Size, i.i64NumItems);
                }
                else
                {
                    var i = new SHQUERYRBINFO32 { cbSize = Marshal.SizeOf(typeof(SHQUERYRBINFO32)) };
                    if (SHQueryRecycleBin32(null, ref i) == 0) return (i.i64Size, i.i64NumItems);
                }
            }
            catch { }
            return (-1, -1);
        }

        /// <summary>Svuota il Cestino di tutti i dischi, senza finestre di conferma.</summary>
        public static bool Svuota()
        {
            try
            {
                // SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND
                int r = SHEmptyRecycleBin(IntPtr.Zero, null, 0x1 | 0x2 | 0x4);
                Registro.Scrivi("CESTINO svuotato (" + r + ")");
                return r == 0 || r == unchecked((int)0x8000FFFF); // E_UNEXPECTED = era già vuoto
            }
            catch { return false; }
        }
    }
}
