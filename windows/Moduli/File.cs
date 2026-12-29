// Moduli/File.cs
// Sezioni "Esplora spazio", "File grandi", "Download vecchi", "Duplicati" e "Impostazioni".
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    internal class ModuloSpazio : Modulo
    {
        private readonly Elenco _elenco = new Elenco(false);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly Label _percorso = Crea.Etichetta("", Tema.Grassetto);
        private readonly ComboBox _dischi;
        private string _corrente = Percorsi.Utente;
        private readonly Dictionary<string, long> _memoria = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
        private CancellationTokenSource _stop;
        private long _totale;
        private static readonly Color[] Colori = { Tema.Blu, Tema.Viola, Tema.Hex("#C2387A"), Tema.Arancio, Tema.Hex("#E3B505"), Tema.Verde, Tema.Hex("#0F9AA8"), Tema.Hex("#3A56D4") };

        public ModuloSpazio() : base(Sezione.Di("spazio"))
        {
            var su = AggiungiAzione("Cartella superiore", StileBottone.Secondario, (s, e) => Su());
            su.Glifo = Glifo.Su;
            AggiungiAzione("Scegli cartella…", StileBottone.Secondario, (s, e) =>
            {
                using (var d = new FolderBrowserDialog { SelectedPath = _corrente })
                    if (d.ShowDialog(FindForm()) == DialogResult.OK) Vai(d.SelectedPath);
            });
            _dischi = Crea.Scelta();
            foreach (var d in DriveInfo.GetDrives())
                try { if (d.IsReady && (d.DriveType == DriveType.Fixed || d.DriveType == DriveType.Removable)) _dischi.Items.Add(d.Name); } catch { }
            _dischi.Items.Insert(0, "Cartella utente");
            _dischi.SelectedIndex = 0;
            _dischi.SelectedIndexChanged += (s, e) => Vai(_dischi.SelectedIndex == 0 ? Percorsi.Utente : _dischi.SelectedItem.ToString());
            Testa.Azioni.Controls.Add(_dischi);

            _elenco.Colonne(("Nome", 340, HorizontalAlignment.Left), ("Dimensione", 110, HorizontalAlignment.Right), ("Quota", 240, HorizontalAlignment.Left), ("Tipo", 110, HorizontalAlignment.Left));
            _elenco.ChiaveOrdine = (i, c) => c == 1 || c == 2 ? (IComparable)(((Voce)i.Tag).Byte) : null;
            _elenco.OwnerDraw = true;
            _elenco.DrawColumnHeader += (s, e) => e.DrawDefault = true;
            _elenco.DrawItem += (s, e) => { };
            _elenco.DrawSubItem += DisegnaRiga;
            _elenco.DoubleClick += (s, e) => Entra();
            _elenco.KeyDown += (s, e) => { if (e.KeyCode == Keys.Enter) Entra(); if (e.KeyCode == Keys.Back) Su(); };
            var menu = new ContextMenuStrip();
            menu.Items.Add("Apri", null, (s, e) => Entra());
            menu.Items.Add("Mostra in Esplora", null, (s, e) => { if (Scelta != null) Sistema.MostraInEsplora(Scelta.Percorso); });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Sposta nel Cestino…", null, (s, e) => Cestina());
            _elenco.ContextMenuStrip = menu;

            var cestina = new Bottone("Sposta nel Cestino", StileBottone.Pericolo);
            cestina.Click += (s, e) => Cestina();
            var esplora = new Bottone("Mostra in Esplora");
            esplora.Click += (s, e) => { if (Scelta != null) Sistema.MostraInEsplora(Scelta.Percorso); };
            _barra.Azioni.Controls.AddRange(new Control[] { esplora, cestina });

            var riga = new Panel { Dock = DockStyle.Top, Height = Tema.S(34), BackColor = Tema.Sfondo };
            _percorso.Location = new Point(Tema.S(28), Tema.S(6));
            _percorso.AutoEllipsis = true;
            riga.Controls.Add(_percorso);
            Controls.Add(Crea.Cornice(_elenco));
            Controls.Add(riga);
            Controls.Add(_barra);
            Completa();
        }

        private Voce Scelta => _elenco.SelectedItems.Count > 0 ? (Voce)_elenco.SelectedItems[0].Tag : null;

        protected override void AlMostrare(bool primaVolta)
        {
            if (primaVolta) Vai(_corrente);
        }

        private void DisegnaRiga(object s, DrawListViewSubItemEventArgs e)
        {
            if (e.ColumnIndex != 2) { e.DrawDefault = true; return; }
            var v = (Voce)e.Item.Tag;
            var g = e.Graphics;
            var fondo = e.Item.Selected ? SystemColors.Highlight : Tema.Carta;
            using (var b = new SolidBrush(fondo)) g.FillRectangle(b, e.Bounds);
            if (v.Byte <= 0 || _totale <= 0)
            {
                if (v.Nota == "calcolo")
                    TextRenderer.DrawText(g, "calcolo…", Tema.TestoPiccolo, e.Bounds, Tema.Tenue, TextFormatFlags.VerticalCenter | TextFormatFlags.Left);
                return;
            }
            Tema.Qualita(g);
            var r = new Rectangle(e.Bounds.X + Tema.S(6), e.Bounds.Y + e.Bounds.Height / 2 - Tema.S(5), e.Bounds.Width - Tema.S(70), Tema.S(10));
            using (var p = Tema.Arrotondato(r, Tema.S(5))) using (var b = new SolidBrush(Tema.Mescola(Tema.Linea, Tema.Carta, 0.3f))) g.FillPath(b, p);
            double frazione = (double)v.Byte / _totale;
            var pieno = new Rectangle(r.X, r.Y, Math.Max(Tema.S(4), (int)(r.Width * frazione)), r.Height);
            using (var p = Tema.Arrotondato(pieno, Tema.S(5))) using (var b = new SolidBrush(Colori[Math.Min(e.ItemIndex, Colori.Length - 1)])) g.FillPath(b, p);
            TextRenderer.DrawText(g, Formato.Percento(frazione), Tema.TestoPiccolo, new Rectangle(r.Right + Tema.S(6), e.Bounds.Y, Tema.S(60), e.Bounds.Height),
                                  e.Item.Selected ? SystemColors.HighlightText : Tema.Tenue, TextFormatFlags.VerticalCenter | TextFormatFlags.Left);
        }

        private void Su()
        {
            if (_corrente.TrimEnd('\\').Length <= 2) return; // già alla radice del disco
            var p = Directory.GetParent(_corrente.TrimEnd('\\'));
            if (p != null) Vai(p.FullName);
        }

        private void Entra()
        {
            var v = Scelta;
            if (v != null && Directory.Exists(v.Percorso)) Vai(v.Percorso);
        }

        private async void Vai(string cartella)
        {
            _stop?.Cancel();
            _stop = new CancellationTokenSource();
            var stop = _stop.Token;
            _corrente = cartella;
            _percorso.Text = cartella;
            _percorso.MaximumSize = new Size(Math.Max(Tema.S(200), Width - Tema.S(60)), 0);
            var voci = new List<Voce>();
            foreach (var f in Pulitore.Figli(cartella))
            {
                try
                {
                    var a = File.GetAttributes(f);
                    if ((a & FileAttributes.ReparsePoint) != 0) continue;
                    bool dir = (a & FileAttributes.Directory) != 0;
                    voci.Add(new Voce { Percorso = f, Byte = dir ? (_memoria.TryGetValue(f, out var m) ? m : 0) : new FileInfo(f).Length,
                                        Nota = dir ? (_memoria.ContainsKey(f) ? "cartella" : "calcolo") : "file" });
                }
                catch { }
            }
            Ridisegna(voci);
            foreach (var v in voci.Where(x => x.Nota == "calcolo").ToList())
            {
                long b = await Task.Run(() => Pulitore.Dimensione(v.Percorso, stop));
                if (stop.IsCancellationRequested) return;
                v.Byte = b;
                v.Nota = "cartella";
                _memoria[v.Percorso] = b;
                Ridisegna(voci);
            }
            _barra.Stato.Text = "Totale: " + Formato.Byte(_totale) + " · doppio clic per entrare in una cartella, tasto destro per altre azioni.";
        }

        private void Ridisegna(List<Voce> voci)
        {
            var sel = Scelta?.Percorso;
            _totale = voci.Sum(v => v.Byte);
            _elenco.BeginUpdate();
            _elenco.Items.Clear();
            foreach (var v in voci.OrderByDescending(x => x.Byte))
            {
                var it = new ListViewItem(new[] { v.Nome, v.Nota == "calcolo" ? "…" : Formato.Byte(v.Byte), "", v.Nota == "file" ? "file" : "cartella" }) { Tag = v };
                if (v.Percorso == sel) it.Selected = true;
                _elenco.Items.Add(it);
            }
            _elenco.EndUpdate();
            _barra.Stato.Text = "Totale finora: " + Formato.Byte(_totale) + " · calcolo le cartelle…";
        }

        private void Cestina()
        {
            var v = Scelta;
            if (v == null) return;
            if (!Sicurezza.Cestinabile(v.Percorso)) { _barra.Stato.Text = "\"" + v.Nome + "\" è una cartella di sistema o principale: PuliPC non la tocca."; return; }
            if (MessageBox.Show(FindForm(), "Sposto \"" + v.Nome + "\" (" + Formato.Byte(v.Byte) + ") nel Cestino?\n\nPotrai recuperarlo finché non svuoti il Cestino.", "PuliPC",
                                MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            if (Pulitore.Cestina(v.Percorso))
            {
                Sessione.NelCestino += v.Byte;
                Sessione.Aggiorna();
                foreach (var k in _memoria.Keys.Where(k => k.StartsWith(_corrente, StringComparison.OrdinalIgnoreCase) || _corrente.StartsWith(k, StringComparison.OrdinalIgnoreCase)).ToList())
                    _memoria.Remove(k);
                Vai(_corrente);
            }
            else _barra.Stato.Text = "Non sono riuscito a spostarlo (in uso o protetto).";
        }
    }

    internal class ModuloFileGrandi : Modulo
    {
        private readonly PannelloFile _file;
        private readonly Messaggio _msg;
        private readonly ComboBox _soglia = Crea.Scelta("Oltre 100 MB", "Oltre 250 MB", "Oltre 500 MB", "Oltre 1 GB", "Oltre 5 GB");
        private readonly ComboBox _tipo = Crea.Scelta("Tutti i tipi", "Video", "Archivi e immagini disco", "Audio", "Immagini", "Documenti", "Programmi e installer", "Altro");
        private readonly Bottone _cerca;
        private CancellationTokenSource _stop;
        private List<Voce> _trovati = new List<Voce>();

        public ModuloFileGrandi() : base(Sezione.Di("grandi"))
        {
            _msg = new Messaggio(Sezione.Colore);
            _file = new PannelloFile(Sezione.Colore, true, "Modificato");
            _file.Spostati += l => { _trovati = _trovati.Except(l).ToList(); };
            _soglia.SelectedIndex = 2;
            _tipo.SelectedIndexChanged += (s, e) => Filtra();
            Testa.Azioni.Controls.Add(_soglia);
            Testa.Azioni.Controls.Add(_tipo);
            _cerca = AggiungiAzione("Cerca", StileBottone.Primario, async (s, e) => await Cerca());
            Controls.Add(_file);
            Controls.Add(_msg);
            Completa();
            _file.Visible = false;
            _msg.Mostra("Cerco nella tua cartella utente (Documenti, Desktop, Download, Video…). Programmi e file di sistema non vengono toccati.", Sezione.Glifo);
        }

        public static string Tipo(string file)
        {
            switch (Path.GetExtension(file).ToLowerInvariant())
            {
                case ".mp4": case ".mov": case ".mkv": case ".avi": case ".wmv": case ".m4v": case ".webm": case ".mts": case ".mpg": return "Video";
                case ".zip": case ".rar": case ".7z": case ".iso": case ".img": case ".vhd": case ".vhdx": case ".tar": case ".gz": case ".cab": case ".wim": return "Archivi e immagini disco";
                case ".mp3": case ".wav": case ".flac": case ".m4a": case ".aac": case ".ogg": case ".wma": return "Audio";
                case ".jpg": case ".jpeg": case ".png": case ".heic": case ".raw": case ".cr2": case ".nef": case ".arw": case ".psd": case ".tif": case ".tiff": return "Immagini";
                case ".pdf": case ".docx": case ".doc": case ".pptx": case ".xlsx": case ".pst": case ".ost": return "Documenti";
                case ".exe": case ".msi": case ".msix": case ".appx": return "Programmi e installer";
                default: return "Altro";
            }
        }

        private void Filtra()
        {
            var t = _tipo.SelectedItem?.ToString();
            _file.Carica(_tipo.SelectedIndex <= 0 ? _trovati : _trovati.Where(v => Tipo(v.Percorso) == t));
        }

        private async Task Cerca()
        {
            if (_stop != null) { _stop.Cancel(); return; } // secondo clic = interrompi
            _stop = new CancellationTokenSource();
            var stop = _stop.Token;
            long[] soglie = { 100L << 20, 250L << 20, 500L << 20, 1L << 30, 5L << 30 };
            long soglia = soglie[Math.Max(0, _soglia.SelectedIndex)];
            _cerca.Text = "Interrompi";
            _file.Visible = false;
            _msg.Visible = true;
            _msg.Mostra("Cerco i file più grandi…", null, true);
            var prog = new Progress<int>(n => _msg.Mostra("Cerco i file più grandi… " + n + " file esaminati", null, true));
            IProgress<int> p = prog;
            _trovati = await Task.Run(() => CercaFile.Grandi(soglia, stop, n => p.Report(n)));
            _stop = null;
            _cerca.Text = "Cerca";
            if (_trovati.Count == 0) { _msg.Mostra("Nessun file sopra questa dimensione.", Glifo.Ok); return; }
            _msg.Visible = false;
            _file.Visible = true;
            Filtra();
        }
    }

    internal class ModuloDownload : Modulo
    {
        private readonly PannelloFile _file;
        private readonly Messaggio _msg;
        private readonly ComboBox _giorni = Crea.Scelta("Più vecchi di 30 giorni", "Più vecchi di 90 giorni", "Più vecchi di 6 mesi", "Più vecchi di 1 anno");

        public ModuloDownload() : base(Sezione.Di("download"))
        {
            _msg = new Messaggio(Sezione.Colore);
            _file = new PannelloFile(Sezione.Colore, true, "Arrivato");
            _giorni.Width = Tema.S(200);
            _giorni.SelectedIndex = 1;
            Testa.Azioni.Controls.Add(_giorni);
            AggiungiAzione("Cerca", StileBottone.Primario, async (s, e) => await Cerca());
            AggiungiAzione("Apri Download", StileBottone.Secondario, (s, e) => Sistema.Apri(Percorsi.Download));
            Controls.Add(_file);
            Controls.Add(_msg);
            Completa();
            _file.Visible = false;
            _msg.Mostra("Scegli il periodo e premi Cerca.", Sezione.Glifo);
        }

        protected override async void AlMostrare(bool primaVolta)
        {
            if (primaVolta) await Cerca();
        }

        private async Task Cerca()
        {
            int[] giorni = { 30, 90, 182, 365 };
            int g = giorni[Math.Max(0, _giorni.SelectedIndex)];
            _file.Visible = false;
            _msg.Visible = true;
            _msg.Mostra("Guardo la cartella Download…", null, true);
            var (elenco, errore) = await Task.Run(() => CercaFile.DownloadVecchi(g));
            if (errore != null) { _msg.Mostra(errore, Glifo.Info); return; }
            if (elenco.Count == 0) { _msg.Mostra("Nessun download così vecchio. ✓", Glifo.Ok); return; }
            _msg.Visible = false;
            _file.Visible = true;
            _file.Carica(elenco);
        }
    }

    internal class ModuloDuplicati : Modulo
    {
        private readonly PannelloFile _file;
        private readonly Messaggio _msg;
        private readonly ComboBox _minimo = Crea.Scelta("Più grandi di 100 KB", "Più grandi di 1 MB", "Più grandi di 10 MB", "Più grandi di 100 MB");
        private readonly Bottone _cerca, _cartella;
        private string _dove = Percorsi.Utente;
        private List<GruppoDuplicati> _gruppi = new List<GruppoDuplicati>();
        private CancellationTokenSource _stop;

        public ModuloDuplicati() : base(Sezione.Di("duplicati"))
        {
            _msg = new Messaggio(Sezione.Colore);
            _file = new PannelloFile(Sezione.Colore, true, "Creato");
            _file.AvvisoSelezione = () =>
            {
                var scelti = new HashSet<Voce>(_file.Scelte);
                int n = _gruppi.Count(g => g.File.All(scelti.Contains));
                return n > 0 ? "in " + n + (n == 1 ? " gruppo hai" : " gruppi hai") + " selezionato TUTTE le copie" : null;
            };
            _file.Spostati += l =>
            {
                var via = new HashSet<Voce>(l);
                foreach (var g in _gruppi) g.File.RemoveAll(via.Contains);
                _gruppi = _gruppi.Where(g => g.File.Count > 1).ToList();
            };
            _minimo.Width = Tema.S(200);
            _minimo.SelectedIndex = 1;
            _cartella = AggiungiAzione(Path.GetFileName(_dove), StileBottone.Secondario, (s, e) =>
            {
                using (var d = new FolderBrowserDialog { SelectedPath = _dove, Description = "Dove cerco i duplicati?" })
                    if (d.ShowDialog(FindForm()) == DialogResult.OK) { _dove = d.SelectedPath; _cartella.Text = Path.GetFileName(_dove.TrimEnd('\\')) is string n && n.Length > 0 ? n : _dove; }
            });
            _cartella.Glifo = Glifo.Cartella;
            Testa.Azioni.Controls.Add(_minimo);
            AggiungiAzione("Selezione automatica", StileBottone.Secondario, (s, e) =>
            {
                var tieni = new HashSet<Voce>(_gruppi.Select(g => g.File[0])); // la copia più vecchia di ogni gruppo
                _file.SpuntaSe(v => !tieni.Contains(v));
            });
            _cerca = AggiungiAzione("Cerca duplicati", StileBottone.Primario, async (s, e) => await Cerca());
            Controls.Add(_file);
            Controls.Add(_msg);
            Completa();
            _file.Visible = false;
            _msg.Mostra("Scegli dove cercare e premi Cerca duplicati. Confronto il contenuto (impronta SHA-256), non solo il nome.\nLa cartella AppData e i file di sistema non vengono esaminati.", Sezione.Glifo);
        }

        private async Task Cerca()
        {
            if (_stop != null) { _stop.Cancel(); return; }
            _stop = new CancellationTokenSource();
            var stop = _stop.Token;
            long[] minimi = { 100L << 10, 1L << 20, 10L << 20, 100L << 20 };
            long minimo = minimi[Math.Max(0, _minimo.SelectedIndex)];
            _cerca.Text = "Interrompi";
            _file.Visible = false;
            _msg.Visible = true;
            _msg.Mostra("Elenco i file…", null, true);
            var prog = new Progress<string>(t => _msg.Mostra(t, null, true));
            IProgress<string> p = prog;
            var dove = _dove;
            _gruppi = await Task.Run(() => CercaFile.Duplicati(dove, minimo, stop, t => p.Report(t)));
            bool interrotto = stop.IsCancellationRequested;
            _stop = null;
            _cerca.Text = "Cerca duplicati";
            if (interrotto) { _msg.Mostra("Ricerca interrotta.", Glifo.Info); return; }
            if (_gruppi.Count == 0) { _msg.Mostra("Nessun duplicato trovato.", Glifo.Ok); return; }
            _msg.Visible = false;
            _file.Visible = true;
            int i = 0;
            var mappa = new Dictionary<Voce, ListViewGroup>();
            foreach (var g in _gruppi)
            {
                var lg = new ListViewGroup("g" + i++, g.File[0].Nome + " · " + g.File.Count + " copie da " + Formato.Byte(g.Byte) + " (recuperabili " + Formato.Byte(g.Spreco) + ")");
                foreach (var v in g.File) mappa[v] = lg;
            }
            _file.Carica(_gruppi.SelectMany(g => g.File), v => mappa[v]);
            _file.Barra.Stato.Text = _gruppi.Count + " gruppi di file identici · " + Formato.Byte(_gruppi.Sum(g => g.Spreco)) + " recuperabili. \"Selezione automatica\" tiene la copia più vecchia.";
        }
    }

    internal class ModuloImpostazioni : Modulo
    {
        private readonly ListBox _esclusioni = new ListBox { Font = Tema.Testo, BorderStyle = BorderStyle.None, IntegralHeight = false };

        public ModuloImpostazioni() : base(Sezione.Di("impostazioni"))
        {
            var corpo = new FlowLayoutPanel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo, AutoScroll = true, FlowDirection = FlowDirection.TopDown, WrapContents = false,
                                              Padding = new Padding(Tema.S(22), Tema.S(4), Tema.S(22), Tema.S(20)) };

            // Permessi
            var permessi = new Scheda("Permessi", Glifo.Admin, Tema.Blu) { Size = new Size(Tema.S(760), Tema.S(150)) };
            var testoP = Crea.Etichetta(Sistema.Amministratore
                ? "PuliPC è aperto come amministratore: sono disponibili anche le pulizie di sistema (Windows Update, Temp di Windows) e BitLocker."
                : "PuliPC è aperto come utente normale. Alcune pulizie di sistema e controlli (BitLocker, avvio per tutti gli utenti) richiedono l'amministratore.",
                Tema.Testo, Tema.Tenue, false);
            testoP.Location = new Point(Tema.S(18), Tema.S(48));
            testoP.Size = new Size(Tema.S(720), Tema.S(44));
            permessi.Controls.Add(testoP);
            if (!Sistema.Amministratore)
            {
                var admin = new Bottone("Riavvia come amministratore", StileBottone.Primario, Tema.Blu) { Location = new Point(Tema.S(16), Tema.S(98)) };
                admin.Click += (s, e) => { if (Sistema.RiavviaComeAmministratore()) Application.Exit(); };
                permessi.Controls.Add(admin);
            }

            // Esclusioni
            var escl = new Scheda("Lista di esclusione", Glifo.Privacy, Tema.Arancio) { Size = new Size(Tema.S(760), Tema.S(300)) };
            var testoE = Crea.Etichetta("PuliPC non tocca mai questi file e cartelle: né pulizia, né Cestino, né ricerche.", Tema.Testo, Tema.Tenue);
            testoE.Location = new Point(Tema.S(18), Tema.S(46));
            var bordo = new Panel { BackColor = Tema.Linea, Padding = new Padding(1), Location = new Point(Tema.S(18), Tema.S(74)), Size = new Size(Tema.S(720), Tema.S(160)) };
            _esclusioni.Dock = DockStyle.Fill;
            bordo.Controls.Add(_esclusioni);
            var aggC = new Bottone("Aggiungi cartella…") { Location = new Point(Tema.S(16), Tema.S(244)) };
            aggC.Click += (s, e) =>
            {
                using (var d = new FolderBrowserDialog())
                    if (d.ShowDialog(FindForm()) == DialogResult.OK) Aggiungi(d.SelectedPath);
            };
            var aggF = new Bottone("Aggiungi file…") { Location = new Point(aggC.Right + Tema.S(8), Tema.S(244)) };
            aggF.Click += (s, e) =>
            {
                using (var d = new OpenFileDialog { Multiselect = true })
                    if (d.ShowDialog(FindForm()) == DialogResult.OK) foreach (var f in d.FileNames) Aggiungi(f);
            };
            var togli = new Bottone("Rimuovi") { Location = new Point(aggF.Right + Tema.S(8), Tema.S(244)) };
            togli.Click += (s, e) =>
            {
                if (_esclusioni.SelectedItem == null) return;
                var l = Esclusioni.Lista().Where(x => x != _esclusioni.SelectedItem.ToString()).ToList();
                Esclusioni.Salva(l);
                Ricarica();
            };
            escl.Controls.AddRange(new Control[] { testoE, bordo, aggC, aggF, togli });

            // Registro e informazioni
            var info = new Scheda("Registro e informazioni", Glifo.Info, Tema.Hex("#6B7280")) { Size = new Size(Tema.S(760), Tema.S(190)) };
            var testoI = Crea.Etichetta("PuliPC " + Info.Versione + " · gratuito, senza pubblicità e senza invio di dati.\n"
                                        + "Ogni operazione viene annotata nel registro. I file che sposti finiscono nel Cestino di Windows;\n"
                                        + "solo cache e file temporanei vengono eliminati definitivamente.\n"
                                        + "Impostazioni e registro: " + Percorsi.Dati, Tema.Testo, Tema.Tenue, false);
            testoI.Location = new Point(Tema.S(18), Tema.S(46));
            testoI.Size = new Size(Tema.S(720), Tema.S(86));
            var apri = new Bottone("Apri il registro") { Location = new Point(Tema.S(16), Tema.S(138)) };
            apri.Click += (s, e) => { Registro.Scrivi("APERTO registro"); Sistema.Apri(Registro.File); };
            var cartella = new Bottone("Apri la cartella dei dati") { Location = new Point(apri.Right + Tema.S(8), Tema.S(138)) };
            cartella.Click += (s, e) => Sistema.Apri(Percorsi.Dati);
            info.Controls.AddRange(new Control[] { testoI, apri, cartella });

            corpo.Controls.AddRange(new Control[] { permessi, escl, info });
            Controls.Add(corpo);
            Completa();
            Ricarica();
        }

        private void Aggiungi(string p)
        {
            var l = Esclusioni.Lista().ToList();
            if (!l.Contains(p, StringComparer.OrdinalIgnoreCase)) l.Add(p);
            Esclusioni.Salva(l);
            Ricarica();
        }

        private void Ricarica()
        {
            _esclusioni.Items.Clear();
            foreach (var e in Esclusioni.Lista()) _esclusioni.Items.Add(e);
            if (_esclusioni.Items.Count == 0) _esclusioni.Items.Add("(nessuna esclusione)");
        }
    }
}
