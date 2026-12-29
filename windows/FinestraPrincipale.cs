// FinestraPrincipale.cs
// La finestra di PuliPC: barra laterale disegnata a mano a sinistra, sezione aperta a destra.
// Ogni sezione viene creata la prima volta che la apri e poi resta in memoria (così i risultati non si perdono).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace PuliPC
{
    internal class FinestraPrincipale : Form
    {
        private readonly BarraLaterale _barra;
        private readonly Panel _contenuto;
        private readonly Dictionary<string, Modulo> _moduli = new Dictionary<string, Modulo>();
        public static FinestraPrincipale Istanza;

        public FinestraPrincipale()
        {
            Istanza = this;
            Text = "PuliPC" + (Sistema.Amministratore ? " (amministratore)" : "");
            Font = Tema.Testo;
            BackColor = Tema.Sfondo;
            StartPosition = FormStartPosition.CenterScreen;
            MinimumSize = new Size(Tema.S(1000), Tema.S(660));
            Size = new Size(Tema.S(1180), Tema.S(760));
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            DoubleBuffered = true;

            _contenuto = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo };
            _barra = new BarraLaterale { Dock = DockStyle.Left, Width = Tema.S(258) };
            _barra.Scelta += Apri;
            Controls.Add(_contenuto);
            Controls.Add(_barra);
            Sessione.Cambiata += () => { if (IsHandleCreated) BeginInvoke(new Action(_barra.Invalidate)); };
            Shown += (s, e) => Apri("scansione");
            // Solo per le prove automatiche: PULIPC_PROVA=cartella apre ogni sezione e ne salva un'immagine
            var prova = Environment.GetEnvironmentVariable("PULIPC_PROVA");
            if (!string.IsNullOrEmpty(prova)) Shown += async (s, e) => await Prova(prova);
        }

        private async System.Threading.Tasks.Task Prova(string cartella)
        {
            foreach (var sez in Sezione.Tutte)
            {
                Apri(sez.Id);
                await System.Threading.Tasks.Task.Delay(sez.Id == "scansione" ? 1500 : 4000);
                using (var bmp = new Bitmap(Width, Height))
                {
                    using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(Location, Point.Empty, Size);
                    bmp.Save(System.IO.Path.Combine(cartella, "pulipc-" + sez.Id + ".png"));
                }
            }
            Close();
        }

        public void Apri(string id)
        {
            _barra.Selezionata = id;
            if (!_moduli.TryGetValue(id, out var m))
            {
                m = CreaModulo(id);
                m.Dock = DockStyle.Fill;
                _moduli[id] = m;
            }
            _contenuto.SuspendLayout();
            foreach (Control c in _contenuto.Controls.Cast<Control>().ToList()) if (c != m) _contenuto.Controls.Remove(c);
            if (!_contenuto.Controls.Contains(m)) _contenuto.Controls.Add(m);
            _contenuto.ResumeLayout();
            m.Mostrato();
        }

        private Modulo CreaModulo(string id)
        {
            switch (id)
            {
                case "scansione": return new ModuloScansione();
                case "monitor": return new ModuloMonitor();
                case "spazzatura": return new ModuloSpazzatura(Sezione.Di("spazzatura"), Categorie.Tutte, privacy: false);
                case "privacy": return new ModuloSpazzatura(Sezione.Di("privacy"), Categorie.Privacy, privacy: true);
                case "cestino": return new ModuloCestino();
                case "sicurezza": return new ModuloSicurezza();
                case "avvio": return new ModuloAvvio();
                case "manutenzione": return new ModuloManutenzione();
                case "programmi": return new ModuloProgrammi();
                case "aggiornamenti": return new ModuloAggiornamenti();
                case "spazio": return new ModuloSpazio();
                case "grandi": return new ModuloFileGrandi();
                case "download": return new ModuloDownload();
                case "duplicati": return new ModuloDuplicati();
                default: return new ModuloImpostazioni();
            }
        }
    }

    /// <summary>Base di ogni sezione: intestazione in alto e metodo chiamato quando viene mostrata.</summary>
    internal class Modulo : UserControl
    {
        public readonly Sezione Sezione;
        protected readonly Intestazione Testa;
        private bool _primaVolta = true;

        protected Modulo(Sezione s)
        {
            Sezione = s;
            BackColor = Tema.Sfondo;
            Font = Tema.Testo;
            DoubleBuffered = true;
            Testa = new Intestazione(s);
        }

        /// <summary>Da chiamare alla fine del costruttore: l'intestazione va aggiunta per ultima per stare in cima.</summary>
        protected void Completa()
        {
            Controls.Add(Testa);
        }

        public void Mostrato()
        {
            bool prima = _primaVolta;
            _primaVolta = false;
            AlMostrare(prima);
        }

        protected virtual void AlMostrare(bool primaVolta) { }

        protected Bottone AggiungiAzione(string testo, StileBottone stile, EventHandler clic, Color? colore = null)
        {
            var b = new Bottone(testo, stile, colore ?? Sezione.Colore);
            b.Click += clic;
            Testa.Azioni.Controls.Add(b);
            return b;
        }
    }

    /// <summary>Barra laterale: gruppi, sezioni con icone colorate, disco e totali della sessione.</summary>
    internal class BarraLaterale : Control
    {
        public event Action<string> Scelta;
        private string _sel = "scansione";
        private string _sopra;
        private readonly List<(Rectangle r, string id)> _zone = new List<(Rectangle, string)>();
        private int _scorri;

        public BarraLaterale()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            BackColor = Tema.Notte;
            Cursor = Cursors.Hand;
            TabStop = true;
        }

        public string Selezionata { get => _sel; set { _sel = value; Invalidate(); } }

        private int AltezzaFondo => Tema.S(118);

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Tema.Notte);
            Tema.Qualita(g);
            _zone.Clear();

            // marchio
            using (var f = new Font("Segoe UI Semibold", 17f))
                TextRenderer.DrawText(g, "PuliPC", f, new Point(Tema.S(22), Tema.S(18)), Color.White, TextFormatFlags.NoPrefix);
            using (var b = new SolidBrush(Tema.Ambra)) g.FillEllipse(b, Tema.S(118), Tema.S(30), Tema.S(8), Tema.S(8));

            var area = new Rectangle(0, Tema.S(64), Width, Height - Tema.S(64) - AltezzaFondo);
            g.SetClip(area);
            int y = area.Top - _scorri;
            foreach (var gruppo in Sezione.Tutte.GroupBy(s => s.Gruppo))
            {
                TextRenderer.DrawText(g, gruppo.Key.ToUpperInvariant(), Tema.TestoPiccolo, new Point(Tema.S(24), y + Tema.S(10)),
                                      Tema.Mescola(Tema.Ghiaccio, Tema.Notte, 0.45f), TextFormatFlags.NoPrefix);
                y += Tema.S(32);
                foreach (var s in gruppo)
                {
                    var r = new Rectangle(Tema.S(12), y, Width - Tema.S(24), Tema.S(36));
                    _zone.Add((r, s.Id));
                    bool sel = s.Id == _sel, sopra = s.Id == _sopra;
                    if (sel || sopra)
                        using (var p = Tema.Arrotondato(r, Tema.S(9)))
                        using (var b = new SolidBrush(sel ? Tema.NotteChiara : Color.FromArgb(40, Tema.NotteChiara)))
                            g.FillPath(b, p);
                    if (sel)
                        using (var b = new SolidBrush(Tema.Ambra))
                            g.FillRectangle(b, r.X, r.Y + Tema.S(9), Tema.S(3), r.Height - Tema.S(18));
                    TextRenderer.DrawText(g, s.Glifo, Tema.Icone, new Rectangle(r.X + Tema.S(12), r.Y, Tema.S(26), r.Height),
                                          Tema.Mescola(s.Colore, Color.White, 0.35f), TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
                    TextRenderer.DrawText(g, s.Titolo, sel ? Tema.Grassetto : Tema.Testo, new Rectangle(r.X + Tema.S(44), r.Y, r.Width - Tema.S(48), r.Height),
                                          sel ? Color.White : Tema.Mescola(Color.White, Tema.Notte, 0.18f),
                                          TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis);
                    y += Tema.S(38);
                }
            }
            _contenutoAlto = y + _scorri - area.Top;
            g.ResetClip();

            // disco e sessione in fondo
            int top = Height - AltezzaFondo;
            using (var pen = new Pen(Color.FromArgb(50, Tema.Ghiaccio))) g.DrawLine(pen, Tema.S(20), top, Width - Tema.S(20), top);
            var (libero, totale) = Prestazioni.Disco();
            double usato = totale > 0 ? 1 - (double)libero / totale : 0;
            TextRenderer.DrawText(g, "Disco " + Percorsi.Disco.TrimEnd('\\'), Tema.Grassetto,
                                  new Point(Tema.S(22), top + Tema.S(14)), Color.White, TextFormatFlags.NoPrefix);
            var barra = new Rectangle(Tema.S(22), top + Tema.S(42), Width - Tema.S(44), Tema.S(8));
            using (var p = Tema.Arrotondato(barra, Tema.S(4)))
            using (var b = new SolidBrush(Color.FromArgb(50, Tema.Ghiaccio))) g.FillPath(b, p);
            var piena = new Rectangle(barra.X, barra.Y, Math.Max(Tema.S(8), (int)(barra.Width * usato)), barra.Height);
            using (var p = Tema.Arrotondato(piena, Tema.S(4)))
            using (var b = new SolidBrush(usato > 0.9 ? Tema.Rosso : usato > 0.75 ? Tema.Arancio : Tema.Ambra)) g.FillPath(b, p);
            TextRenderer.DrawText(g, Formato.Byte(libero) + " liberi su " + Formato.Byte(totale), Tema.TestoPiccolo,
                                  new Point(Tema.S(22), top + Tema.S(58)), Tema.Mescola(Color.White, Tema.Notte, 0.3f), TextFormatFlags.NoPrefix);
            if (Sessione.Liberati > 0 || Sessione.NelCestino > 0)
            {
                var t = (Sessione.Liberati > 0 ? "Liberati ora: " + Formato.Byte(Sessione.Liberati) : "")
                        + (Sessione.NelCestino > 0 ? (Sessione.Liberati > 0 ? " · " : "") + "nel Cestino: " + Formato.Byte(Sessione.NelCestino) : "");
                TextRenderer.DrawText(g, t, Tema.TestoPiccolo, new Rectangle(Tema.S(22), top + Tema.S(80), Width - Tema.S(30), Tema.S(30)),
                                      Tema.Ambra, TextFormatFlags.NoPrefix | TextFormatFlags.WordBreak);
            }
        }

        private int _contenutoAlto;

        private string Colpito(Point p)
        {
            foreach (var z in _zone) if (z.r.Contains(p)) return z.id;
            return null;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            var id = Colpito(e.Location);
            if (id != _sopra) { _sopra = id; Invalidate(); }
            base.OnMouseMove(e);
        }

        protected override void OnMouseLeave(EventArgs e) { _sopra = null; Invalidate(); base.OnMouseLeave(e); }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            var id = Colpito(e.Location);
            if (id != null) Scelta?.Invoke(id);
            base.OnMouseClick(e);
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            int visibile = Height - Tema.S(64) - AltezzaFondo;
            int massimo = Math.Max(0, _contenutoAlto - visibile);
            _scorri = Math.Max(0, Math.Min(massimo, _scorri - e.Delta / 3));
            Invalidate();
            base.OnMouseWheel(e);
        }

        protected override bool IsInputKey(Keys k) => k == Keys.Up || k == Keys.Down || base.IsInputKey(k);

        protected override void OnKeyDown(KeyEventArgs e)
        {
            int i = Sezione.Tutte.FindIndex(s => s.Id == _sel);
            if (e.KeyCode == Keys.Down && i < Sezione.Tutte.Count - 1) Scelta?.Invoke(Sezione.Tutte[i + 1].Id);
            if (e.KeyCode == Keys.Up && i > 0) Scelta?.Invoke(Sezione.Tutte[i - 1].Id);
            base.OnKeyDown(e);
        }
    }
}
