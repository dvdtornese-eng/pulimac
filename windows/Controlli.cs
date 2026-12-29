// Controlli.cs
// I pezzi grafici di PuliPC disegnati su misura: pulsanti arrotondati, anelli,
// schede, intestazione delle sezioni, barra in basso, elenchi e rotella di attesa.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace PuliPC
{
    internal enum StileBottone { Primario, Secondario, Pericolo, Link }

    /// <summary>Pulsante arrotondato con stato al passaggio del mouse, focus da tastiera e Invio/Spazio.</summary>
    internal class Bottone : Control, IButtonControl
    {
        private bool _sopra, _premuto;
        private StileBottone _stile = StileBottone.Secondario;
        private Color _colore = Tema.Blu;
        private string _glifo;
        public string Glifo { get => _glifo; set { _glifo = value; AdattaDimensioni(); Invalidate(); } }

        public Bottone(string testo, StileBottone stile = StileBottone.Secondario, Color? colore = null)
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint
                     | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor | ControlStyles.Selectable, true);
            Text = testo;
            _stile = stile;
            if (colore.HasValue) _colore = colore.Value;
            Font = stile == StileBottone.Link ? Tema.Testo : Tema.Grassetto;
            Cursor = Cursors.Hand;
            TabStop = true;
            Margin = new Padding(Tema.S(6), Tema.S(4), 0, Tema.S(4));
            AdattaDimensioni();
        }

        public Color Colore { get => _colore; set { _colore = value; Invalidate(); } }
        public StileBottone Stile { get => _stile; set { _stile = value; Invalidate(); } }
        public DialogResult DialogResult { get; set; }
        public void NotifyDefault(bool value) { }
        public void PerformClick() { if (Enabled) OnClick(EventArgs.Empty); }

        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); AdattaDimensioni(); Invalidate(); }

        private void AdattaDimensioni()
        {
            if (Font == null) return;
            var t = TextRenderer.MeasureText((Glifo != null ? "MM" : "") + (Text ?? ""), Font);
            Size = new Size(t.Width + Tema.S(_stile == StileBottone.Link ? 8 : 34), Math.Max(Tema.S(36), t.Height + Tema.S(14)));
        }

        protected override void OnMouseEnter(EventArgs e) { _sopra = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _sopra = false; _premuto = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { _premuto = true; Focus(); Invalidate(); } base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { _premuto = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { PerformClick(); e.Handled = true; }
            base.OnKeyDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            var r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Color fondo, testo, bordo;
            switch (_stile)
            {
                case StileBottone.Primario:
                case StileBottone.Pericolo:
                    var base0 = _stile == StileBottone.Pericolo ? Tema.Rosso : _colore;
                    fondo = _premuto ? Tema.Mescola(base0, Color.Black, 0.18f) : _sopra ? Tema.Mescola(base0, Color.White, 0.12f) : base0;
                    testo = Color.White;
                    bordo = fondo;
                    break;
                case StileBottone.Link:
                    fondo = Parent?.BackColor ?? Tema.Sfondo;
                    testo = _sopra ? Tema.Mescola(_colore, Color.Black, 0.2f) : _colore;
                    bordo = fondo;
                    break;
                default:
                    fondo = _premuto ? Tema.Mescola(Tema.Carta, Tema.Linea, 0.9f) : _sopra ? Tema.Mescola(Tema.Carta, Tema.Linea, 0.5f) : Tema.Carta;
                    testo = Tema.Inchiostro;
                    bordo = Tema.Mescola(Tema.Linea, Tema.Tenue, 0.25f);
                    break;
            }
            if (!Enabled)
            {
                fondo = Tema.Mescola(fondo, Tema.Sfondo, 0.55f);
                testo = Tema.Mescola(testo, Tema.Sfondo, 0.5f);
            }
            if (_stile != StileBottone.Link)
            {
                using (var p = Tema.Arrotondato(r, Tema.S(9)))
                using (var b = new SolidBrush(fondo))
                using (var pen = new Pen(bordo))
                {
                    g.FillPath(b, p);
                    g.DrawPath(pen, p);
                }
            }
            if (Focused && ShowFocusCues)
            {
                using (var p = Tema.Arrotondato(new RectangleF(2, 2, Width - 5, Height - 5), Tema.S(7)))
                using (var pen = new Pen(Tema.Ambra, 2f))
                    g.DrawPath(pen, p);
            }
            var area = ClientRectangle;
            if (Glifo != null)
            {
                var tw = TextRenderer.MeasureText(Text, Font).Width;
                var gw = Tema.S(22);
                int x0 = (Width - tw - gw) / 2;
                TextRenderer.DrawText(g, Glifo, Tema.Icone, new Rectangle(x0, 0, gw, Height), testo, TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
                TextRenderer.DrawText(g, Text, Font, new Rectangle(x0 + gw, 0, tw + 4, Height), testo, TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
            }
            else
            {
                Tema.TestoCentrato(g, Text, Font, testo, area);
            }
        }
    }

    /// <summary>Anello di avanzamento (CPU, memoria, disco…).</summary>
    internal class Anello : Control
    {
        private double _valore;
        public Color Colore = Tema.Blu;
        public string Centro = "";
        public string Etichetta = "";
        public string Dettaglio = "";

        public Anello()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Size = new Size(Tema.S(170), Tema.S(200));
        }

        public double Valore { get => _valore; set { _valore = Math.Max(0, Math.Min(1, value)); Invalidate(); } }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            int lato = Math.Min(Width, Height - Tema.S(52)) - Tema.S(16);
            float sp = Tema.S(12);
            var r = new RectangleF((Width - lato) / 2f + sp / 2, Tema.S(6) + sp / 2, lato - sp, lato - sp);
            using (var pen = new Pen(Color.FromArgb(38, Colore), sp)) g.DrawEllipse(pen, r);
            if (_valore > 0.002)
                using (var pen = new Pen(Colore, sp) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    g.DrawArc(pen, r, -90, (float)(360 * _valore));
            var centro = new Rectangle((int)r.X, (int)r.Y, (int)r.Width, (int)r.Height);
            Tema.TestoCentrato(g, Centro, Tema.Grande, Tema.Inchiostro, centro);
            int y = (int)(r.Bottom + sp / 2 + Tema.S(6));
            Tema.TestoCentrato(g, Etichetta, Tema.Grassetto, Tema.Inchiostro, new Rectangle(0, y, Width, Tema.S(22)));
            Tema.TestoCentrato(g, Dettaglio, Tema.TestoPiccolo, Tema.Tenue, new Rectangle(0, y + Tema.S(22), Width, Tema.S(20)));
        }
    }

    /// <summary>Quadrato arrotondato colorato con un'icona bianca (intestazioni e schede).</summary>
    internal class IconaQuadrata : Control
    {
        public Color Colore;
        public string Glifo;

        public IconaQuadrata(string glifo, Color colore, int lato)
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Glifo = glifo;
            Colore = colore;
            Size = new Size(lato, lato);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            var r = new RectangleF(0, 0, Width - 1, Height - 1);
            using (var p = Tema.Arrotondato(r, Width * 0.26f))
            using (var b = new LinearGradientBrush(r, Tema.Mescola(Colore, Color.White, 0.25f), Colore, 45f))
                g.FillPath(b, p);
            using (var f = new Font(Tema.Icone.FontFamily, Width * 0.38f / Tema.Scala))
                Tema.TestoCentrato(g, Glifo, f, Color.White, ClientRectangle);
        }
    }

    /// <summary>Scheda bianca con bordo e titolo colorato.</summary>
    internal class Scheda : Panel
    {
        public string Titolo;
        public string Glifo;
        public Color Colore;

        public Scheda(string titolo, string glifo, Color colore)
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Titolo = titolo;
            Glifo = glifo;
            Colore = colore;
            BackColor = Tema.Carta;
            Padding = new Padding(Tema.S(18), Tema.S(50), Tema.S(18), Tema.S(14));
            Margin = new Padding(Tema.S(8));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            var r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (var p = Tema.Arrotondato(r, Tema.S(14)))
            using (var b = new SolidBrush(Tema.Carta))
            using (var pen = new Pen(Tema.Mescola(Tema.Linea, Colore, 0.25f)))
            {
                g.FillPath(b, p);
                g.DrawPath(pen, p);
            }
            if (!string.IsNullOrEmpty(Titolo))
            {
                TextRenderer.DrawText(g, Glifo ?? "", Tema.Icone, new Rectangle(Tema.S(16), Tema.S(14), Tema.S(26), Tema.S(26)), Colore,
                                      TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
                TextRenderer.DrawText(g, Titolo, Tema.Grassetto, new Rectangle(Tema.S(44), Tema.S(14), Width - Tema.S(56), Tema.S(26)), Colore,
                                      TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis);
            }
        }
    }

    /// <summary>Intestazione di ogni sezione: icona, titolo, sottotitolo e pulsanti a destra.</summary>
    internal class Intestazione : Panel
    {
        public readonly FlowLayoutPanel Azioni;

        public Intestazione(Sezione s)
        {
            Dock = DockStyle.Top;
            Height = Tema.S(92);
            BackColor = Tema.Sfondo;
            Padding = new Padding(Tema.S(26), Tema.S(20), Tema.S(22), Tema.S(8));
            var icona = new IconaQuadrata(s.Glifo, s.Colore, Tema.S(52)) { Location = new Point(Tema.S(26), Tema.S(22)) };
            _titolo = new Label { Text = s.Titolo, Font = Tema.Titolo, ForeColor = Tema.Inchiostro, AutoSize = false, AutoEllipsis = true, Location = new Point(Tema.S(92), Tema.S(18)), Height = Tema.S(38), BackColor = Tema.Sfondo };
            // Il sottotitolo va a capo (fino a due righe) se i pulsanti a destra rubano spazio
            _sotto = new Label { Text = s.Sottotitolo, Font = Tema.Testo, ForeColor = Tema.Tenue, AutoSize = false, AutoEllipsis = true, Location = new Point(Tema.S(94), Tema.S(56)), Height = Tema.S(34), BackColor = Tema.Sfondo };
            var titolo = _titolo; var sotto = _sotto;
            new ToolTip().SetToolTip(_sotto, s.Sottotitolo);
            Azioni = new FlowLayoutPanel
            {
                Dock = DockStyle.Right, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = false,
                FlowDirection = FlowDirection.LeftToRight, BackColor = Tema.Sfondo, Padding = new Padding(0, Tema.S(8), 0, 0),
            };
            Controls.Add(Azioni);
            Controls.Add(icona);
            Controls.Add(titolo);
            Controls.Add(sotto);
        }

        private readonly Label _titolo, _sotto;

        /// <summary>Titolo e sottotitolo occupano lo spazio libero a sinistra dei pulsanti.</summary>
        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e);
            if (_titolo == null || Azioni == null) return;
            int destra = (Azioni.Controls.Count > 0 ? Azioni.Left : Width - Padding.Right) - Tema.S(12);
            _titolo.Width = Math.Max(Tema.S(60), destra - _titolo.Left);
            _sotto.Width = Math.Max(Tema.S(60), destra - _sotto.Left);
        }
    }

    /// <summary>Barra in fondo alla sezione: testo di stato a sinistra, pulsanti a destra.</summary>
    internal class BarraInferiore : Panel
    {
        public readonly Label Stato;
        public readonly FlowLayoutPanel Azioni;

        public BarraInferiore()
        {
            Dock = DockStyle.Bottom;
            Height = Tema.S(64);
            BackColor = Tema.Carta;
            Padding = new Padding(Tema.S(22), Tema.S(10), Tema.S(18), Tema.S(10));
            Azioni = new FlowLayoutPanel
            {
                Dock = DockStyle.Right, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = false, BackColor = Tema.Carta,
            };
            Stato = new Label { Dock = DockStyle.Fill, Font = Tema.Testo, ForeColor = Tema.Tenue, TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true };
            Controls.Add(Stato);
            Controls.Add(Azioni);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            using (var pen = new Pen(Tema.Linea)) e.Graphics.DrawLine(pen, 0, 0, Width, 0);
        }
    }

    /// <summary>Rotella di attesa animata.</summary>
    internal class Rotella : Control
    {
        private readonly Timer _timer = new Timer { Interval = 30 };
        private float _angolo;
        public Color Colore = Tema.Blu;

        public Rotella(int lato)
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Size = new Size(lato, lato);
            _timer.Tick += (s, e) => { _angolo = (_angolo + 9) % 360; Invalidate(); };
        }

        protected override void OnVisibleChanged(EventArgs e)
        {
            base.OnVisibleChanged(e);
            _timer.Enabled = Visible;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.Clear(Parent?.BackColor ?? Tema.Sfondo);
            Tema.Qualita(g);
            float sp = Math.Max(3, Width / 10f);
            var r = new RectangleF(sp, sp, Width - sp * 2 - 1, Height - sp * 2 - 1);
            using (var pen = new Pen(Color.FromArgb(30, Colore), sp)) g.DrawEllipse(pen, r);
            using (var pen = new Pen(Colore, sp) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawArc(pen, r, _angolo, 100);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) _timer.Dispose();
            base.Dispose(disposing);
        }
    }

    /// <summary>Elenco a colonne con caselle, senza sfarfallio, ordinabile cliccando l'intestazione.</summary>
    internal class Elenco : ListView
    {
        private int _colonnaOrdine = -1;
        private bool _crescente = true;
        public Func<ListViewItem, int, IComparable> ChiaveOrdine;

        public Elenco(bool caselle = true)
        {
            DoubleBuffered = true;
            View = View.Details;
            FullRowSelect = true;
            CheckBoxes = caselle;
            HideSelection = false;
            BorderStyle = BorderStyle.None;
            Font = Tema.Testo;
            ForeColor = Tema.Inchiostro;
            BackColor = Tema.Carta;
            Dock = DockStyle.Fill;
            HeaderStyle = ColumnHeaderStyle.Clickable;
            ColumnClick += (s, e) =>
            {
                if (_colonnaOrdine == e.Column) _crescente = !_crescente; else { _colonnaOrdine = e.Column; _crescente = e.Column == 0; }
                ListViewItemSorter = new Confronto(this, e.Column, _crescente);
                Sort();
                ListViewItemSorter = null;
            };
        }

        public void Colonne(params (string titolo, int larghezza, HorizontalAlignment allineamento)[] c)
        {
            Columns.Clear();
            _elastica = -1;
            foreach (var x in c) Columns.Add(x.titolo, Tema.S(x.larghezza), x.allineamento);
            Adatta();
        }

        private int _elastica = -1;

        /// <summary>
        /// La colonna di testo più larga si allarga o si stringe per riempire lo spazio:
        /// niente barra orizzontale e niente colonna vuota a destra.
        /// </summary>
        public void Adatta()
        {
            if (Columns.Count == 0 || ClientSize.Width <= 0) return;
            if (_elastica < 0 || _elastica >= Columns.Count)
            {
                _elastica = 0;
                for (int i = 1; i < Columns.Count; i++)
                    if (Columns[i].TextAlign == HorizontalAlignment.Left && Columns[i].Width > Columns[_elastica].Width) _elastica = i;
            }
            int altre = 0;
            for (int i = 0; i < Columns.Count; i++) if (i != _elastica) altre += Columns[i].Width;
            int resto = ClientSize.Width - altre - 2;
            Columns[_elastica].Width = Math.Max(Tema.S(140), resto);
        }

        protected override void OnResize(EventArgs e)
        {
            base.OnResize(e);
            Adatta();
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            Adatta();
        }

        public IEnumerable<ListViewItem> Spuntati => Items.Cast<ListViewItem>().Where(i => i.Checked);

        private class Confronto : System.Collections.IComparer
        {
            private readonly Elenco _e; private readonly int _c; private readonly bool _cresc;
            public Confronto(Elenco e, int c, bool cresc) { _e = e; _c = c; _cresc = cresc; }
            public int Compare(object a, object b)
            {
                var x = (ListViewItem)a; var y = (ListViewItem)b;
                IComparable ka = _e.ChiaveOrdine?.Invoke(x, _c) ?? (x.SubItems.Count > _c ? x.SubItems[_c].Text : "");
                IComparable kb = _e.ChiaveOrdine?.Invoke(y, _c) ?? (y.SubItems.Count > _c ? y.SubItems[_c].Text : "");
                int r;
                try { r = ka.CompareTo(kb); } catch { r = string.Compare(ka?.ToString(), kb?.ToString(), StringComparison.CurrentCultureIgnoreCase); }
                return _cresc ? r : -r;
            }
        }
    }

    /// <summary>Piccoli aiuti per creare etichette e pannelli in modo uniforme.</summary>
    internal static class Crea
    {
        public static Label Etichetta(string testo, Font font = null, Color? colore = null, bool autoSize = true)
        {
            return new Label
            {
                Text = testo, Font = font ?? Tema.Testo, ForeColor = colore ?? Tema.Inchiostro, AutoSize = autoSize,
                BackColor = Color.Transparent, UseMnemonic = false,
            };
        }

        public static Label Paragrafo(string testo, Color? colore = null)
        {
            var l = Etichetta(testo, Tema.Testo, colore ?? Tema.Tenue, false);
            l.Dock = DockStyle.Top;
            l.AutoSize = true;
            l.MaximumSize = new Size(Tema.S(900), 0);
            l.Padding = new Padding(0, 0, 0, Tema.S(8));
            return l;
        }

        public static ComboBox Scelta(params string[] voci)
        {
            var c = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Font = Tema.Testo, Width = Tema.S(170), Margin = new Padding(Tema.S(6), Tema.S(8), 0, 0) };
            c.Items.AddRange(voci);
            if (voci.Length > 0) c.SelectedIndex = 0;
            return c;
        }

        /// <summary>Pannello che contiene un elenco con un bordo sottile, dentro i margini della sezione.</summary>
        public static Panel Cornice(Control dentro, int sinistra = 26, int destra = 22)
        {
            var esterno = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo, Padding = new Padding(Tema.S(sinistra), Tema.S(4), Tema.S(destra), Tema.S(14)) };
            var bordo = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Linea, Padding = new Padding(1) };
            dentro.Dock = DockStyle.Fill;
            bordo.Controls.Add(dentro);
            esterno.Controls.Add(bordo);
            return esterno;
        }
    }
}
