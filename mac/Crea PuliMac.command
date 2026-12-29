#!/bin/bash
#
#  Crea PuliMac — costruisce l'app dal codice sorgente e la installa.
#  Fai doppio clic su questo file la prima volta e ogni volta che modifichi
#  qualcosa nella cartella "Sorgente".
#
#  Se la compilazione non riesce, la finestra resta aperta e aspetta: appena
#  un file in "Sorgente" viene corretto e salvato, ricompila da sola.
#
cd "$(dirname "$0")" || exit 1
CARTELLA="$(pwd)"
LOG="$CARTELLA/build.log"
DEST="$HOME/Applications"
: > "$LOG"

dire() { echo "$*" | tee -a "$LOG"; }
fine() {
  echo
  read -r -p "Premi Invio per chiudere questa finestra… " _
  exit "$1"
}
firma_sorgenti() { stat -f '%N %m %z' Sorgente/*.swift 2>/dev/null | md5; }

echo
dire "🧹  PuliMac — creo l'app dal codice sorgente"
dire "──────────────────────────────────────────────"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  dire "Per creare l'app servono gli \"Strumenti da riga di comando\" di Apple (gratuiti)."
  dire "Ora si apre la finestra per installarli: clicca Installa, attendi la fine"
  dire "e poi fai di nuovo doppio clic su \"Crea PuliMac\"."
  xcode-select --install >/dev/null 2>&1
  fine 1
fi

ARCH="$(uname -m)"
COSTRUZIONE="$CARTELLA/.costruzione"
APP="$COSTRUZIONE/PuliMac.app"
TENTATIVO=0

while true; do
  TENTATIVO=$((TENTATIVO + 1))
  echo "=== TENTATIVO ${TENTATIVO} ===" >> "$LOG"
  rm -rf "$COSTRUZIONE"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  dire "1/3  Compilo il codice Swift (può volerci un paio di minuti)…"
  xcrun swiftc --version >> "$LOG" 2>&1
  if xcrun swiftc -O -parse-as-library -target "${ARCH}-apple-macos13.0" \
       -o "$APP/Contents/MacOS/PuliMac" Sorgente/*.swift >> "$LOG" 2>&1; then
    echo "=== COMPILAZIONE OK ===" >> "$LOG"
    break
  fi
  echo "=== COMPILAZIONE FALLITA ===" >> "$LOG"
  dire ""
  dire "❌  La compilazione non è riuscita. Primi errori:"
  grep -E "error:" "$LOG" | sed -n "1,12p"
  dire ""
  dire "⏳  Aspetto che il codice venga corretto: appena salvi una modifica"
  dire "    in \"Sorgente\" ricompilo da solo. (Per smettere chiudi la finestra.)"
  PRIMA="$(firma_sorgenti)"
  ATTESA=0
  while [ "$(firma_sorgenti)" = "$PRIMA" ]; do
    sleep 3
    ATTESA=$((ATTESA + 3))
    if [ "$ATTESA" -gt 3600 ]; then fine 1; fi
  done
  sleep 3
  dire "🔁  Codice modificato: riprovo."
done

dire "2/3  Preparo l'app…"
cp Risorse/Info.plist "$APP/Contents/Info.plist"
[ -f Risorse/AppIcon.icns ] && cp Risorse/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >> "$LOG" 2>&1

dire "3/3  La installo in ${DEST}…"
mkdir -p "$DEST"
pkill -x PuliMac >/dev/null 2>&1 && sleep 1
rm -rf "$DEST/PuliMac.app"
cp -R "$APP" "$DEST/"
rm -rf "$COSTRUZIONE"

# Così l'app sa dov'è il suo codice (pulsante "Apri la cartella del codice")
mkdir -p "$HOME/Library/Application Support/PuliMac"
printf '%s\n' "$CARTELLA" > "$HOME/Library/Application Support/PuliMac/sorgente.txt"

dire ""
dire "✅  Fatto! PuliMac si sta aprendo."
dire "    La trovi anche con Spotlight (Cmd+Spazio, scrivi PuliMac)"
dire "    e nella cartella Applicazioni della tua cartella utente."
open "$DEST/PuliMac.app"
echo "OK" >> "$LOG"
fine 0
