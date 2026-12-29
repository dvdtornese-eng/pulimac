// PuliMac e PuliPC – pagina di download
// 1. riconosce il sistema e mette in evidenza il download giusto
// 2. legge scarica/versione.json (scritto da GitHub Actions) per dimensioni, versione e impronte SHA-256
// 3. linguette, copia negli appunti, comparse allo scorrimento
// 4. «polvere digitale»: pulviscolo su canvas 2D che si spazza col puntatore

const radice = document.documentElement;
const movimentoRidotto = matchMedia('(prefers-reduced-motion: reduce)').matches;

// Aperta da un collegamento pubblico /p/<codice>/: niente link al portale
if (location.pathname.startsWith('/p/')) radice.classList.add('pubblica');

/* ---------------- Sistema operativo ---------------- */
function riconosciSistema() {
  const ua = navigator.userAgent || '';
  const piattaforma = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || '';
  const mobile = /Android|iPhone|iPad|iPod/i.test(ua) || (/Mac/i.test(piattaforma) && navigator.maxTouchPoints > 1);
  if (mobile) return 'mobile';
  if (/Win/i.test(piattaforma) || /Windows/i.test(ua)) return 'windows';
  if (/Mac/i.test(piattaforma) || /Mac OS X/i.test(ua)) return 'mac';
  return 'altro';
}
const sistema = riconosciSistema();
radice.dataset.os = sistema;

const NOMI = { mac: 'Mac', windows: 'Windows' };
const ctaPrincipale = document.getElementById('cta-principale');
const ctaSecondaria = document.getElementById('cta-secondaria');
const notaApertura = document.getElementById('nota-apertura');

if (sistema === 'mac' || sistema === 'windows') {
  const altro = sistema === 'mac' ? 'windows' : 'mac';
  const scheda = document.getElementById('scheda-' + sistema);
  scheda.classList.add('consigliata');
  scheda.querySelector('.tuo').hidden = false;
  // la scheda del tuo sistema va per prima
  scheda.parentElement.prepend(scheda);
  ctaPrincipale.querySelector('span').textContent = 'Scarica per ' + NOMI[sistema];
  ctaSecondaria.textContent = 'Versione per ' + NOMI[altro];
  ctaSecondaria.href = '#scheda-' + altro;
} else {
  ctaPrincipale.querySelector('span').textContent = 'Scegli la versione';
  ctaSecondaria.hidden = true;
  if (sistema === 'mobile') document.querySelector('.avviso-mobile').hidden = false;
}

// La finestra d'esempio prende l'aspetto del sistema in uso
const finestra = document.querySelector('.finestra');
if (sistema === 'windows') {
  finestra.dataset.stile = 'windows';
  finestra.querySelector('.finestra-nome').textContent = 'PuliPC';
}

/* ---------------- File da scaricare ---------------- */
const numero = new Intl.NumberFormat('it-IT', { maximumFractionDigits: 1, minimumFractionDigits: 1 });
const formatoData = new Intl.DateTimeFormat('it-IT', { day: 'numeric', month: 'long', year: 'numeric' });
const megabyte = (b) => (b < 1048576 ? Math.max(1, Math.round(b / 1024)) + ' KB' : numero.format(b / 1048576) + ' MB');
// «2.0.0» → «2.0», così le due app mostrano la versione allo stesso modo
const versione = (v) => String(v || '').replace(/^(\d+\.\d+)\.0$/, '$1');
const indirizzo = (f) => 'scarica/' + encodeURIComponent(f.file) + '?v=' + String(f.sha256 || '').slice(0, 10);

function abilita(link, attivo) {
  if (attivo) { link.removeAttribute('aria-disabled'); link.removeAttribute('tabindex'); }
  else { link.setAttribute('aria-disabled', 'true'); link.setAttribute('tabindex', '-1'); }
}
document.querySelectorAll('[data-file]').forEach((a) => {
  abilita(a, false);
  a.addEventListener('click', (e) => { if (a.getAttribute('aria-disabled') === 'true') e.preventDefault(); });
});

async function caricaVersioni() {
  try {
    const r = await fetch('scarica/versione.json', { cache: 'no-cache', credentials: 'same-origin' });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    const info = await r.json();
    const data = info.compilata ? formatoData.format(new Date(info.compilata)) : '';

    for (const os of ['mac', 'windows']) {
      const f = info[os];
      if (!f || !f.file) continue;
      const link = document.querySelector(`[data-file="${os}"]`);
      // ?v= cambia a ogni compilazione: nessun browser tiene in cache lo ZIP vecchio
      link.href = indirizzo(f);
      abilita(link, true);
      document.querySelector(`[data-dettagli="${os}"]`).textContent =
        `Versione ${versione(f.versione)} · ${megabyte(f.byte)} · ZIP con LEGGIMI${data ? ' · ' + data : ''}`;
      document.getElementById('sha-' + os).textContent = f.sha256;
    }

    if (sistema === 'mac' || sistema === 'windows') {
      const f = info[sistema];
      if (f) {
        ctaPrincipale.href = indirizzo(f);
        ctaPrincipale.setAttribute('download', '');
        const requisito = sistema === 'mac' ? 'macOS 13 o successivo' : 'Windows 10 e 11';
        notaApertura.textContent = `Versione ${versione(f.versione)} · ${megabyte(f.byte)} · ${requisito}`;
      }
    } else {
      notaApertura.textContent = `Versione ${versione(info.mac?.versione)} per Mac e Windows`;
    }
    document.getElementById('piede-versione').textContent = data ? `· compilate il ${data}` : '';
  } catch {
    document.querySelectorAll('[data-dettagli]').forEach((p) => {
      p.textContent = 'In preparazione: la compilazione richiede qualche minuto. Ricarica la pagina più tardi.';
    });
    notaApertura.textContent = 'I file sono in preparazione: ricarica tra qualche minuto.';
  }
}
caricaVersioni();

/* ---------------- Linguette Mac / Windows ---------------- */
const linguette = [...document.querySelectorAll('[role="tab"]')];
function scegliLinguetta(scelta, fuoco = false) {
  for (const l of linguette) {
    const attiva = l === scelta;
    l.setAttribute('aria-selected', String(attiva));
    l.tabIndex = attiva ? 0 : -1;
    document.getElementById(l.getAttribute('aria-controls')).hidden = !attiva;
  }
  if (fuoco) scelta.focus();
}
linguette.forEach((l, i) => {
  l.addEventListener('click', () => scegliLinguetta(l));
  l.addEventListener('keydown', (e) => {
    if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
    e.preventDefault();
    scegliLinguetta(linguette[(i + (e.key === 'ArrowRight' ? 1 : linguette.length - 1)) % linguette.length], true);
  });
});
if (sistema === 'windows') scegliLinguetta(document.getElementById('linguetta-windows'));

/* ---------------- Copia negli appunti ---------------- */
const statoCopia = document.querySelector('.stato-copia');
document.querySelectorAll('[data-copia]').forEach((b) => {
  b.addEventListener('click', async () => {
    const testo = document.querySelector(b.dataset.copia).textContent.trim();
    try {
      await navigator.clipboard.writeText(testo);
    } catch {
      // ripiego per browser senza permesso agli appunti
      const area = Object.assign(document.createElement('textarea'), { value: testo });
      area.style.cssText = 'position:fixed;opacity:0';
      document.body.append(area); area.select();
      try { document.execCommand('copy'); } catch { /* niente */ }
      area.remove();
    }
    b.textContent = 'Copiato'; b.classList.add('ok');
    if (statoCopia) statoCopia.textContent = 'Copiato negli appunti.';
    setTimeout(() => { b.textContent = 'Copia'; b.classList.remove('ok'); }, 1800);
  });
});

/* ---------------- Testata che cambia colore ---------------- */
const testata = document.getElementById('testata');
const apertura = document.querySelector('.apertura');
const aggiornaTestata = () => testata.classList.toggle('scorsa', apertura.getBoundingClientRect().bottom < 70);
addEventListener('scroll', aggiornaTestata, { passive: true });
aggiornaTestata();

/* ---------------- Comparse allo scorrimento ---------------- */
if (!movimentoRidotto && 'IntersectionObserver' in window) {
  const elementi = document.querySelectorAll('.sezione h2, .sezione .introduzione, .scheda-download, .reparto, .elenco-regole li, .passi li, .impronta, .linguette');
  const gruppi = new Map();
  elementi.forEach((el) => {
    const padre = el.parentElement;
    const n = gruppi.get(padre) || 0;
    gruppi.set(padre, n + 1);
    el.style.setProperty('--ritardo', Math.min(n, 5) * 0.07 + 's');
    el.classList.add('rivela');
  });
  const oss = new IntersectionObserver((voci) => {
    for (const v of voci) if (v.isIntersecting) { v.target.classList.add('visibile'); oss.unobserve(v.target); }
  }, { rootMargin: '0px 0px -8% 0px' });
  elementi.forEach((el) => oss.observe(el));
}

/* ---------------- Contatore della finestra d'esempio ---------------- */
const contatore = document.querySelector('.contatore');
if (contatore) {
  const fino = parseFloat(contatore.dataset.fino);
  if (movimentoRidotto) contatore.textContent = numero.format(fino);
  else {
    const inizio = performance.now() + 700;
    const passo = (t) => {
      const k = Math.min(1, Math.max(0, (t - inizio) / 1600));
      contatore.textContent = numero.format(fino * (1 - Math.pow(1 - k, 3)));
      if (k < 1) requestAnimationFrame(passo);
    };
    requestAnimationFrame(passo);
  }
}

/* =====================================================================
   POLVERE DIGITALE
   Ogni granello ha posizione, velocità, dimensione e colore. Il puntatore è
   una scopa: spinge i granelli lontano e nella direzione del movimento; quelli
   spinti abbastanza forte si dissolvono. Arrivati quasi al 100% la polvere,
   come nella realtà, dopo qualche secondo torna a posarsi.
   ===================================================================== */
const tela = document.querySelector('.polvere');
const invito = document.querySelector('.invito-polvere');
const percentuale = invito?.querySelector('.percentuale');
const etichettaInvito = invito?.querySelector('span');
const ctx = tela.getContext('2d', { alpha: true });

// colori: ambra calda, bianco polvere, acqua (come l'icona)
const COLORI = ['255,179,71', '226,232,255', '74,211,203'];
const LIVELLI = 6; // livelli di trasparenza: si disegna un percorso per colore e livello

let L = 0, A = 0, dpr = 1, N = 0;
let x, y, vx, vy, lato, alfa, colore, stato, svanire;
let tolti = 0, completato = false, ritornoDopo = 0;
let attiva = true, inVista = true, idFrame = 0;

const scopa = { x: -999, y: -999, vx: 0, vy: 0, attiva: false, ultimo: 0 };

function prepara() {
  const r = tela.getBoundingClientRect();
  const mobile = matchMedia('(max-width: 720px)').matches;
  dpr = Math.min(window.devicePixelRatio || 1, mobile ? 1.5 : 2);
  L = r.width; A = r.height;
  tela.width = Math.round(L * dpr); tela.height = Math.round(A * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  N = Math.round(Math.min(mobile ? 900 : 2400, (L * A) / (mobile ? 380 : 520)));
  x = new Float32Array(N); y = new Float32Array(N);
  vx = new Float32Array(N); vy = new Float32Array(N);
  lato = new Float32Array(N); alfa = new Float32Array(N);
  colore = new Uint8Array(N); stato = new Uint8Array(N); svanire = new Float32Array(N);
  // granelli raccolti in piccoli mucchietti, come la polvere vera
  const mucchi = Array.from({ length: 14 }, () => [Math.random() * L, Math.random() * A, 60 + Math.random() * 180]);
  for (let i = 0; i < N; i++) posa(i, mucchi, 1);
  tolti = 0; completato = false;
}

function posa(i, mucchi, opacitaIniziale) {
  if (mucchi && Math.random() < 0.55) {
    const m = mucchi[(Math.random() * mucchi.length) | 0];
    const ang = Math.random() * Math.PI * 2, d = Math.pow(Math.random(), 0.7) * m[2];
    x[i] = m[0] + Math.cos(ang) * d; y[i] = m[1] + Math.sin(ang) * d * 0.7;
  } else {
    x[i] = Math.random() * L; y[i] = Math.random() * A;
  }
  vx[i] = 0; vy[i] = 0;
  const r = Math.random();
  lato[i] = r < 0.82 ? 1 + Math.random() * 1.2 : 2.2 + Math.random() * 1.6;
  alfa[i] = 0.25 + Math.random() * 0.6;
  const c = Math.random();
  colore[i] = c < 0.5 ? 0 : c < 0.88 ? 1 : 2;
  stato[i] = 1;
  svanire[i] = opacitaIniziale;
}

function aggiorna(t) {
  const R = L < 720 ? 74 : 96, R2 = R * R;
  const forzaScopa = scopa.attiva && t - scopa.ultimo < 140;
  for (let i = 0; i < N; i++) {
    if (stato[i] === 0) continue;
    // moto browniano leggerissimo
    vx[i] += (Math.random() - 0.5) * 0.03;
    vy[i] += (Math.random() - 0.5) * 0.03 + 0.002;
    if (forzaScopa) {
      const dx = x[i] - scopa.x, dy = y[i] - scopa.y, d2 = dx * dx + dy * dy;
      if (d2 < R2) {
        const d = Math.sqrt(d2) || 1, f = 1 - d / R;
        vx[i] += (dx / d) * f * 2.4 + scopa.vx * f * 0.32;
        vy[i] += (dy / d) * f * 2.4 + scopa.vy * f * 0.32;
      }
    }
    vx[i] *= 0.94; vy[i] *= 0.94;
    x[i] += vx[i]; y[i] += vy[i];
    const v2 = vx[i] * vx[i] + vy[i] * vy[i];
    if (stato[i] === 1) {
      if (svanire[i] < 1) svanire[i] = Math.min(1, svanire[i] + 0.012); // ritorno: compare piano
      if (v2 > 16 || x[i] < -8 || x[i] > L + 8 || y[i] < -8 || y[i] > A + 8) stato[i] = 2;
    } else if (stato[i] === 2) {
      svanire[i] -= 0.035;
      if (svanire[i] <= 0) { stato[i] = 0; tolti++; }
    }
  }
}

function disegna() {
  ctx.clearRect(0, 0, L, A);
  for (let c = 0; c < COLORI.length; c++) {
    for (let liv = 1; liv <= LIVELLI; liv++) {
      ctx.beginPath();
      let qualcuno = false;
      const min = (liv - 1) / LIVELLI, max = liv / LIVELLI;
      for (let i = 0; i < N; i++) {
        if (stato[i] === 0 || colore[i] !== c) continue;
        const a = alfa[i] * svanire[i];
        if (a <= min || a > max) continue;
        ctx.rect(x[i], y[i], lato[i], lato[i]);
        qualcuno = true;
      }
      if (qualcuno) { ctx.fillStyle = `rgba(${COLORI[c]},${max.toFixed(2)})`; ctx.fill(); }
    }
  }
  // alone morbido intorno alla scopa
  if (scopa.attiva && performance.now() - scopa.ultimo < 400) {
    const g = ctx.createRadialGradient(scopa.x, scopa.y, 0, scopa.x, scopa.y, 120);
    g.addColorStop(0, 'rgba(74,211,203,0.10)');
    g.addColorStop(1, 'rgba(74,211,203,0)');
    ctx.fillStyle = g;
    ctx.fillRect(scopa.x - 120, scopa.y - 120, 240, 240);
  }
}

let ultimoTesto = 0;
function aggiornaInvito(t) {
  if (!percentuale || t - ultimoTesto < 120) return;
  ultimoTesto = t;
  const p = Math.min(100, Math.round((tolti / N) * 100));
  percentuale.textContent = p + '%';
  if (!completato && p >= 90) {
    completato = true; ritornoDopo = t + 4500;
    invito.classList.add('fatto');
    etichettaInvito.textContent = 'Pulito. Così sarà il tuo computer';
  }
  if (completato && t > ritornoDopo) {
    // la polvere torna a posarsi: è il motivo per cui si pulisce ogni tanto
    for (let i = 0; i < N; i++) if (stato[i] === 0) posa(i, null, 0);
    tolti = 0; completato = false;
    invito.classList.remove('fatto');
    etichettaInvito.textContent = 'La polvere torna sempre: spolvera di nuovo';
  }
}

function ciclo(t) {
  idFrame = 0;
  if (!attiva || !inVista) return;
  giroIniziale(t);
  aggiorna(t);
  disegna();
  aggiornaInvito(t);
  idFrame = requestAnimationFrame(ciclo);
}
function riavvia() { if (!idFrame && attiva && inVista) idFrame = requestAnimationFrame(ciclo); }

// All'apertura una «passata» automatica mostra come funziona
let inizioGiro = 0;
function giroIniziale(t) {
  if (!inizioGiro) inizioGiro = t + 650;
  const k = (t - inizioGiro) / 2300;
  if (k < 0 || k > 1 || (scopa.attiva && scopa.manuale)) return;
  const nx = L * (0.08 + 0.84 * k), ny = A * (0.62 + 0.16 * Math.sin(k * Math.PI * 2.2));
  muoviScopa(nx, ny, t, false);
}

function muoviScopa(nx, ny, t, manuale) {
  if (scopa.attiva && t - scopa.ultimo < 100) {
    scopa.vx = Math.max(-40, Math.min(40, nx - scopa.x));
    scopa.vy = Math.max(-40, Math.min(40, ny - scopa.y));
  } else { scopa.vx = 0; scopa.vy = 0; }
  scopa.x = nx; scopa.y = ny; scopa.ultimo = t; scopa.attiva = true;
  if (manuale) scopa.manuale = true;
}

if (movimentoRidotto) {
  // niente animazione: una sola immagine ferma del pulviscolo
  prepara();
  disegna();
} else {
  prepara();
  apertura.addEventListener('pointermove', (e) => {
    const r = tela.getBoundingClientRect();
    muoviScopa(e.clientX - r.left, e.clientY - r.top, performance.now(), true);
    riavvia();
  }, { passive: true });
  apertura.addEventListener('pointerleave', () => { scopa.attiva = false; });

  new IntersectionObserver(([v]) => { inVista = v.isIntersecting; riavvia(); }).observe(apertura);
  document.addEventListener('visibilitychange', () => { attiva = !document.hidden; riavvia(); });

  let larghezza = innerWidth, altezza = innerHeight, timer = 0;
  addEventListener('resize', () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      // su mobile la barra dell'indirizzo cambia l'altezza: si ricrea solo se il cambio è vero
      if (innerWidth !== larghezza || Math.abs(innerHeight - altezza) > 140) {
        larghezza = innerWidth; altezza = innerHeight; prepara();
      }
    }, 180);
  });
  riavvia();
}
