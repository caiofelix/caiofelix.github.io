import './style.css';
import quotesByArtist from '../src/quotes.json';

const container = document.getElementById('quotes');
const filterInput = document.getElementById('quote-filter');
const countEl = document.getElementById('quote-count');
const emptyEl = document.getElementById('quotes-empty');

const entries = Object.entries(quotesByArtist).flatMap(([artist, quotes]) =>
  quotes.map(({ quote, song }) => ({ artist, quote, song })),
);

function normalize(text) {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
}

function render(filter = '') {
  const needle = normalize(filter.trim());
  const visible = entries.filter(
    ({ artist, quote, song }) =>
      !needle || normalize(`${quote} ${song} ${artist}`).includes(needle),
  );

  container.replaceChildren();

  for (const artist of Object.keys(quotesByArtist)) {
    const artistQuotes = visible.filter((entry) => entry.artist === artist);
    if (!artistQuotes.length) continue;

    const group = document.createElement('section');
    group.className = 'quote-group';

    const heading = document.createElement('h3');
    heading.textContent = artist;
    group.append(heading);

    const list = document.createElement('ul');
    list.className = 'quote-list';

    for (const { quote, song } of artistQuotes) {
      const item = document.createElement('li');
      item.className = 'quote-item';

      const blockquote = document.createElement('blockquote');
      const text = document.createElement('p');
      text.textContent = `“${quote}”`;
      const footer = document.createElement('footer');
      footer.textContent = song;
      blockquote.append(text, footer);
      item.append(blockquote);
      list.append(item);
    }

    group.append(list);
    container.append(group);
  }

  countEl.textContent = `${visible.length} de ${entries.length} citações`;
  emptyEl.hidden = visible.length > 0;
}

filterInput.addEventListener('input', () => render(filterInput.value));
render();
