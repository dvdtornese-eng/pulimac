// Moduli/Protezione.cs
// Sezioni "Controllo sicurezza", "Avvio automatico" e "Manutenzione".
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    internal class ModuloSicurezza : Modulo
    {
        private readonly FlowLayoutPanel _righe = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, BackColor = Tema.Sfondo, AutoScroll = true, FlowDirection = FlowDirection.TopDown, WrapContents = false,
            Padding = new Padding(Tema.S(26), Tema.S(4), Tema.S(22), Tema.S(20)),
        };
        private readonly Messaggio _msg;
        private readonly Bottone _controlla;

        public ModuloSicurezza() : base(Sezione.Di("sicurezza"))
        {
            _msg = new Messaggio(Sezione.Colore);
            _controlla = AggiungiAzione("Controlla", StileBottone.Primario, async (s, e) => await Controlla());
            _righe.Resize += (s, e) => { foreach (Control c in _righe.Controls) c.Width = Larghezza; };
            Controls.Add(_righe);
            Controls.Add(_msg);
            Completa();
            _righe.Visible = false;
            _msg.Mostra("Controllo di sola lettura delle protezioni di Windows e dei programmi che partono da soli.\nNon sostituisce un antivirus: Windows ha già Microsoft Defender.", Glifo.Scudo);
        }

        private int Larghezza => Math.Max(Tema.S(560), _righe.ClientSize.Width - _righe.Padding.Horizontal - SystemInformation.VerticalScrollBarWidth);

        protected override async void AlMostrare(bool primaVolta)
        {
            if (primaVolta) await Controlla();
        }

        private async Task Controlla()
        {
            _controlla.Enabled = false;
            _righe.Visible = false;
            _msg.Visible = true;
            _msg.Mostra("Controllo antivirus, firewall, aggiornamenti e programmi all'avvio…", null, true);
            var controlli = await Task.Run(() => Protezione.Controlli());
            var avvio = await Task.Run(() => Protezione.ElementiAvvio());
            var sospetti = avvio.Where(a => a.Sospetto).ToList();
            int avvisi = controlli.Count(c => c.Livello == Livello.Avviso);

            _righe.SuspendLayout();
            _righe.Controls.Clear();
            var titolo = Crea.Etichetta(avvisi == 0 ? "Il tuo PC è ben protetto" : avvisi == 1 ? "C'è 1 cosa da controllare" : "Ci sono " + avvisi + " cose da controllare",
                                        Tema.Grande, avvisi == 0 ? Tema.Verde : Tema.Arancio);
            titolo.Margin = new Padding(0, 0, 0, Tema.S(10));
            _righe.Controls.Add(titolo);
            foreach (var c in controlli) _righe.Controls.Add(new RigaControllo(c, Larghezza));

            var sotto = Crea.Etichetta("Programmi all'avvio da guardare", Tema.Grande);
            sotto.Margin = new Padding(0, Tema.S(22), 0, Tema.S(8));
            _righe.Controls.Add(sotto);
            if (sospetti.Count == 0)
            {
                _righe.Controls.Add(new RigaControllo(new Controllo { Titolo = "Nessun programma sospetto", Livello = Livello.Ok,
                    Dettaglio = "Controllati " + avvio.Count + " programmi che partono all'accensione." }, Larghezza));
            }
            else
            {
                foreach (var a in sospetti)
                    _righe.Controls.Add(new RigaControllo(new Controllo
                    {
                        Titolo = a.Nome + (a.Attivo ? "" : " (disattivato)"),
                        Livello = a.Adware ? Livello.Avviso : Livello.Info,
                        Dettaglio = string.Join(" · ", a.Motivi) + (a.Firmatario != null ? " · firmato da " + a.Firmatario : ""),
                    }, Larghezza));
                var vai = new Bottone("Gestisci i programmi all'avvio", StileBottone.Link, Sezione.Colore) { Margin = new Padding(0, Tema.S(8), 0, 0) };
                vai.Click += (s, e) => FinestraPrincipale.Istanza.Apri("avvio");
                _righe.Controls.Add(vai);
            }
            _righe.ResumeLayout();
            _msg.Visible = false;
            _righe.Visible = true;
            _controlla.Enabled = true;
            _controlla.Text = "Controlla di nuovo";
        }
    }

    internal class ModuloAvvio : Modulo
    {
        private readonly Elenco _elenco = new Elenco(true);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private List<ElementoAvvio> _voci = new List<ElementoAvvio>();
        private bool _carico;

        public ModuloAvvio() : base(Sezione.Di("avvio"))
        {
            AggiungiAzione("Aggiorna", StileBottone.Secondario, async (s, e) => await Carica());
            AggiungiAzione("App all'avvio di Windows", StileBottone.Secondario, (s, e) => Sistema.Apri("ms-settings:startupapps"));
            if (!Sistema.Amministratore)
                AggiungiAzione("Riavvia come amministratore", StileBottone.Secondario, (s, e) => { if (Sistema.RiavviaComeAmministratore()) Application.Exit(); });
            _elenco.Colonne(("Programma (spunta = parte all'avvio)", 270, HorizontalAlignment.Left), ("Editore / firma", 210, HorizontalAlignment.Left),
                            ("Dove", 190, HorizontalAlignment.Left), ("Da guardare", 280, HorizontalAlignment.Left), ("Comando", 400, HorizontalAlignment.Left));
            _elenco.ItemCheck += (s, e) =>
            {
                if (_carico) return;
                var v = (ElementoAvvio)_elenco.Items[e.Index].Tag;
                if (v.SoloAdmin && !Sistema.Amministratore)
                {
                    e.NewValue = e.CurrentValue;
                    _barra.Stato.ForeColor = Tema.Arancio;
                    _barra.Stato.Text = "\"" + v.Nome + "\" vale per tutti gli utenti: per cambiarlo riavvia PuliPC come amministratore.";
                }
            };
            _elenco.ItemChecked += (s, e) =>
            {
                if (_carico) return;
                var v = (ElementoAvvio)e.Item.Tag;
                if (v.Attivo == e.Item.Checked) return;
                bool ok = Protezione.Imposta(v, e.Item.Checked);
                _barra.Stato.ForeColor = ok ? Tema.Verde : Tema.Arancio;
                _barra.Stato.Text = ok ? v.Nome + (v.Attivo ? ": partirà all'avvio." : ": non partirà più da solo (il programma resta installato).")
                                       : "Non sono riuscito a cambiare " + v.Nome + ".";
                if (!ok) { _carico = true; e.Item.Checked = v.Attivo; _carico = false; }
            };
            var mostra = new Bottone("Mostra in Esplora");
            mostra.Click += (s, e) =>
            {
                if (_elenco.SelectedItems.Count == 0) return;
                var v = (ElementoAvvio)_elenco.SelectedItems[0].Tag;
                var p = v.FileCollegamento ?? v.Eseguibile;
                if (p != null && File.Exists(p)) Sistema.MostraInEsplora(p);
            };
            var togli = new Bottone("Togli collegamento", StileBottone.Pericolo);
            togli.Click += (s, e) => TogliCollegamento();
            _barra.Azioni.Controls.AddRange(new Control[] { mostra, togli });
            _barra.Stato.Text = "Togliere la spunta non disinstalla nulla: il programma smette solo di partire da solo.";
            Controls.Add(Crea.Cornice(_elenco));
            Controls.Add(_barra);
            Completa();
        }

        protected override async void AlMostrare(bool primaVolta)
        {
            if (primaVolta) await Carica();
        }

        private async Task Carica()
        {
            _barra.Stato.ForeColor = Tema.Tenue;
            _barra.Stato.Text = "Carico i programmi all'avvio…";
            _voci = await Task.Run(() => Protezione.ElementiAvvio());
            _carico = true;
            _elenco.BeginUpdate();
            _elenco.Items.Clear();
            foreach (var v in _voci.OrderByDescending(x => x.Sospetto).ThenBy(x => x.Nome))
            {
                var editore = v.Firmatario ?? v.Editore ?? (v.Esiste ? "senza firma" : "");
                var it = new ListViewItem(new[] { v.Nome, editore, v.Origine, string.Join(" · ", v.Motivi), v.Comando ?? "" }) { Tag = v, Checked = v.Attivo };
                if (v.Adware) it.ForeColor = Tema.Rosso;
                else if (v.Sospetto) it.ForeColor = Tema.Arancio;
                _elenco.Items.Add(it);
            }
            _elenco.EndUpdate();
            _carico = false;
            _barra.Stato.ForeColor = Tema.Tenue;
            _barra.Stato.Text = _voci.Count(v => v.Attivo) + " programmi partono all'avvio su " + _voci.Count + ". Togliere la spunta non disinstalla nulla.";
        }

        private void TogliCollegamento()
        {
            if (_elenco.SelectedItems.Count == 0) return;
            var v = (ElementoAvvio)_elenco.SelectedItems[0].Tag;
            if (v.FileCollegamento == null)
            {
                _barra.Stato.ForeColor = Tema.Tenue;
                _barra.Stato.Text = "Questo elemento sta nel registro di Windows: basta togliere la spunta per non farlo partire.";
                return;
            }
            if (MessageBox.Show(FindForm(), "Sposto nel Cestino il collegamento \"" + Path.GetFileName(v.FileCollegamento) + "\"?\nIl programma resta installato.", "PuliPC",
                                MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            bool ok = Pulitore.Cestina(v.FileCollegamento);
            _barra.Stato.Text = ok ? "Collegamento spostato nel Cestino." : "Non sono riuscito a spostarlo (per quelli di tutti gli utenti serve l'amministratore).";
            if (ok) _elenco.SelectedItems[0].Remove();
        }
    }

    internal class Operazione
    {
        public string Titolo, Descrizione, Comando;
        public bool Admin, Consigliata;
    }

    internal class ModuloManutenzione : Modulo
    {
        private readonly Elenco _elenco = new Elenco(true);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly TextBox _registro = new TextBox
        {
            Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, Dock = DockStyle.Bottom, Font = Tema.Mono,
            BackColor = Tema.Carta, ForeColor = Tema.Inchiostro, BorderStyle = BorderStyle.None,
        };

        private static readonly List<Operazione> Operazioni = new List<Operazione>
        {
            new Operazione { Titolo = "Svuota la cache DNS", Consigliata = true, Comando = "ipconfig /flushdns",
                             Descrizione = "Risolve siti che non si aprono o che portano a indirizzi vecchi." },
            new Operazione { Titolo = "Riavvia Esplora risorse", Comando = "taskkill /f /im explorer.exe & start explorer.exe",
                             Descrizione = "Rimedio rapido quando barra delle applicazioni, Start o desktop si bloccano." },
            new Operazione { Titolo = "Reimposta Microsoft Store", Comando = "start wsreset.exe",
                             Descrizione = "Sistema lo Store quando non scarica o non aggiorna le app." },
            new Operazione { Titolo = "Controlla i file di sistema (SFC)", Admin = true, Consigliata = true, Comando = "sfc /scannow",
                             Descrizione = "Cerca e ripara i file di Windows danneggiati. Richiede 10-20 minuti." },
            new Operazione { Titolo = "Ripara l'immagine di Windows (DISM)", Admin = true, Comando = "DISM /Online /Cleanup-Image /RestoreHealth",
                             Descrizione = "Ripara la copia di Windows da cui SFC prende i file buoni. Richiede tempo e Internet." },
            new Operazione { Titolo = "Pulisci gli aggiornamenti superati (WinSxS)", Admin = true, Comando = "DISM /Online /Cleanup-Image /StartComponentCleanup",
                             Descrizione = "Rimuove le vecchie versioni dei componenti di Windows: libera spesso alcuni GB." },
            new Operazione { Titolo = "Controlla il disco (senza riavvio)", Admin = true, Comando = "chkdsk " + Percorsi.Disco.TrimEnd('\\') + " /scan",
                             Descrizione = "Cerca errori nel file system del disco di Windows mentre lavori." },
            new Operazione { Titolo = "Apri Pulizia disco di Windows", Comando = "start cleanmgr.exe",
                             Descrizione = "Lo strumento di Windows per punti di ripristino, file di installazione e altro." },
        };

        public ModuloManutenzione() : base(Sezione.Di("manutenzione"))
        {
            _elenco.Colonne(("Operazione", 330, HorizontalAlignment.Left), ("Cosa fa", 560, HorizontalAlignment.Left), ("Permessi", 130, HorizontalAlignment.Left));
            foreach (var o in Operazioni)
                _elenco.Items.Add(new ListViewItem(new[] { o.Titolo, o.Descrizione, o.Admin ? "amministratore" : "normale" }) { Tag = o, Checked = o.Consigliata && !o.Admin });
            _registro.Height = Tema.S(130);
            var esegui = new Bottone("Esegui", StileBottone.Primario, Sezione.Colore);
            esegui.Click += (s, e) => Esegui();
            _barra.Stato.Text = "Le operazioni da amministratore si aprono in una finestra del Prompt dei comandi, dove ne vedi l'avanzamento.";
            _barra.Azioni.Controls.Add(esegui);
            var corpo = new Panel { Dock = DockStyle.Fill, BackColor = Tema.Sfondo };
            corpo.Controls.Add(Crea.Cornice(_elenco));
            var basso = new Panel { Dock = DockStyle.Bottom, Height = Tema.S(150), BackColor = Tema.Sfondo, Padding = new Padding(Tema.S(26), 0, Tema.S(22), Tema.S(10)) };
            basso.Controls.Add(_registro);
            _registro.Dock = DockStyle.Fill;
            corpo.Controls.Add(basso);
            Controls.Add(corpo);
            Controls.Add(_barra);
            Completa();
        }

        private void Scrivi(string t)
        {
            _registro.AppendText(DateTime.Now.ToString("HH:mm:ss") + "  " + t + Environment.NewLine);
            Registro.Scrivi("MANUTENZIONE " + t);
        }

        private async void Esegui()
        {
            var scelte = _elenco.Spuntati.Select(i => (Operazione)i.Tag).ToList();
            if (scelte.Count == 0) { Scrivi("Nessuna operazione selezionata."); return; }
            foreach (var o in scelte.Where(x => !x.Admin))
            {
                Scrivi(o.Titolo + "…");
                var r = await Task.Run(() => Sistema.Esegui("cmd.exe", "/c " + o.Comando, 60000));
                Scrivi(o.Titolo + ": " + (r.stato == 0 ? "fatto." : "completato (codice " + r.stato + ")."));
            }
            var admin = scelte.Where(x => x.Admin).ToList();
            if (admin.Count > 0)
            {
                var comandi = string.Join(" & ", admin.Select(o => "echo. & echo === " + o.Titolo + " === & " + o.Comando))
                              + " & echo. & echo === Finito: puoi chiudere questa finestra ===";
                bool ok = Sistema.ApriConsole(comandi, true);
                Scrivi(ok ? "Aperta la finestra da amministratore con: " + string.Join(", ", admin.Select(o => o.Titolo)) + "."
                          : "Permesso di amministratore non concesso: operazioni annullate.");
            }
        }
    }
}
