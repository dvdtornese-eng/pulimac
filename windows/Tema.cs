// Tema.cs
// Colori, caratteri, icone e piccole funzioni di disegno usate da tutta l'interfaccia.
// Per cambiare l'aspetto di PuliPC basta modificare i valori qui.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace PuliPC
{
    internal static class Tema
    {
        // Palette (stessa famiglia di tornil: notte, ambra, ghiaccio)
        public static readonly Color Notte = Hex("#0E1538");
        public static readonly Color NotteChiara = Hex("#1A2252");
        public static readonly Color Sfondo = Hex("#F5F6FB");
        public static readonly Color Carta = Color.White;
        public static readonly Color Inchiostro = Hex("#161B3D");
        public static readonly Color Tenue = Hex("#646A8C");
        public static readonly Color Linea = Hex("#E1E4F0");
        public static readonly Color Ambra = Hex("#FFB347");
        public static readonly Color Ghiaccio = Hex("#A9E4FF");
        public static readonly Color Blu = Hex("#2457C5");
        public static readonly Color Verde = Hex("#1E9E5A");
        public static readonly Color Arancio = Hex("#D9780B");
        public static readonly Color Rosso = Hex("#D23F4C");
        public static readonly Color Viola = Hex("#7B4BD8");

        public static Font Testo, TestoPiccolo, Grassetto, Titolo, Grande, Enorme, Icone, IconeGrandi, Mono;
        public static float Scala = 1f;

        public static void Inizializza()
        {
            using (var g = Graphics.FromHwnd(IntPtr.Zero)) Scala = g.DpiX / 96f;
            Testo = new Font("Segoe UI", 10f);
            TestoPiccolo = new Font("Segoe UI", 8.75f);
            Grassetto = new Font("Segoe UI Semibold", 10.5f);
            Titolo = new Font("Segoe UI Semibold", 19f);
            Grande = new Font("Segoe UI Semibold", 14f);
            Enorme = new Font("Segoe UI Semibold", 26f);
            Icone = new Font(FontIcone(), 12f);
            IconeGrandi = new Font(FontIcone(), 22f);
            Mono = new Font("Consolas", 9.5f);
        }

        /// <summary>Su Windows 11 c'è "Segoe Fluent Icons", su Windows 10 "Segoe MDL2 Assets" (stessi codici).</summary>
        private static string FontIcone()
        {
            foreach (var f in FontFamily.Families)
                if (f.Name == "Segoe Fluent Icons") return f.Name;
            return "Segoe MDL2 Assets";
        }

        /// <summary>Converte una misura pensata a 96 dpi nella misura reale dello schermo.</summary>
        public static int S(int px) => (int)Math.Round(px * Scala);

        public static Color Hex(string h)
        {
            h = h.TrimStart('#');
            return Color.FromArgb(Convert.ToInt32(h.Substring(0, 2), 16), Convert.ToInt32(h.Substring(2, 2), 16), Convert.ToInt32(h.Substring(4, 2), 16));
        }

        public static Color Mescola(Color a, Color b, float t)
        {
            return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }

        public static GraphicsPath Arrotondato(RectangleF r, float raggio)
        {
            var p = new GraphicsPath();
            float d = Math.Min(raggio * 2, Math.Min(r.Width, r.Height));
            if (d <= 1) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void Qualita(Graphics g)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        }

        public static void TestoCentrato(Graphics g, string testo, Font f, Color c, Rectangle r)
        {
            TextRenderer.DrawText(g, testo, f, r, c, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter
                                                     | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
        }
    }

    /// <summary>Codici delle icone di "Segoe MDL2 Assets" / "Segoe Fluent Icons".</summary>
    internal static class Glifo
    {
        public const string Scansione = "";
        public const string Monitor = "";
        public const string Spazzatura = "";
        public const string Privacy = "";
        public const string Cestino = "";
        public const string Scudo = "";
        public const string Avvio = "";
        public const string Manutenzione = "";
        public const string Programmi = "";
        public const string Aggiornamenti = "";
        public const string Spazio = "";
        public const string FileGrandi = "";
        public const string Download = "";
        public const string Duplicati = "";
        public const string Impostazioni = "";
        public const string Cerca = "";
        public const string Ok = "";
        public const string Avviso = "";
        public const string Info = "";
        public const string Fulmine = "";
        public const string Admin = "";
        public const string Apri = "";
        public const string Cartella = "";
        public const string Chiudi = "";
        public const string Freccia = "";
        public const string Su = "";
    }
}
