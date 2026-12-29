# PuliMac e PuliPC

Pulizia, protezione e manutenzione per Mac (PuliMac) e Windows (PuliPC). Le app lavorano in locale e non inviano dati.

- `mac/`: sorgenti Swift di PuliMac
- `windows/`: sorgenti C# di PuliPC
- `sito/`: la pagina di download, con i due ZIP in `sito/scarica/`

## Controlli e pubblicazione

Ogni push su `main` che tocca `sito/` esegue i controlli (`.github/workflows/verifica.yml`) e poi pubblica su Aruba, nella cartella
`_privato/apps/pulimac/` del sito. Per pubblicare servono i Secrets `FTP_SERVER`, `FTP_USERNAME` e `FTP_PASSWORD`: finché mancano,
il flusso controlla soltanto. Dopo il caricamento il flusso rilegge dal server la versione pubblicata.

Se una pubblicazione va male: si legge il passo in errore in Actions, si corregge e si fa un nuovo push. Per tornare
indietro si annulla il commit con `git revert`.

## Licenza

Il codice proprio di questa app non ha ancora una licenza: si può leggere, ma tutti i diritti sono riservati.
