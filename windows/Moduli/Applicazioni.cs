// Moduli/Applicazioni.cs
// Sezioni "Disinstalla programmi" (con ricerca degli avanzi) e "Aggiornamenti" (winget).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PuliPC
{
    internal class ModuloProgrammi : Modulo
    {
        private readonly Elenco _elenco = new Elenco(false);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly TextBox _cerca = new TextBox { Font = Tema.Testo, Width = Tema.S(260), Margin = new Padding(Tema.S(6), Tema.S(9), 0, 0) };
        private List<Programma> _tutti = new List<Programma>();
        private readonly Bottone _disinstalla;

        public ModuloProgrammi() : base(Sezione.Di("programmi"))
        {
            _cerca.TextChanged += (s, e) => Mostra();
            Testa.Azioni.Controls.Add(Crea.Etichetta("Cerca:", Tema.Testo, Tema.Tenue));
            Testa.Azioni.Controls[0].Margin = new Padding(0, Tema.S(12), 0, 0);
            Testa.Azioni.Controls.Add(_cerca);
            AggiungiAzione("App dello Store", StileBottone.Secondario, (s, e) => Sistema.Apri("ms-settings:appsfeatures"));
            _elenco.Colonne(("Programma", 330, HorizontalAlignment.Left), ("Editore", 220, HorizontalAlignment.Left), ("Dimensione", 100, HorizontalAlignment.Right),
                            ("Installato", 120, HorizontalAlignment.Left), ("Versione", 140, HorizontalAlignment.Left));
            _elenco.ChiaveOrdine = (i, c) => c == 2 ? (IComparable)((Programma)i.Tag).Byte : c == 3 ? (IComparable)(((Programma)i.Tag).Installato ?? DateTime.MinValue) : null;
            _elenco.DoubleClick += async (s, e) => await Disinstalla();
            _disinstalla = new Bottone("Disinstalla", StileBottone.Pericolo);
            _disinstalla.Click += async (s, e) => await Disinstalla();
            _barra.Azioni.Controls.Add(_disinstalla);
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
            _barra.Stato.Text = "Carico l'elenco dei programmi…";
            _tutti = await Task.Run(() => Programmi.Elenco());
            Mostra();
            _barra.Stato.Text = _tutti.Count + " programmi installati. La disinstallazione usa il programma di disinstallazione di ciascuno; poi cerco gli avanzi.";
        }

        private void Mostra()
        {
            var f = _cerca.Text.Trim();
            _elenco.BeginUpdate();
            _elenco.Items.Clear();
            foreach (var p in _tutti.Where(p => f.Length == 0 || p.Nome.IndexOf(f, StringComparison.CurrentCultureIgnoreCase) >= 0
                                                || (p.Editore ?? "").IndexOf(f, StringComparison.CurrentCultureIgnoreCase) >= 0))
                _elenco.Items.Add(new ListViewItem(new[] { p.Nome, p.Editore ?? "", p.Byte > 0 ? Formato.Byte(p.Byte) : "", Formato.Data(p.Installato), p.Versione ?? "" }) { Tag = p });
            _elenco.EndUpdate();
        }

        private async Task Disinstalla()
        {
            if (_elenco.SelectedItems.Count == 0) { _barra.Stato.Text = "Scegli prima un programma dall'elenco."; return; }
            var p = (Programma)_elenco.SelectedItems[0].Tag;
            if (Programmi.SoloDaImpostazioni(p))
            {
                if (MessageBox.Show(FindForm(), "\"" + p.Nome + "\" è installato solo per il tuo utente. Per sicurezza non lo disinstallo mentre PuliPC è aperto come amministratore.\n\n"
                                    + "Apro le Impostazioni di Windows, da dove puoi toglierlo?", "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Information) == DialogResult.OK)
                    Sistema.Apri("ms-settings:appsfeatures");
                return;
            }
            if (MessageBox.Show(FindForm(), "Disinstallo \"" + p.Nome + "\"?\n\nSi apre il programma di disinstallazione di " + (p.Editore ?? "chi l'ha creato")
                                + ": segui le sue istruzioni. Alla fine cerco i file rimasti.", "PuliPC", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            _disinstalla.Enabled = false;
            _barra.Stato.Text = "Disinstallazione di " + p.Nome + " in corso…";
            bool avviata = await Task.Run(() => Programmi.AvviaDisinstallazione(p));
            await Task.Delay(1500);
            bool ancora = await Task.Run(() => Programmi.AncoraInstallato(p));
            _disinstalla.Enabled = true;
            if (!avviata) { _barra.Stato.Text = "Non sono riuscito ad avviare la disinstallazione di " + p.Nome + "."; return; }
            if (ancora)
            {
                _barra.Stato.Text = p.Nome + " risulta ancora installato (forse la disinstallazione è stata annullata o continua in un'altra finestra).";
                return;
            }
            var avanzi = await Task.Run(() => Programmi.Avanzi(p));
            await Carica();
            if (avanzi.Count == 0) { _barra.Stato.Text = p.Nome + " è stato disinstallato e non ha lasciato cartelle in giro."; return; }
            using (var d = new FinestraAvanzi(p, avanzi))
                if (d.ShowDialog(FindForm()) == DialogResult.OK)
                {
                    var r = Pulitore.CestinaTutte(d.Scelte);
                    Sessione.Aggiorna();
                    _barra.Stato.Text = p.Nome + " disinstallato. Avanzi nel Cestino: " + r.spostate.Count + (r.nonSpostate > 0 ? ", non spostati: " + r.nonSpostate + " (serve l'amministratore)" : "") + ".";
                }
        }
    }

    /// <summary>Finestra che mostra le cartelle rimaste dopo una disinstallazione.</summary>
    internal class FinestraAvanzi : Form
    {
        private readonly Elenco _elenco = new Elenco(true);
        public List<Voce> Scelte => _elenco.Spuntati.Select(i => (Voce)i.Tag).ToList();

        public FinestraAvanzi(Programma p, List<Voce> avanzi)
        {
            Text = "Avanzi di " + p.Nome;
            Font = Tema.Testo;
            BackColor = Tema.Sfondo;
            StartPosition = FormStartPosition.CenterParent;
            Size = new Size(Tema.S(760), Tema.S(420));
            MinimizeBox = MaximizeBox = false;
            ShowIcon = false;
            var testo = Crea.Paragrafo("Sono rimaste queste cartelle. Controlla di non volerle tenere (per esempio salvataggi o documenti): finiscono nel Cestino, quindi sono recuperabili.", Tema.Inchiostro);
            testo.Padding = new Padding(Tema.S(16), Tema.S(14), Tema.S(16), Tema.S(10));
            _elenco.Colonne(("Cartella", 560, HorizontalAlignment.Left), ("Dimensione", 110, HorizontalAlignment.Right));
            foreach (var v in avanzi) _elenco.Items.Add(new ListViewItem(new[] { v.Percorso, Formato.Byte(v.Byte) }) { Tag = v, Checked = true });
            var barra = new BarraInferiore();
            var ok = new Bottone("Sposta nel Cestino", StileBottone.Pericolo) { DialogResult = DialogResult.OK };
            ok.Click += (s, e) => { DialogResult = DialogResult.OK; Close(); };
            var no = new Bottone("Lascia stare") { DialogResult = DialogResult.Cancel };
            no.Click += (s, e) => { DialogResult = DialogResult.Cancel; Close(); };
            barra.Azioni.Controls.AddRange(new Control[] { no, ok });
            Controls.Add(Crea.Cornice(_elenco, 16, 16));
            Controls.Add(testo);
            Controls.Add(barra);
            AcceptButton = ok;
            CancelButton = no;
        }
    }

    internal class ModuloAggiornamenti : Modulo
    {
        private readonly Elenco _elenco = new Elenco(true);
        private readonly BarraInferiore _barra = new BarraInferiore();
        private readonly Messaggio _msg;
        private readonly Bottone _controlla, _aggiornaScelti, _aggiornaTutto;
        private bool _fatto;

        public ModuloAggiornamenti() : base(Sezione.Di("aggiornamenti"))
        {
            _msg = new Messaggio(Sezione.Colore);
            _controlla = AggiungiAzione("Controlla", StileBottone.Primario, async (s, e) => await Controlla());
            AggiungiAzione("Windows Update", StileBottone.Secondario, (s, e) => Sistema.Apri("ms-settings:windowsupdate"));
            AggiungiAzione("Microsoft Store", StileBottone.Secondario, (s, e) => Sistema.Apri("ms-windows-store://downloadsandupdates"));
            _elenco.Colonne(("Programma", 340, HorizontalAlignment.Left), ("Identificativo", 260, HorizontalAlignment.Left),
                            ("Installata", 130, HorizontalAlignment.Left), ("Disponibile", 130, HorizontalAlignment.Left));
            _aggiornaScelti = new Bottone("Aggiorna i selezionati");
            _aggiornaScelti.Click += (s, e) => Aggiorna(false);
            _aggiornaTutto = new Bottone("Aggiorna tutto", StileBottone.Primario, Sezione.Colore);
            _aggiornaTutto.Click += (s, e) => Aggiorna(true);
            _barra.Azioni.Controls.AddRange(new Control[] { _aggiornaScelti, _aggiornaTutto });
            Controls.Add(Crea.Cornice(_elenco));
            Controls.Add(_msg);
            Controls.Add(_barra);
            Completa();
            Stato(false);
            _msg.Mostra("Controllo quali programmi hanno una versione nuova usando winget, lo strumento di Microsoft già presente in Windows 10 e 11.", Sezione.Glifo);
        }

        private void Stato(bool elenco)
        {
            _msg.Visible = !elenco;
            _elenco.Parent.Parent.Visible = elenco;
            _aggiornaScelti.Enabled = _aggiornaTutto.Enabled = elenco && _elenco.Items.Count > 0;
        }

        protected override async void AlMostrare(bool primaVolta)
        {
            if (primaVolta && Winget.Presente) await Controlla();
        }

        private async Task Controlla()
        {
            if (!Winget.Presente)
            {
                _msg.Mostra("winget non è installato su questo PC.\nInstalla \"Programma di installazione app\" dal Microsoft Store (è gratuito), poi premi di nuovo Controlla.", Glifo.Info);
                Sistema.Apri("ms-windows-store://pdp/?productid=9NBLGGH4NNS1");
                return;
            }
            _controlla.Enabled = false;
            Stato(false);
            _msg.Mostra("Chiedo a winget quali programmi si possono aggiornare… (può richiedere un minuto)", null, true);
            var (elenco, grezzo) = await Task.Run(() => Winget.Elenco());
            _controlla.Enabled = true;
            _fatto = true;
            _elenco.BeginUpdate();
            _elenco.Items.Clear();
            foreach (var a in elenco) _elenco.Items.Add(new ListViewItem(new[] { a.Nome, a.Id, a.Versione, a.Disponibile }) { Tag = a, Checked = true });
            _elenco.EndUpdate();
            if (elenco.Count == 0)
            {
                bool tuttoOk = grezzo.IndexOf("No installed package", StringComparison.OrdinalIgnoreCase) >= 0 || grezzo.IndexOf("Nessun", StringComparison.OrdinalIgnoreCase) >= 0
                               || grezzo.Trim().Length < 400;
                _msg.Mostra(tuttoOk ? "Tutti i programmi gestiti da winget sono aggiornati." : "Non sono riuscito a leggere la risposta di winget. Prova \"Aggiorna tutto\" per farlo dal Prompt dei comandi.",
                            tuttoOk ? Glifo.Ok : Glifo.Info);
                _aggiornaTutto.Enabled = !tuttoOk;
                _barra.Stato.Text = "";
                return;
            }
            Stato(true);
            _barra.Stato.Text = elenco.Count + (elenco.Count == 1 ? " programma da aggiornare." : " programmi da aggiornare.") + " L'aggiornamento si apre nel Prompt dei comandi.";
        }

        private void Aggiorna(bool tutto)
        {
            string comando;
            if (tutto) comando = "winget upgrade --all --include-unknown --accept-source-agreements --accept-package-agreements";
            else
            {
                var ids = _elenco.Spuntati.Select(i => ((Aggiornabile)i.Tag).Id).Where(id => id.All(ch => char.IsLetterOrDigit(ch) || ch == '.' || ch == '-' || ch == '_')).ToList();
                if (ids.Count == 0) { _barra.Stato.Text = "Spunta almeno un programma."; return; }
                comando = string.Join(" & ", ids.Select(id => "winget upgrade --id " + id + " -e --accept-source-agreements --accept-package-agreements"));
            }
            Sistema.ApriConsole(comando + " & echo. & echo === Finito: puoi chiudere questa finestra e premere Controlla in PuliPC ===", false);
            Registro.Scrivi("AGGIORNAMENTI avviati: " + comando);
            _barra.Stato.Text = "Aggiornamento avviato nel Prompt dei comandi. Alla fine premi Controlla.";
        }
    }
}
