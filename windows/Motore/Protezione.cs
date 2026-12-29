// Motore/Protezione.cs
// Controllo sicurezza (antivirus, firewall, UAC, SmartScreen, Secure Boot, aggiornamenti…)
// e programmi che partono all'avvio, con firma digitale e attivazione/disattivazione.
// Non è un antivirus: Windows ha già Microsoft Defender. Qui si controlla e si segnala.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Security.Cryptography.X509Certificates;
using Microsoft.Win32;

namespace PuliPC
{
    internal enum Livello { Ok, Avviso, Info }

    internal class Controllo
    {
        public string Titolo, Dettaglio, Azione; // Azione = indirizzo da aprire (ms-settings:… o windowsdefender:…)
        public Livello Livello;
    }

    internal class ElementoAvvio
    {
        public string Nome, Comando, Eseguibile, Origine, Editore, Firmatario;
        public bool Attivo = true, Esiste = true, Firmato, Adware, SoloAdmin;
        public List<string> Motivi = new List<string>();
        // dove si trova e dove Windows ricorda se è attivo
        public RegistryHive Hive;
        public string ChiaveRun, ChiaveApprovato, NomeValore, FileCollegamento;
        public bool Sospetto => Adware || Motivi.Count > 0;
    }

    internal static class Protezione
    {
        private static object Wmi(string ambito, string query, string proprieta)
        {
            try
            {
                using (var s = new ManagementObjectSearcher(ambito, query))
                    foreach (ManagementObject o in s.Get())
                        return o[proprieta];
            }
            catch { }
            return null;
        }

        private static List<ManagementObject> WmiTutti(string ambito, string query)
        {
            var l = new List<ManagementObject>();
            try
            {
                using (var s = new ManagementObjectSearcher(ambito, query))
                    foreach (ManagementObject o in s.Get()) l.Add(o);
            }
            catch { }
            return l;
        }

        private static object Reg(RegistryHive hive, string chiave, string valore)
        {
            try
            {
                using (var b = RegistryKey.OpenBaseKey(hive, RegistryView.Registry64))
                using (var k = b.OpenSubKey(chiave))
                    return k?.GetValue(valore);
            }
            catch { return null; }
        }

        private static int? RegInt(RegistryHive h, string c, string v)
        {
            var o = Reg(h, c, v);
            if (o is int i) return i;
            if (o is string s && int.TryParse(s, out var j)) return j;
            return null;
        }

        public static List<Controllo> Controlli()
        {
            var r = new List<Controllo>();

            // ---- Antivirus (Centro sicurezza di Windows) ----
            var av = WmiTutti(@"root\SecurityCenter2", "SELECT displayName, productState FROM AntiVirusProduct");
            if (av.Count == 0)
            {
                r.Add(new Controllo { Titolo = "Antivirus", Livello = Livello.Avviso, Dettaglio = "Nessun antivirus risulta attivo.", Azione = "windowsdefender:" });
            }
            else
            {
                var attivi = new List<string>();
                var vecchi = new List<string>();
                foreach (var a in av)
                {
                    var nome = a["displayName"]?.ToString() ?? "Antivirus";
                    var stato = Convert.ToInt32(a["productState"] ?? 0);
                    var hex = stato.ToString("X6");
                    bool acceso = hex.Substring(2, 2) == "10" || hex.Substring(2, 2) == "11";
                    bool aggiornato = hex.Substring(4, 2) == "00";
                    if (acceso) attivi.Add(nome);
                    if (acceso && !aggiornato) vecchi.Add(nome);
                }
                if (attivi.Count == 0)
                    r.Add(new Controllo { Titolo = "Antivirus", Livello = Livello.Avviso, Dettaglio = "Antivirus installato ma spento.", Azione = "windowsdefender:" });
                else if (vecchi.Count > 0)
                    r.Add(new Controllo { Titolo = "Antivirus", Livello = Livello.Avviso, Dettaglio = string.Join(", ", vecchi) + ": le definizioni non sono aggiornate.", Azione = "windowsdefender:" });
                else
                    r.Add(new Controllo { Titolo = "Antivirus", Livello = Livello.Ok, Dettaglio = "Attivo e aggiornato: " + string.Join(", ", attivi) + "." });
            }

            // ---- Microsoft Defender: protezione in tempo reale ----
            var tempoReale = Wmi(@"root\Microsoft\Windows\Defender", "SELECT RealTimeProtectionEnabled FROM MSFT_MpComputerStatus", "RealTimeProtectionEnabled");
            if (tempoReale is bool tr && av.Any(a => (a["displayName"]?.ToString() ?? "").IndexOf("Defender", StringComparison.OrdinalIgnoreCase) >= 0))
            {
                r.Add(tr
                    ? new Controllo { Titolo = "Protezione in tempo reale", Livello = Livello.Ok, Dettaglio = "Microsoft Defender controlla i file mentre li usi." }
                    : new Controllo { Titolo = "Protezione in tempo reale", Livello = Livello.Avviso, Dettaglio = "È spenta: i file non vengono controllati mentre li apri.", Azione = "windowsdefender://threat" });
            }

            // ---- Firewall ----
            var profili = new[] { ("DomainProfile", "dominio"), ("StandardProfile", "privata"), ("PublicProfile", "pubblica") };
            var spenti = profili.Where(p => RegInt(RegistryHive.LocalMachine,
                @"SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\" + p.Item1, "EnableFirewall") == 0).Select(p => p.Item2).ToList();
            var fwTerzi = WmiTutti(@"root\SecurityCenter2", "SELECT displayName FROM FirewallProduct").Select(o => o["displayName"]?.ToString()).Where(x => x != null).ToList();
            if (spenti.Count == 0)
                r.Add(new Controllo { Titolo = "Firewall", Livello = Livello.Ok, Dettaglio = "Attivo su tutte le reti." });
            else if (fwTerzi.Count > 0)
                r.Add(new Controllo { Titolo = "Firewall", Livello = Livello.Info, Dettaglio = "Il firewall di Windows è spento sulla rete " + string.Join(", ", spenti) + ", ma c'è " + string.Join(", ", fwTerzi) + "." });
            else
                r.Add(new Controllo { Titolo = "Firewall", Livello = Livello.Avviso, Dettaglio = "Spento sulla rete " + string.Join(", ", spenti) + ". Riaccendilo, soprattutto sulle reti pubbliche.", Azione = "windowsdefender://network" });

            // ---- Controllo account utente (UAC) ----
            var lua = RegInt(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "EnableLUA");
            var consenso = RegInt(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "ConsentPromptBehaviorAdmin");
            if (lua == 0)
                r.Add(new Controllo { Titolo = "Controllo dell'account utente", Livello = Livello.Avviso, Dettaglio = "Disattivato: i programmi possono modificare il sistema senza chiedere.", Azione = "UserAccountControlSettings.exe" });
            else if (consenso == 0)
                r.Add(new Controllo { Titolo = "Controllo dell'account utente", Livello = Livello.Avviso, Dettaglio = "Impostato su \"Non notificare mai\".", Azione = "UserAccountControlSettings.exe" });
            else
                r.Add(new Controllo { Titolo = "Controllo dell'account utente", Livello = Livello.Ok, Dettaglio = "Attivo: Windows chiede conferma prima delle modifiche importanti." });

            // ---- SmartScreen ----
            var ss = Reg(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer", "SmartScreenEnabled") as string;
            var ssPolicy = RegInt(RegistryHive.LocalMachine, @"SOFTWARE\Policies\Microsoft\Windows\System", "EnableSmartScreen");
            if (string.Equals(ss, "Off", StringComparison.OrdinalIgnoreCase) || ssPolicy == 0)
                r.Add(new Controllo { Titolo = "SmartScreen", Livello = Livello.Avviso, Dettaglio = "Disattivato: i file scaricati non vengono controllati.", Azione = "windowsdefender://appbrowser" });
            else
                r.Add(new Controllo { Titolo = "SmartScreen", Livello = Livello.Ok, Dettaglio = "Attivo: avvisa prima di aprire file e siti sospetti." });

            // ---- Avvio protetto ----
            var sb = RegInt(RegistryHive.LocalMachine, @"SYSTEM\CurrentControlSet\Control\SecureBoot\State", "UEFISecureBootEnabled");
            if (sb == 1) r.Add(new Controllo { Titolo = "Avvio protetto (Secure Boot)", Livello = Livello.Ok, Dettaglio = "Attivo: all'accensione si carica solo software firmato." });
            else if (sb == 0) r.Add(new Controllo { Titolo = "Avvio protetto (Secure Boot)", Livello = Livello.Info, Dettaglio = "Disattivato nel BIOS/UEFI. È richiesto da Windows 11." });

            // ---- BitLocker (solo come amministratore) ----
            if (Sistema.Amministratore)
            {
                var prot = Wmi(@"root\CIMV2\Security\MicrosoftVolumeEncryption",
                               "SELECT ProtectionStatus FROM Win32_EncryptableVolume WHERE DriveLetter='" + Percorsi.Disco.TrimEnd('\\') + "'", "ProtectionStatus");
                if (prot != null)
                {
                    bool on = Convert.ToInt32(prot) == 1;
                    r.Add(on
                        ? new Controllo { Titolo = "Crittografia del disco (BitLocker)", Livello = Livello.Ok, Dettaglio = "Attiva: se perdi il PC i dati restano illeggibili." }
                        : new Controllo { Titolo = "Crittografia del disco (BitLocker)", Livello = Livello.Info, Dettaglio = "Non attiva sul disco di sistema.", Azione = "ms-settings:deviceencryption" });
                }
            }
            else
            {
                r.Add(new Controllo { Titolo = "Crittografia del disco (BitLocker)", Livello = Livello.Info, Dettaglio = "Per controllarla avvia PuliPC come amministratore (Impostazioni)." });
            }

            // ---- Aggiornamenti di Windows ----
            DateTime? ultimo = null;
            foreach (var q in WmiTutti(@"root\CIMV2", "SELECT InstalledOn FROM Win32_QuickFixEngineering"))
            {
                var s = q["InstalledOn"]?.ToString();
                if (DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ||
                    DateTime.TryParse(s, CultureInfo.CurrentCulture, DateTimeStyles.None, out d))
                    if (d <= DateTime.Now.AddDays(1) && (!ultimo.HasValue || d > ultimo)) ultimo = d;
            }
            if (ultimo.HasValue)
            {
                var giorni = (DateTime.Now - ultimo.Value).TotalDays;
                r.Add(giorni > 45
                    ? new Controllo { Titolo = "Aggiornamenti di Windows", Livello = Livello.Avviso, Dettaglio = "L'ultimo aggiornamento è stato installato " + Formato.Fa(ultimo) + ".", Azione = "ms-settings:windowsupdate" }
                    : new Controllo { Titolo = "Aggiornamenti di Windows", Livello = Livello.Ok, Dettaglio = "Ultimo aggiornamento installato " + Formato.Fa(ultimo) + "." });
            }

            // ---- Accesso automatico, Desktop remoto, Guest ----
            if ((Reg(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon", "AutoAdminLogon") as string) == "1")
                r.Add(new Controllo { Titolo = "Accesso automatico", Livello = Livello.Avviso, Dettaglio = "Il PC si apre senza password: chiunque lo accenda entra nel tuo account.", Azione = "netplwiz" });
            else
                r.Add(new Controllo { Titolo = "Accesso automatico", Livello = Livello.Ok, Dettaglio = "Disattivato: all'accensione serve la password o il PIN." });

            if (RegInt(RegistryHive.LocalMachine, @"SYSTEM\CurrentControlSet\Control\Terminal Server", "fDenyTSConnections") == 0)
                r.Add(new Controllo { Titolo = "Desktop remoto", Livello = Livello.Info, Dettaglio = "È attivo: va bene se lo usi, altrimenti spegnilo.", Azione = "ms-settings:remotedesktop" });

            foreach (var u in WmiTutti(@"root\CIMV2", "SELECT Name, Disabled, SID FROM Win32_UserAccount WHERE LocalAccount=True"))
            {
                var sid = u["SID"]?.ToString() ?? "";
                if (sid.EndsWith("-501") && u["Disabled"] is bool dis && !dis)
                    r.Add(new Controllo { Titolo = "Account Guest", Livello = Livello.Avviso, Dettaglio = "L'account ospite integrato (" + u["Name"] + ") è attivo." });
            }

            // ---- Versione di Windows ----
            var prodotto = Reg(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "ProductName") as string;
            var versione = Reg(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "DisplayVersion") as string;
            var build = Reg(RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuild") as string;
            if (prodotto != null)
            {
                if (int.TryParse(build, out var b) && b >= 22000) prodotto = prodotto.Replace("Windows 10", "Windows 11"); // il registro dice ancora "10"
                r.Add(new Controllo { Titolo = "Versione di Windows", Livello = Livello.Info, Dettaglio = prodotto + (versione != null ? " " + versione : "") + (build != null ? " (build " + build + ")" : "") + "." });
            }
            return r;
        }

        // ---------------- Programmi all'avvio ----------------

        private static readonly string[] NomiAdware =
        {
            "conduit", "searchprotect", "babylon", "ask toolbar", "mywebsearch", "delta-homes", "sweetim", "crossrider",
            "browsefox", "wajam", "superfish", "opencandy", "installcore", "reimage", "driver booster", "pcspeedup",
            "systweak", "advanced systemcare", "mypc backup", "segurazo", "shopathome", "webcompanion", "mindspark",
        };

        private static readonly string[] Interpreti = { "wscript.exe", "cscript.exe", "mshta.exe", "powershell.exe", "pwsh.exe", "rundll32.exe", "regsvr32.exe" };

        /// <summary>Estrae il percorso dell'eseguibile da una riga di comando.</summary>
        public static string EseguibileDa(string comando)
        {
            if (string.IsNullOrWhiteSpace(comando)) return null;
            var c = Environment.ExpandEnvironmentVariables(comando.Trim());
            if (c.StartsWith("\""))
            {
                var fine = c.IndexOf('"', 1);
                return fine > 1 ? c.Substring(1, fine - 1) : c.Trim('"');
            }
            var i = c.IndexOf(".exe", StringComparison.OrdinalIgnoreCase);
            if (i > 0) return c.Substring(0, i + 4);
            var sp = c.IndexOf(' ');
            return sp > 0 ? c.Substring(0, sp) : c;
        }

        private static string Firmatario(string file)
        {
            try
            {
                var cert = X509Certificate.CreateFromSignedFile(file);
                var s = cert.Subject;
                var cn = s.Split(',').Select(x => x.Trim()).FirstOrDefault(x => x.StartsWith("CN=", StringComparison.OrdinalIgnoreCase));
                return cn != null ? cn.Substring(3).Trim('"') : s;
            }
            catch { return null; }
        }

        private static bool LeggiApprovato(RegistryHive hive, string chiave, string nome)
        {
            try
            {
                using (var b = RegistryKey.OpenBaseKey(hive, RegistryView.Registry64))
                using (var k = b.OpenSubKey(chiave))
                {
                    if (k?.GetValue(nome) is byte[] dati && dati.Length > 0) return (dati[0] & 1) == 0; // 02/06 = attivo, 03 = disattivato
                }
            }
            catch { }
            return true;
        }

        private const string Approvato = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\";

        public static List<ElementoAvvio> ElementiAvvio()
        {
            var r = new List<ElementoAvvio>();
            var fonti = new List<(RegistryHive hive, string run, string approvato, string origine)>
            {
                (RegistryHive.CurrentUser, @"Software\Microsoft\Windows\CurrentVersion\Run", Approvato + "Run", "Solo per te"),
                (RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Run", Approvato + "Run", "Per tutti gli utenti"),
                (RegistryHive.LocalMachine, @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run", Approvato + "Run32", "Per tutti gli utenti (32 bit)"),
            };
            foreach (var f in fonti)
            {
                try
                {
                    using (var b = RegistryKey.OpenBaseKey(f.hive, RegistryView.Registry64))
                    using (var k = b.OpenSubKey(f.run))
                    {
                        if (k == null) continue;
                        foreach (var nome in k.GetValueNames())
                        {
                            if (string.IsNullOrEmpty(nome)) continue;
                            var cmd = k.GetValue(nome)?.ToString() ?? "";
                            var e = new ElementoAvvio
                            {
                                Nome = nome, Comando = cmd, Origine = f.origine, Hive = f.hive, ChiaveRun = f.run, ChiaveApprovato = f.approvato, NomeValore = nome,
                                SoloAdmin = f.hive == RegistryHive.LocalMachine,
                                Attivo = LeggiApprovato(f.hive, f.approvato, nome),
                            };
                            Completa(e);
                            r.Add(e);
                        }
                    }
                }
                catch { }
            }
            var cartelle = new[]
            {
                (Environment.GetFolderPath(Environment.SpecialFolder.Startup), RegistryHive.CurrentUser, "Cartella Esecuzione automatica (tua)"),
                (Environment.GetFolderPath(Environment.SpecialFolder.CommonStartup), RegistryHive.LocalMachine, "Cartella Esecuzione automatica (tutti)"),
            };
            foreach (var (cartella, hive, origine) in cartelle)
            {
                foreach (var file in Pulitore.Figli(cartella).Where(File.Exists))
                {
                    var nomeFile = Path.GetFileName(file);
                    if (nomeFile.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase)) continue;
                    var e = new ElementoAvvio
                    {
                        Nome = Path.GetFileNameWithoutExtension(file), Origine = origine, Hive = hive, ChiaveApprovato = Approvato + "StartupFolder",
                        NomeValore = nomeFile, FileCollegamento = file, SoloAdmin = hive == RegistryHive.LocalMachine,
                        Attivo = LeggiApprovato(hive, Approvato + "StartupFolder", nomeFile),
                    };
                    e.Comando = file.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) ? DestinazioneCollegamento(file) ?? file : file;
                    Completa(e);
                    r.Add(e);
                }
            }
            return r;
        }

        private static string DestinazioneCollegamento(string lnk)
        {
            try
            {
                var tipo = Type.GetTypeFromProgID("WScript.Shell");
                dynamic shell = Activator.CreateInstance(tipo);
                dynamic s = shell.CreateShortcut(lnk);
                string t = s.TargetPath;
                string a = s.Arguments;
                return string.IsNullOrEmpty(t) ? null : "\"" + t + "\"" + (string.IsNullOrEmpty(a) ? "" : " " + a);
            }
            catch { return null; }
        }

        private static void Completa(ElementoAvvio e)
        {
            e.Eseguibile = EseguibileDa(e.Comando);
            var exe = e.Eseguibile ?? "";
            bool assoluto = exe.Length > 2 && exe[1] == ':';
            e.Esiste = !assoluto || File.Exists(exe);
            if (assoluto && e.Esiste)
            {
                e.Firmatario = Firmatario(exe);
                e.Firmato = e.Firmatario != null;
                try { e.Editore = FileVersionInfo.GetVersionInfo(exe).CompanyName; } catch { }
            }
            var basso = (e.Nome + " " + e.Comando).ToLowerInvariant();
            if (!e.Esiste) e.Motivi.Add("Il programma che dovrebbe avviare non esiste più");
            else if (assoluto && !e.Firmato) e.Motivi.Add("Programma senza firma digitale");
            var nomeExe = Path.GetFileName(exe).ToLowerInvariant();
            if (Interpreti.Contains(nomeExe)) e.Motivi.Add("Avvia uno script (" + nomeExe + ")");
            var exeBasso = exe.ToLowerInvariant();
            if (exeBasso.Contains("\\temp\\") || exeBasso.Contains("\\users\\public\\") || exeBasso.Contains("\\downloads\\"))
                e.Motivi.Add("Si trova in una cartella insolita per un programma");
            e.Adware = NomiAdware.Any(basso.Contains);
            if (e.Adware) e.Motivi.Insert(0, "Nome associato ad adware o \"ottimizzatori\" indesiderati");
        }

        /// <summary>Attiva o disattiva come fa Gestione attività (il programma resta installato).</summary>
        public static bool Imposta(ElementoAvvio e, bool attivo)
        {
            if (e.SoloAdmin && !Sistema.Amministratore) return false;
            try
            {
                using (var b = RegistryKey.OpenBaseKey(e.Hive, RegistryView.Registry64))
                using (var k = b.CreateSubKey(e.ChiaveApprovato))
                {
                    var dati = new byte[12];
                    if (attivo) dati[0] = 2;
                    else
                    {
                        dati[0] = 3;
                        BitConverter.GetBytes(DateTime.Now.ToFileTimeUtc()).CopyTo(dati, 4);
                    }
                    k.SetValue(e.NomeValore, dati, RegistryValueKind.Binary);
                }
                e.Attivo = attivo;
                Registro.Scrivi((attivo ? "ATTIVATO" : "DISATTIVATO") + " avvio " + e.Nome);
                return true;
            }
            catch (Exception ex)
            {
                Registro.Scrivi("ERRORE avvio " + e.Nome + ": " + ex.Message);
                return false;
            }
        }
    }
}
