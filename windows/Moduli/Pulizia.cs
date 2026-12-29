// Moduli/Pulizia.cs
// Sezioni "Spazzatura di sistema" e "Privacy" (stesso funzionamento, categorie diverse) e "Cestino".
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    internal class ModuloSpazzatura : Modulo
    {
        private readonly Func<List<Categoria>> _fonte;
        private readonly bool _privacy;
        private List<Categoria> _categorie = new List<Categoria>();
        private readonly Elenco _elenco = new Elenco(true);
        private readonly Elenco _dettaglio = new Elenco(false);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly Messaggio _msg;
        private readonly Panel _corpo = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo };
        private readonly Bottone _analizza, _pulisci;
        private bool _carico;
        private CancellationTokenSource _stop;

        public ModuloSpazzatura(Sezione s, Func<List<Categoria>> fonte, bool privacy) : base(s)
        {
            _fonte = fonte;
            _privacy = privacy;
            _msg = new Messaggio(s.Colore);
            _analizza = AggiungiAzione("Analizza", StileBottone.Primario, async (o, e) => await Analizza());
            if (!Sistema.Amministratore && !privacy)
                AggiungiAzione("Riavvia come amministratore", StileBottone.Secondario, (o, e) => { if (Sistema.RiavviaComeAmministratore()) Application.Exit(); });

            _elenco.Colonne(("Categoria", 300, HorizontalAlignment.Left), ("Descrizione", 470, HorizontalAlignment.Left), ("Dimensione", 110, HorizontalAlignment.Right));
            _elenco.ChiaveOrdine = (i, c) => c == 2 ? (IComparable)((Categoria)i.Tag).Totale : null;
            _elenco.ItemCheck += (o, e) =>
            {
                if (_carico) return;
                var c = (Categoria)_elenco.Items[e.Index].Tag;
                if (!c.Disponibile || c.Totale == 0) e.NewValue = CheckState.Unchecked;
            };
            _elenco.ItemChecked += (o, e) => { if (!_carico) AggiornaStato(); };
            _elenco.SelectedIndexChanged += (o, e) => MostraDettaglio();
            _dettaglio.Colonne(("Cosa contiene", 640, HorizontalAlignment.Left), ("Dimensione", 110, HorizontalAlignment.Right));

            _pulisci = new Bottone("Pulisci", StileBottone.Primario, s.Colore);
            _pulisci.Click += async (o, e) => await Pulisci();
            _barra.Azioni.Controls.Add(_pulisci);

            var divisore = new SplitContainer { Dock = DockStyle.Fill, Orientation = Orientation.Horizontal, BackColor = Tema.Sfondo, SplitterWidth = Tema.S(6) };
            divisore.Panel1.Controls.Add(Crea.Cornice(_elenco));
            divisore.Panel2.Controls.Add(Crea.Cornice(_dettaglio));
            divisore.HandleCreated += (o, e) => { try { divisore.SplitterDistance = Math.Max(Tema.S(160), divisore.Height * 3 / 5); } catch { } };
            _corpo.Controls.Add(divisore);
            Controls.Add(_corpo);
            Controls.Add(_msg);
            Controls.Add(_barra);
            Completa();
            Stato("inizio");
        }

        private void Stato(string s)
        {
            _corpo.Visible = s == "risultati";
            _msg.Visible = s != "risultati";
            if (s == "inizio")
                _msg.Mostra(_privacy
                    ? "Premi Analizza per vedere le tracce lasciate dai browser e da Windows.\nPreferiti e password salvate non vengono mai toccati."
                    : "Premi Analizza: è di sola lettura, non cancella nulla.\nQuello che trovo si ricrea da solo quando serve.", Sezione.Glifo);
            _analizza.Enabled = s != "lavoro";
            _pulisci.Enabled = s == "risultati" && Scelte.Count > 0;
        }

        protected override async void AlMostrare(bool primaVolta)
        {
            if (primaVolta && _privacy) await Analizza();
        }

        private List<Categoria> Scelte => _elenco.Spuntati.Select(i => (Categoria)i.Tag).ToList();

        private async Task Analizza()
        {
            _stop?.Cancel();
            _stop = new CancellationTokenSource();
            var stop = _stop.Token;
            Stato("lavoro");
            _barra.Stato.Text = "";
            _categorie = _fonte();
            foreach (var c in _categorie)
            {
                _msg.Mostra("Analizzo: " + c.Nome + "…", null, true);
                await Task.Run(() => c.Analizza(stop));
                if (stop.IsCancellationRequested) return;
            }
            _carico = true;
            _elenco.BeginUpdate();
            _elenco.Items.Clear();
            foreach (var c in _categorie.OrderByDescending(x => x.Disponibile).ThenByDescending(x => x.Totale))
            {
                string dim = !c.Disponibile ? "serve admin" : c.Totale > 0 ? Formato.Byte(c.Totale) : "pulito";
                var it = new ListViewItem(new[] { c.Nome, c.Descrizione, dim }) { Tag = c, Checked = c.Disponibile && c.Consigliata && c.Totale > 0 };
                if (!c.Disponibile || c.Totale == 0) it.ForeColor = Tema.Tenue;
                _elenco.Items.Add(it);
            }
            _elenco.EndUpdate();
            _carico = false;
            Stato("risultati");
            AggiornaStato();
        }

        private void MostraDettaglio()
        {
            _dettaglio.BeginUpdate();
            _dettaglio.Items.Clear();
            if (_elenco.SelectedItems.Count > 0)
            {
                var c = (Categoria)_elenco.SelectedItems[0].Tag;
                foreach (var v in c.Trovati.Take(300))
                    _dettaglio.Items.Add(new ListViewItem(new[] { v.Percorso, Formato.Byte(v.Byte) }) { Tag = v });
                if (c.Trovati.Count > 300) _dettaglio.Items.Add(new ListViewItem(new[] { "…e altri " + (c.Trovati.Count - 300), "" }));
                if (!c.Disponibile) _dettaglio.Items.Add(new ListViewItem(new[] { "Per questa categoria riavvia PuliPC come amministratore.", "" }));
            }
            _dettaglio.EndUpdate();
        }

        private void AggiornaStato()
        {
            var sel = Scelte;
            _barra.Stato.ForeColor = Tema.Tenue;
            _barra.Stato.Text = "Selezionato: " + Formato.Byte(sel.Sum(c => c.Totale)) + " in " + sel.Count + (sel.Count == 1 ? " categoria" : " categorie")
                                + "   ·   Trovato in tutto: " + Formato.Byte(_categorie.Where(c => c.Disponibile).Sum(c => c.Totale));
            _pulisci.Enabled = sel.Count > 0;
        }

        private async Task Pulisci()
        {
            var sel = Scelte;
            if (sel.Count == 0) return;
            var testo = "Cancello definitivamente " + Formato.Byte(sel.Sum(c => c.Totale)) + "?\n\n"
                        + (_privacy ? "Le tracce non si potranno recuperare. Se hai scelto i cookie, dovrai rifare l'accesso ai siti."
                                    : "Sono file temporanei: Windows e le app li ricreano quando servono.");
            if (MessageBox.Show(FindForm(), testo, "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            if (!await Chiedi.ChiudiProgrammi(FindForm(), sel.SelectMany(c => c.Processi))) return;
            Stato("lavoro");
            long liberati = 0;
            int saltati = 0;
            foreach (var c in sel)
            {
                _msg.Mostra("Pulisco: " + c.Nome + "…", null, true);
                var r = await Task.Run(() => c.Pulisci());
                liberati += r.liberati;
                saltati += r.saltati;
            }
            Sessione.Liberati += liberati;
            Sessione.Aggiorna();
            Stato("inizio");
            _msg.Mostra("Fatto: liberati " + Formato.Byte(liberati) + "."
                        + (saltati > 0 ? "\n" + Formato.Elementi(saltati) + " in uso o protetti sono stati lasciati stare." : "")
                        + "\nPremi Analizza per controllare di nuovo.", Glifo.Ok);
        }

        public async Task<long> AnalizzaPerScansione(CancellationToken stop)
        {
            _categorie = _fonte();
            foreach (var c in _categorie) await Task.Run(() => c.Analizza(stop));
            return _categorie.Where(c => c.Disponibile).Sum(c => c.Totale);
        }
    }

    internal class ModuloCestino : Modulo
    {
        private readonly Label _stato = Crea.Etichetta("", Tema.Grande);
        private readonly Label _nota = Crea.Etichetta("", Tema.Testo, Tema.Tenue);
        private readonly Panel _centro = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo };
        private readonly IconaQuadrata _icona;
        private readonly FlowLayoutPanel _pulsanti = new FlowLayoutPanel { AutoSize = true, BackColor = Tema.Sfondo, WrapContents = false };

        public ModuloCestino() : base(Sezione.Di("cestino"))
        {
            _icona = new IconaQuadrata(Glifo.Cestino, Sezione.Colore, Tema.S(96));
            var apri = new Bottone("Apri il Cestino");
            apri.Click += (s, e) => Sistema.Apri("shell:RecycleBinFolder");
            var svuota = new Bottone("Svuota il Cestino", StileBottone.Pericolo);
            svuota.Click += (s, e) =>
            {
                var (b, n) = CestinoWindows.Stato();
                if (n == 0) { Aggiorna(); return; }
                if (MessageBox.Show(FindForm(), "Svuoto il Cestino" + (b > 0 ? " (" + Formato.Byte(b) + ")" : "") + "?\n\nL'operazione è definitiva.",
                                    "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning) != DialogResult.OK) return;
                bool ok = CestinoWindows.Svuota();
                if (ok)
                {
                    Sessione.Liberati += Math.Max(0, b);
                    Sessione.NelCestino = 0;
                    Sessione.Aggiorna();
                }
                Aggiorna();
                _nota.Text = ok ? "Cestino svuotato." : "Non sono riuscito a svuotarlo: prova dal Cestino sul desktop.";
                Disponi();
            };
            _pulsanti.Controls.AddRange(new Control[] { apri, svuota });
            _centro.Controls.AddRange(new Control[] { _icona, _stato, _nota, _pulsanti });
            _centro.Resize += (s, e) => Disponi();
            Controls.Add(_centro);
            Completa();
        }

        protected override void AlMostrare(bool primaVolta) => Aggiorna();

        private void Disponi()
        {
            int cx = _centro.Width / 2, y = Math.Max(Tema.S(20), _centro.Height / 2 - Tema.S(150));
            _icona.Location = new Point(cx - _icona.Width / 2, y);
            _stato.Location = new Point(cx - _stato.Width / 2, y + Tema.S(120));
            _nota.Location = new Point(cx - _nota.Width / 2, y + Tema.S(160));
            _pulsanti.Location = new Point(cx - _pulsanti.Width / 2, y + Tema.S(200));
        }

        private void Aggiorna()
        {
            var (b, n) = CestinoWindows.Stato();
            _stato.Text = n < 0 ? "Non riesco a leggere il Cestino." : n == 0 ? "Il Cestino è vuoto." : "Nel Cestino: " + Formato.Elementi((int)n) + " · " + Formato.Byte(b);
            _nota.Text = Sessione.NelCestino > 0 ? "In questa sessione PuliPC ci ha messo " + Formato.Byte(Sessione.NelCestino) + "." : "Lo spazio si libera davvero solo quando svuoti il Cestino.";
            Disponi();
        }
    }
}
