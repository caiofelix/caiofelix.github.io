import './style.css';
import quotesData from './quotes.json';

// Relógio e data, no estilo do `date` do Unix: sex 18 dez 2026 16:40 -03
const dateTimeFormat = new Intl.DateTimeFormat('pt-BR', {
  weekday: 'short',
  day: '2-digit',
  month: 'short',
  year: 'numeric',
  hour: '2-digit',
  minute: '2-digit',
  hourCycle: 'h23',
  timeZoneName: 'shortOffset',
});

function updateDateTime() {
  const now = new Date();
  const parts = Object.fromEntries(
    dateTimeFormat.formatToParts(now).map(({ type, value }) => [type, value]),
  );
  // pt-BR abrevia com ponto ("sex.", "dez."); o `date` não.
  const weekday = parts.weekday.replace('.', '');
  const month = parts.month.replace('.', '');
  // shortOffset vem como "GMT-3"; queremos "-03".
  const offset = parts.timeZoneName
    .replace('GMT', '')
    .replace(/([+-])(\d)(?::(\d{2}))?$/, (_, sign, hours, minutes) =>
      `${sign}${hours.padStart(2, '0')}${minutes && minutes !== '00' ? `:${minutes}` : ''}`,
    );

  const element = document.getElementById('current-datetime');
  if (element) {
    element.textContent =
      `${weekday} ${parts.day} ${month} ${parts.year} ` +
      `${parts.hour}:${parts.minute} ${offset}`;
  }

  // Atualiza na virada do minuto, sem precisar de segundos.
  setTimeout(updateDateTime, 60_000 - (now.getSeconds() * 1000 + now.getMilliseconds()));
}

updateDateTime();

// Frases aleatórias (importadas diretamente de src/quotes.json em tempo de build)
function normalizeQuotes(data) {
  if (Array.isArray(data)) return data;
  return Object.entries(data).flatMap(([artist, items]) =>
    items.map((item) => ({ ...item, artist }))
  );
}

function renderRandomQuote(quotesPool) {
  if (!quotesPool || quotesPool.length === 0) return;

  let lastQuote = null;
  try {
    lastQuote = sessionStorage.getItem('last_quote');
  } catch (_) {}

  let candidates = quotesPool;
  if (quotesPool.length > 1 && lastQuote) {
    const filtered = quotesPool.filter((item) => item.quote !== lastQuote);
    if (filtered.length > 0) candidates = filtered;
  }

  const chosen = candidates[Math.floor(Math.random() * candidates.length)];

  try {
    sessionStorage.setItem('last_quote', chosen.quote);
  } catch (_) {}

  const quoteBox = document.getElementById('random-quote');
  const quoteText = document.getElementById('quote-text');
  const quoteSong = document.getElementById('quote-song');
  const quoteArtist = document.getElementById('quote-artist');

  if (quoteBox && quoteText && quoteSong && quoteArtist) {
    quoteText.textContent = `"${chosen.quote}"`;
    quoteSong.textContent = `— ${chosen.song}`;
    quoteArtist.textContent = chosen.artist;
    quoteBox.classList.add('loaded');
  }
}

renderRandomQuote(normalizeQuotes(quotesData));

const searchForm = document.getElementById('search-form');
const searchInput = document.getElementById('search-input');

// Validação de URL
function isValidUrl(string) {
  const urlRegex =
    /^(https?:\/\/(?:www\.|(?!www))[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|www\.[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|https?:\/\/[a-zA-Z0-9]+\.[^\s]{2,}|[a-zA-Z0-9-]+\.[a-zA-Z]{2,}(?:\/[^\s]*)?)$/i;
  return urlRegex.test(string);
}

// Submissão da pesquisa (abre sempre em nova aba)
searchForm.addEventListener('submit', (e) => {
  e.preventDefault();
  const query = searchInput.value.trim();
  if (!query) return;

  let targetUrl = '';
  if (isValidUrl(query)) {
    targetUrl = query;
    if (!targetUrl.startsWith('http://') && !targetUrl.startsWith('https://')) {
      targetUrl = `https://${targetUrl}`;
    }
  } else {
    targetUrl = `https://www.google.com/search?q=${encodeURIComponent(query)}`;
  }

  window.open(targetUrl, '_blank', 'noopener,noreferrer');
  searchInput.value = '';
});

// Limpar pesquisa com tecla Escape
searchInput.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    searchInput.value = '';
  }
});

// Digitar em qualquer lugar da tela foca automaticamente na search box
document.addEventListener('keydown', (e) => {
  if (e.ctrlKey || e.altKey || e.metaKey) return;
  if (document.activeElement !== searchInput && e.key.length === 1) {
    searchInput.focus();
  }
});

// Arte aleatória: um loop por visita, como as citações.
// Arquivos em public/media/art/ (720x540, webm + mp4 + poster).
const ART = [
  'golden',
  'bebop-ed',
  'bebop-ed-upside',
  'gits-typing',
  'gits-hands',
  'lain-desk',
  'lain-room',
  'eva-magi',
  'akira-interface',
  'akira-panel',
];

function renderRandomArt() {
  const video = document.getElementById('art-video');
  if (!video) return;
  const pick = ART[Math.floor(Math.random() * ART.length)];
  // Poster como fundo do quadro + fade-in quando o loop estiver pronto:
  // sem retângulo preto e sem flash do Golden Boy antes da troca.
  const frame = video.parentElement;
  const poster = pick === 'golden'
    ? '/media/cat-poster.webp'
    : `/media/art/${pick}-poster.webp`;
  frame.style.backgroundImage = `url(${poster})`;
  video.addEventListener('canplay', () => video.classList.add('loaded'), { once: true });
  if (pick === 'golden') return; // já é o padrão do HTML
  video.setAttribute('aria-label', pick.replaceAll('-', ' '));
  video.poster = poster;
  video.innerHTML =
    `<source src="/media/art/${pick}.webm" type="video/webm" />` +
    `<source src="/media/art/${pick}.mp4" type="video/mp4" />`;
  video.load();
  video.play().catch(() => {});
}

renderRandomArt();
