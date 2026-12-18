import './style.css';
import quotesData from './quotes.json';

// Relógio e data
function updateDateTime() {
  const now = new Date();
  const hours = String(now.getHours()).padStart(2, '0');
  const minutes = String(now.getMinutes()).padStart(2, '0');
  const seconds = String(now.getSeconds()).padStart(2, '0');
  const timeString = `${hours}:${minutes}:${seconds}`;

  const dateString = now.toLocaleDateString('pt-BR', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });

  const element = document.getElementById('current-datetime');
  if (element) {
    element.textContent = `${dateString} - ${timeString}`;
  }
}

setInterval(updateDateTime, 1000);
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
