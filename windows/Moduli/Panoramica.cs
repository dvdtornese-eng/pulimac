// Moduli/Panoramica.cs
// "Scansione intelligente" (un pulsante che controlla tutto) e "Monitor" (CPU, memoria, disco, batteria, programmi).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    /// <summary>Il grande pulsante rotondo "Scansiona".</summary>
    internal class PulsanteRotondo : Control
    {
        private bool _sopra;
        public PulsanteRotondo(int lato)
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            Size = new Size(lato, lato);
            Cursor = Cursors.Hand;
            TabStop = true;
        }
        protected override void OnMouseEnter(EventArgs e) { _sopra = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _sopra = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyDown(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            var r = new RectangleF(Tema.S(8), Tema.S(8), Width - Tema.S(16), Height - Tema.S(16));
            using (var alone = new GraphicsPath())
            {
                alone.AddEllipse(new RectangleF(0, 0, Width - 1, Height - 1));
                using (var pb = new PathGradientBrush(alone) { CenterColor = Color.FromArgb(_sopra ? 90 : 60, Tema.Viola), SurroundColors = new[] { Color.FromArgb(0, Tema.Viola) } })
                    g.FillPath(pb, alone);
            }
            using (var b = new LinearGradientBrush(r, _sopra ? Tema.Mescola(Tema.Viola, Color.White, 0.15f) : Tema.Viola, Tema.Blu, 45f))
                g.FillEllipse(b, r);
            using (var f = new Font(Tema.Icone.FontFamily, 30f))
                Tema.TestoCentrato(g, Glifo.Scansione, f, Color.White, new Rectangle(0, (int)(Height * 0.24), Width, (int)(Height * 0.3)));
            Tema.TestoCentrato(g, "Scansiona", Tema.Grande, Color.White, new Rectangle(0, (int)(Height * 0.55), Width, (int)(Height * 0.2)));
            if (Focused) using (var pen = new Pen(Tema.Ambra, 3)) g.DrawEllipse(pen, r);
        }
    }

    internal class ModuloScansione : Modulo
    {
        private readonly Panel _inizio = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo };
        private readonly Messaggio _lavoro;
        private readonly Panel _risultati = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo, AutoScroll = true };
        private readonly Label _esito = Crea.Etichetta("", Tema.Grassetto, Tema.Verde);
        private List<Categoria> _categorie = new List<Categoria>();
        private List<Controllo> _controlli = new List<Controllo>();
        private List<ElementoAvvio> _avvio = new List<ElementoAvvio>();
        private readonly Elenco _cosa = new Elenco(true);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly Bottone _esegui;
        private readonly FlowLayoutPanel _schede = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, BackColor = Tema.Sfondo, Padding = new Padding(Tema.S(18), Tema.S(4), Tema.S(18), Tema.S(6)), WrapContents = true };
        private bool _carico;

        public ModuloScansione() : base(Sezione.Di("scansione"))
        {
            _lavoro = new Messaggio(Sezione.Colore);
            var tasto = new PulsanteRotondo(Tema.S(200));
            tasto.Click += async (s, e) => await Scansiona();
            var spiega = Crea.Etichetta("Controllo completo e di sola lettura: niente viene cancellato senza la tua conferma.", Tema.Testo, Tema.Tenue);
            var promesse = new FlowLayoutPanel { AutoSize = true, BackColor = Tema.Sfondo, WrapContents = false };
            promesse.Controls.Add(Promessa("Pulizia", Glifo.Spazzatura, Tema.Blu, "File temporanei, cache, rapporti di errore"));
            promesse.Controls.Add(Promessa("Protezione", Glifo.Scudo, Tema.Verde, "Antivirus, firewall, aggiornamenti, avvio"));
            promesse.Controls.Add(Promessa("Velocità", Glifo.Fulmine, Tema.Arancio, "Memoria e programmi all'accensione"));
            _inizio.Controls.AddRange(new Control[] { tasto, spiega, promesse, _esito });
            _inizio.Resize += (s, e) =>
            {
                int cx = _inizio.Width / 2, y = Math.Max(Tema.S(10), _inizio.Height / 2 - Tema.S(230));
                _esito.Location = new Point(cx - _esito.Width / 2, y);
                tasto.Location = new Point(cx - tasto.Width / 2, y + Tema.S(36));
                spiega.Location = new Point(cx - spiega.Width / 2, y + Tema.S(252));
                promesse.Location = new Point(cx - promesse.Width / 2, y + Tema.S(290));
            };

            _cosa.Colonne(("Cosa verrà pulito", 520, HorizontalAlignment.Left), ("Dimensione", 120, HorizontalAlignment.Right));
            _cosa.ItemChecked += (s, e) => { if (!_carico) AggiornaTotale(); };
            _cosa.ItemCheck += (s, e) => { if (!_carico && ((Categoria)_cosa.Items[e.Index].Tag).Totale == 0) e.NewValue = CheckState.Unchecked; };
            var nuova = new Bottone("Nuova scansione");
            nuova.Click += async (s, e) => await Scansiona();
            _esegui = new Bottone("Esegui pulizia", StileBottone.Primario, Sezione.Colore);
            _esegui.Click += async (s, e) => await Esegui();
            _barra.Azioni.Controls.AddRange(new Control[] { nuova, _esegui });
            var cornice = Crea.Cornice(_cosa);
            _risultati.Controls.Add(cornice);
            _risultati.Controls.Add(_schede);
            _risultati.Controls.Add(_barra);

            Controls.Add(_inizio);
            Controls.Add(_lavoro);
            Controls.Add(_risultati);
            Completa();
            Mostra("inizio");
        }

        private Control Promessa(string titolo, string glifo, Color colore, string testo)
        {
            var s = new Scheda(titolo, glifo, colore) { Size = new Size(Tema.S(250), Tema.S(110)) };
            var l = Crea.Etichetta(testo, Tema.Testo, Tema.Tenue, false);
            l.Dock = DockStyle.Fill;
            s.Controls.Add(l);
            return s;
        }

        private void Mostra(string stato)
        {
            _inizio.Visible = stato == "inizio";
            _lavoro.Visible = stato == "lavoro";
            _risultati.Visible = stato == "risultati";
            if (stato == "inizio") _inizio.PerformLayout();
        }

        private async Task Scansiona()
        {
            Mostra("lavoro");
            _esito.Text = "";
            var stop = CancellationToken.None;
            _categorie = Categorie.Tutte().Where(c => c.Disponibile).ToList();
            foreach (var c in _categorie)
            {
                _lavoro.Mostra("Cerco file inutili: " + c.Nome + "…", null, true);
                await Task.Run(() => c.Analizza(stop));
            }
            _lavoro.Mostra("Controllo la sicurezza del PC…", null, true);
            _controlli = await Task.Run(() => Protezione.Controlli());
            _lavoro.Mostra("Controllo i programmi che partono all'avvio…", null, true);
            _avvio = await Task.Run(() => Protezione.ElementiAvvio());
            MostraRisultati();
        }

        private void MostraRisultati()
        {
            var (usata, totale) = Prestazioni.Memoria();
            var (cestinoByte, _) = CestinoWindows.Stato();
            int avvisi = _controlli.Count(c => c.Livello == Livello.Avviso) + _avvio.Count(a => a.Attivo && (a.Adware || !a.Esiste));
            int attivi = _avvio.Count(a => a.Attivo);
            long trovato = _categorie.Sum(c => c.Totale);

            _schede.Controls.Clear();
            _schede.Controls.Add(Riepilogo("Pulizia", Glifo.Spazzatura, Tema.Blu, Formato.Byte(trovato),
                "di file inutili" + (cestinoByte > 0 ? ", più " + Formato.Byte(cestinoByte) + " nel Cestino" : ""), "Rivedi i dettagli", "spazzatura"));
            _schede.Controls.Add(Riepilogo("Protezione", avvisi == 0 ? Glifo.Scudo : Glifo.Avviso, avvisi == 0 ? Tema.Verde : Tema.Arancio,
                avvisi == 0 ? "Tutto a posto" : avvisi == 1 ? "1 avviso" : avvisi + " avvisi",
                avvisi == 0 ? "Protezioni attive, nessun avvio sospetto." : "Controlla le voci segnalate.", "Rivedi i dettagli", "sicurezza"));
            _schede.Controls.Add(Riepilogo("Velocità", Glifo.Fulmine, Tema.Arancio, totale > 0 ? Formato.Percento((double)usata / totale) : "-",
                "di memoria in uso · " + attivi + " programmi all'avvio", "Gestisci l'avvio", "avvio"));

            _carico = true;
            _cosa.BeginUpdate();
            _cosa.Items.Clear();
            foreach (var c in _categorie.Where(c => c.Totale > 0).OrderByDescending(c => c.Totale))
                _cosa.Items.Add(new ListViewItem(new[] { c.Nome, Formato.Byte(c.Totale) }) { Tag = c, Checked = c.Consigliata });
            _cosa.EndUpdate();
            _carico = false;
            AggiornaTotale();
            Mostra("risultati");
        }

        private Control Riepilogo(string titolo, string glifo, Color colore, string grande, string testo, string link, string sezione)
        {
            var s = new Scheda(titolo, glifo, colore) { Size = new Size(Tema.S(272), Tema.S(176)) };
            var g = Crea.Etichetta(grande, Tema.Enorme, Tema.Inchiostro);
            g.Location = new Point(Tema.S(16), Tema.S(44));
            var t = Crea.Etichetta(testo, Tema.Testo, Tema.Tenue, false);
            t.Location = new Point(Tema.S(18), Tema.S(96));
            t.Size = new Size(s.Width - Tema.S(36), Tema.S(40));
            var b = new Bottone(link, StileBottone.Link, colore) { Location = new Point(Tema.S(10), Tema.S(136)) };
            b.Click += (o, e) => FinestraPrincipale.Istanza.Apri(sezione);
            s.Padding = new Padding(0);
            s.Controls.AddRange(new Control[] { g, t, b });
            return s;
        }

        private void AggiornaTotale()
        {
            var sel = _cosa.Spuntati.Select(i => (Categoria)i.Tag).ToList();
            _barra.Stato.ForeColor = Tema.Tenue;
            _barra.Stato.Text = "Selezionato: " + Formato.Byte(sel.Sum(c => c.Totale));
            _esegui.Enabled = sel.Count > 0;
        }

        private async Task Esegui()
        {
            var sel = _cosa.Spuntati.Select(i => (Categoria)i.Tag).ToList();
            if (sel.Count == 0) return;
            if (MessageBox.Show(FindForm(), "Pulisco " + Formato.Byte(sel.Sum(c => c.Totale)) + "?\n\nSono file temporanei: Windows e le app li ricreano quando servono.",
                                "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            if (!await Chiedi.ChiudiProgrammi(FindForm(), sel.SelectMany(c => c.Processi))) return;
            Mostra("lavoro");
            long lib = 0;
            int salt = 0;
            foreach (var c in sel)
            {
                _lavoro.Mostra("Pulisco: " + c.Nome + "…", null, true);
                var r = await Task.Run(() => c.Pulisci());
                lib += r.liberati;
                salt += r.saltati;
            }
            Sessione.Liberati += lib;
            Sessione.Aggiorna();
            _esito.Text = "Fatto: liberati " + Formato.Byte(lib) + "." + (salt > 0 ? " (" + salt + " elementi in uso lasciati stare)" : "");
            Mostra("inizio");
        }
    }

    internal class ModuloMonitor : Modulo
    {
        private readonly Anello _cpu = new Anello { Etichetta = "CPU", Colore = Tema.Hex("#0F9AA8") };
        private readonly Anello _ram = new Anello { Etichetta = "Memoria", Colore = Tema.Blu };
        private readonly Anello _disco = new Anello { Etichetta = "Disco", Colore = Tema.Viola };
        private readonly Anello _batteria = new Anello { Etichetta = "Batteria", Colore = Tema.Verde };
        private readonly Elenco _proc = new Elenco(false);
        private readonly LettoreCpu _lettore = new LettoreCpu();
        private readonly System.Windows.Forms.Timer _timer = new System.Windows.Forms.Timer { Interval = 2000 };
        private readonly Label _acceso = Crea.Etichetta("", Tema.Testo, Tema.Tenue);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private bool _perMemoria;
        private int _giro;

        public ModuloMonitor() : base(Sezione.Di("monitor"))
        {
            var anelli = new FlowLayoutPanel { Dock = DockStyle.Top, Height = Tema.S(214), BackColor = Tema.Sfondo, Padding = new Padding(Tema.S(30), Tema.S(4), 0, 0), WrapContents = false };
            anelli.Controls.AddRange(new Control[] { _cpu, _ram, _disco, _batteria });
            var riga = new Panel { Dock = DockStyle.Top, Height = Tema.S(40), BackColor = Tema.Sfondo };
            _acceso.Location = new Point(Tema.S(30), Tema.S(10));
            var scelta = Crea.Scelta("Ordina per CPU", "Ordina per memoria");
            scelta.Location = new Point(Tema.S(560), Tema.S(4));
            scelta.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            scelta.SelectedIndexChanged += (s, e) => { _perMemoria = scelta.SelectedIndex == 1; AggiornaProcessi(); };
            riga.Controls.AddRange(new Control[] { _acceso, scelta });
            riga.Resize += (s, e) => scelta.Left = riga.Width - scelta.Width - Tema.S(24);
            _proc.Colonne(("Programma", 360, HorizontalAlignment.Left), ("CPU", 90, HorizontalAlignment.Right), ("Memoria", 120, HorizontalAlignment.Right));
            var chiudi = new Bottone("Chiudi");
            chiudi.Click += (s, e) => Chiudi(false);
            var forza = new Bottone("Forza chiusura", StileBottone.Pericolo);
            forza.Click += (s, e) => Chiudi(true);
            _barra.Stato.Text = "Chiudi solo i programmi che riconosci: quelli di sistema servono a Windows.";
            _barra.Azioni.Controls.AddRange(new Control[] { chiudi, forza });
            Controls.Add(Crea.Cornice(_proc));
            Controls.Add(riga);
            Controls.Add(anelli);
            Controls.Add(_barra);
            Completa();
            _timer.Tick += (s, e) => Aggiorna();
            VisibleChanged += (s, e) => { _timer.Enabled = Visible; if (Visible) Aggiorna(); };
        }

        private void Aggiorna()
        {
            if (!Visible) return;
            var cpu = _lettore.Campiona();
            _cpu.Valore = cpu;
            _cpu.Centro = Formato.Percento(cpu);
            _cpu.Dettaglio = Environment.ProcessorCount + " processori logici";
            _cpu.Colore = cpu > 0.85 ? Tema.Rosso : cpu > 0.6 ? Tema.Arancio : Tema.Hex("#0F9AA8");
            var (usata, totale) = Prestazioni.Memoria();
            double fm = totale > 0 ? (double)usata / totale : 0;
            _ram.Valore = fm;
            _ram.Centro = Formato.Percento(fm);
            _ram.Dettaglio = Formato.Byte(usata) + " di " + Formato.Byte(totale);
            _ram.Colore = fm > 0.88 ? Tema.Rosso : fm > 0.75 ? Tema.Arancio : Tema.Blu;
            var (libero, tot) = Prestazioni.Disco();
            double fd = tot > 0 ? 1 - (double)libero / tot : 0;
            _disco.Valore = fd;
            _disco.Centro = Formato.Percento(fd);
            _disco.Dettaglio = Formato.Byte(libero) + " liberi";
            var b = Prestazioni.Batteria();
            _batteria.Visible = b.HasValue;
            if (b.HasValue)
            {
                _batteria.Valore = b.Value.percento / 100.0;
                _batteria.Centro = b.Value.percento + "%";
                _batteria.Dettaglio = b.Value.inCarica ? "In carica" : "A batteria";
                _batteria.Colore = b.Value.percento < 20 ? Tema.Rosso : Tema.Verde;
            }
            var a = Prestazioni.Acceso;
            _acceso.Text = "Acceso da " + (a.Days > 0 ? a.Days + (a.Days == 1 ? " giorno e " : " giorni e ") : "") + a.Hours + " ore e " + a.Minutes + " minuti"
                           + (a.TotalDays > 7 ? "  ·  Un riavvio ogni tanto aiuta Windows a installare gli aggiornamenti." : "");
            if (_giro++ % 2 == 0) AggiornaProcessi();
        }

        private async void AggiornaProcessi()
        {
            var perMem = _perMemoria;
            var lista = await Task.Run(() => Prestazioni.Processi(perMem));
            var sel = _proc.SelectedItems.Count > 0 ? ((Processo)_proc.SelectedItems[0].Tag).Nome : null;
            _proc.BeginUpdate();
            _proc.Items.Clear();
            foreach (var p in lista)
            {
                var it = new ListViewItem(new[] { p.Nome, (p.Cpu * 100).ToString("0.0") + "%", Formato.Byte(p.Memoria) }) { Tag = p };
                _proc.Items.Add(it);
                if (p.Nome == sel) it.Selected = true;
            }
            _proc.EndUpdate();
        }

        private void Chiudi(bool forzato)
        {
            if (_proc.SelectedItems.Count == 0) { _barra.Stato.Text = "Scegli prima un programma dall'elenco."; return; }
            var p = (Processo)_proc.SelectedItems[0].Tag;
            if (forzato && MessageBox.Show(FindForm(), "Forzo la chiusura di " + p.Nome + "?\n\nI documenti non salvati andranno persi.", "PuliPC",
                                           MessageBoxButtons.OKCancel, MessageBoxIcon.Warning) != DialogResult.OK) return;
            _barra.Stato.Text = Prestazioni.Chiudi(p, forzato);
            AggiornaProcessi();
        }
    }
}
