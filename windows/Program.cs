// Program.cs
// Punto di partenza di PuliPC: prepara il tema e apre la finestra principale.
using System;
using System.Threading;
using System.Windows.Forms;

namespace PuliPC
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += (s, e) => Errore(e.Exception);
            AppDomain.CurrentDomain.UnhandledException += (s, e) => Errore(e.ExceptionObject as Exception);

            Tema.Inizializza();
            Registro.Scrivi("AVVIO PuliPC " + Info.Versione + (Sistema.Amministratore ? " (amministratore)" : ""));
            Application.Run(new FinestraPrincipale());
        }

        private static int _errori;

        private static void Errore(Exception ex)
        {
            Registro.Scrivi("ERRORE " + ex);
            if (Interlocked.Increment(ref _errori) > 3) return; // niente valanghe di finestre
            MessageBox.Show("Si è verificato un problema imprevisto:\n\n" + (ex?.Message ?? "errore sconosciuto")
                            + "\n\nPuliPC continua a funzionare. I dettagli sono nel registro (Impostazioni › Apri il registro).",
                            "PuliPC", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    internal static class Info
    {
        public const string Versione = "2.0";
    }
}
