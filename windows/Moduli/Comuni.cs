// Moduli/Comuni.cs
// Pezzi usati da più sezioni: elenco di file con barra "Sposta nel Cestino",
// riga di un controllo di sicurezza, piccole finestre di conferma.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    /// <summary>Elenco di file con caselle e barra in basso (selezione, Esplora, Cestino).</summary>
    internal class PannelloFile : Panel
    {
        public readonly Elenco Elenco = new Elenco(true);
        public readonly BarraInferiore Barra = new BarraInferiore();
        public event Action<List<Voce>> Spostati;
        public Func<string> AvvisoSelezione; // testo extra di avvertimento (es. duplicati: tutte le copie selezionate)
        private readonly Bottone _cestino;
        private bool _carico;

        public PannelloFile(Color colore, bool mostraData = true, string titoloData = "Data")
        {
            Dock = DockStyle.Fill;
            BackColor = Tema.Sfondo;
            Elenco.Colonne(("Nome", 300, HorizontalAlignment.Left), ("Cartella", 360, HorizontalAlignment.Left),
                           ("Dimensione", 100, HorizontalAlignment.Right), (mostraData ? titoloData : "", mostraData ? 120 : 0, HorizontalAlignment.Left));
            Elenco.ChiaveOrdine = (i, c) => c == 2 ? (IComparable)((Voce)i.Tag).Byte : c == 3 ? (IComparable)(((Voce)i.Tag).Data ?? DateTime.MinValue) : null;
            Elenco.ItemChecked += (s, e) => { if (!_carico) AggiornaStato(); };
            Elenco.DoubleClick += (s, e) => { if (Elenco.FocusedItem?.Tag is Voce v) Sistema.MostraInEsplora(v.Percorso); };

            var tutti = new Bottone("Seleziona tutto");
            tutti.Click += (s, e) => Spunta(true);
            var nessuno = new Bottone("Nessuno");
            nessuno.Click += (s, e) => Spunta(false);
            var esplora = new Bottone("Mostra in Esplora");
            esplora.Click += (s, e) => { if (Elenco.FocusedItem?.Tag is Voce v) Sistema.MostraInEsplora(v.Percorso); };
            _cestino = new Bottone("Sposta nel Cestino", StileBottone.Pericolo);
            _cestino.Click += async (s, e) => await Cestina();
            Barra.Azioni.Controls.AddRange(new Control[] { tutti, nessuno, esplora, _cestino });
            Controls.Add(Crea.Cornice(Elenco));
            Controls.Add(Barra);
            AggiornaStato();
        }

        public void Carica(IEnumerable<Voce> voci, Func<Voce, ListViewGroup> gruppo = null, Func<Voce, bool> spuntata = null)
        {
            _carico = true;
            Elenco.BeginUpdate();
            Elenco.Items.Clear();
            Elenco.Groups.Clear();
            var gruppi = new Dictionary<string, ListViewGroup>();
            foreach (var v in voci)
            {
                var it = new ListViewItem(new[] { v.Nome, Percorsi.Corto(v.Cartella), Formato.Byte(v.Byte), Formato.Data(v.Data) }) { Tag = v };
                if (gruppo != null)
                {
                    var g = gruppo(v);
                    if (!gruppi.ContainsKey(g.Name)) { gruppi[g.Name] = g; Elenco.Groups.Add(g); }
                    it.Group = gruppi[g.Name];
                }
                it.Checked = spuntata?.Invoke(v) ?? false;
                Elenco.Items.Add(it);
            }
            Elenco.EndUpdate();
            _carico = false;
            AggiornaStato();
        }

        public void Spunta(bool si)
        {
            _carico = true;
            Elenco.BeginUpdate();
            foreach (ListViewItem i in Elenco.Items) i.Checked = si;
            Elenco.EndUpdate();
            _carico = false;
            AggiornaStato();
        }

        public void SpuntaSe(Func<Voce, bool> regola)
        {
            _carico = true;
            Elenco.BeginUpdate();
            foreach (ListViewItem i in Elenco.Items) i.Checked = regola((Voce)i.Tag);
            Elenco.EndUpdate();
            _carico = false;
            AggiornaStato();
        }

        public List<Voce> Scelte => Elenco.Spuntati.Select(i => (Voce)i.Tag).ToList();

        public void AggiornaStato()
        {
            var sel = Scelte;
            var extra = AvvisoSelezione?.Invoke();
            Barra.Stato.Text = Elenco.Items.Count == 0 ? "" :
                "Selezionati: " + Formato.Elementi(sel.Count) + " · " + Formato.Byte(sel.Sum(v => v.Byte)) + (string.IsNullOrEmpty(extra) ? "" : "   ⚠ " + extra);
            Barra.Stato.ForeColor = string.IsNullOrEmpty(extra) ? Tema.Tenue : Tema.Arancio;
            _cestino.Enabled = sel.Count > 0;
        }

        private async Task Cestina()
        {
            var sel = Scelte;
            if (sel.Count == 0) return;
            var ok = MessageBox.Show(FindForm(), "Sposto " + Formato.Elementi(sel.Count) + " (" + Formato.Byte(sel.Sum(v => v.Byte)) + ") nel Cestino?\n\n"
                                     + "Restano recuperabili dal Cestino finché non lo svuoti.", "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Question);
            if (ok != DialogResult.OK) return;
            _cestino.Enabled = false;
            Barra.Stato.Text = "Sposto nel Cestino…";
            var r = await Task.Run(() => Pulitore.CestinaTutte(sel));
            var spostati = new HashSet<Voce>(r.spostate);
            _carico = true;
            foreach (var it in Elenco.Items.Cast<ListViewItem>().Where(i => spostati.Contains((Voce)i.Tag)).ToList()) Elenco.Items.Remove(it);
            _carico = false;
            Sessione.Aggiorna();
            Spostati?.Invoke(r.spostate);
            AggiornaStato();
            Barra.Stato.ForeColor = r.nonSpostate == 0 ? Tema.Verde : Tema.Arancio;
            Barra.Stato.Text = "Nel Cestino: " + Formato.Elementi(r.spostate.Count) + " (" + Formato.Byte(r.spostate.Sum(v => v.Byte)) + ")"
                               + (r.nonSpostate > 0 ? " · non spostati: " + r.nonSpostate + " (in uso o protetti)" : "");
        }
    }

    /// <summary>Riga di un controllo (sicurezza): icona colorata, titolo, dettaglio e pulsante facoltativo.</summary>
    internal class RigaControllo : Panel
    {
        public RigaControllo(Controllo c, int larghezza)
        {
            BackColor = Tema.Carta;
            Width = larghezza;
            Height = Tema.S(66);
            Margin = new Padding(0, 0, 0, 1);
            var colore = c.Livello == Livello.Ok ? Tema.Verde : c.Livello == Livello.Avviso ? Tema.Arancio : Tema.Blu;
            var glifo = c.Livello == Livello.Ok ? Glifo.Ok : c.Livello == Livello.Avviso ? Glifo.Avviso : Glifo.Info;
            var ico = Crea.Etichetta(glifo, Tema.Grande, colore);
            ico.Font = new Font(Tema.Icone.FontFamily, 15f);
            ico.Location = new Point(Tema.S(16), Tema.S(18));
            var titolo = Crea.Etichetta(c.Titolo, Tema.Grassetto);
            titolo.Location = new Point(Tema.S(54), Tema.S(10));
            var dett = Crea.Etichetta(c.Dettaglio, Tema.Testo, Tema.Tenue, false);
            dett.Location = new Point(Tema.S(54), Tema.S(34));
            dett.Size = new Size(larghezza - Tema.S(260), Tema.S(28));
            dett.AutoEllipsis = true;
            Controls.AddRange(new Control[] { ico, titolo, dett });
            if (!string.IsNullOrEmpty(c.Azione) && c.Livello != Livello.Ok)
            {
                var b = new Bottone("Apri impostazioni");
                b.Location = new Point(larghezza - b.Width - Tema.S(16), Tema.S(15));
                b.Anchor = AnchorStyles.Top | AnchorStyles.Right;
                b.Click += (s, e) => Sistema.Apri(c.Azione);
                Controls.Add(b);
            }
        }
    }

    internal static class Chiedi
    {
        /// <summary>Se ci sono programmi aperti che bloccano la pulizia, propone di chiuderli.</summary>
        public static async Task<bool> ChiudiProgrammi(IWin32Window owner, IEnumerable<string> processi)
        {
            var aperti = processi.Distinct(StringComparer.OrdinalIgnoreCase)
                                 .Where(p => Process.GetProcessesByName(p).Length > 0).ToList();
            if (aperti.Count == 0) return true;
            var r = MessageBox.Show(owner, "Sono aperti: " + string.Join(", ", aperti) + ".\n\nPer pulire tutto conviene chiuderli. Li chiudo io?\n\n"
                                    + "Sì = li chiudo e continuo · No = continuo lo stesso (alcuni file verranno saltati) · Annulla = mi fermo",
                                    "PuliPC", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            if (r == DialogResult.Cancel) return false;
            if (r == DialogResult.Yes)
            {
                foreach (var nome in aperti)
                    foreach (var p in Process.GetProcessesByName(nome))
                    {
                        try { if (p.MainWindowHandle != IntPtr.Zero) p.CloseMainWindow(); } catch { }
                        p.Dispose();
                    }
                await Task.Delay(2500);
                foreach (var nome in aperti)
                    foreach (var p in Process.GetProcessesByName(nome))
                    {
                        try { p.Kill(); } catch { }
                        p.Dispose();
                    }
                await Task.Delay(800);
            }
            return true;
        }
    }

    /// <summary>Pannello centrale per gli stati "vuoto" o "in corso".</summary>
    internal class Messaggio : Panel
    {
        private readonly Label _testo;
        private readonly Rotella _rotella;
        private readonly Label _icona;

        public Messaggio(Color colore)
        {
            Dock = DockStyle.Fill;
            BackColor = Tema.Sfondo;
            _rotella = new Rotella(Tema.S(64)) { Colore = colore, Visible = false };
            _icona = Crea.Etichetta("", Tema.IconeGrandi, Tema.Mescola(colore, Tema.Sfondo, 0.35f));
            _testo = Crea.Etichetta("", Tema.Testo, Tema.Tenue, false);
            _testo.TextAlign = ContentAlignment.TopCenter;
            Controls.AddRange(new Control[] { _rotella, _icona, _testo });
            Resize += (s, e) => Disponi();
        }

        public void Mostra(string testo, string glifo = null, bool attesa = false)
        {
            _testo.Text = testo;
            _icona.Text = glifo ?? "";
            _icona.Visible = !attesa && glifo != null;
            _rotella.Visible = attesa;
            Disponi();
        }

        private void Disponi()
        {
            int cx = Width / 2, cy = Height / 2 - Tema.S(40);
            _rotella.Location = new Point(cx - _rotella.Width / 2, cy - _rotella.Height / 2);
            _icona.Location = new Point(cx - _icona.Width / 2, cy - _icona.Height / 2);
            _testo.Size = new Size(Math.Min(Width - Tema.S(40), Tema.S(620)), Tema.S(80));
            _testo.Location = new Point(cx - _testo.Width / 2, cy + Tema.S(46));
        }
    }
}
