// Follow the first supported browser language until the reader makes a choice.
(() => {
  const languages = mejournalLanguages;
  const picker = document.querySelector('.language select');
  const key = 'mejournal.language';
  const supported = id => Object.prototype.hasOwnProperty.call(languages, id);

  function match(tag) {
    if (!tag) return;
    if (supported(tag)) return tag;
    const parts = tag.toLowerCase().split('-');
    if (parts[0] === 'zh') {
      if (parts.includes('hans')) return 'zh-Hans';
      return parts.some(p => ['hant', 'hk', 'mo', 'tw'].includes(p)) ? 'zh-Hant' : 'zh-Hans';
    }
    if (parts[0] === 'pt') return 'pt-BR';
    if (supported(parts[0])) return parts[0];
  }

  function preferred() {
    const shared = match(new URLSearchParams(location.search).get('lang'));
    if (shared) return shared;
    try {
      const saved = localStorage.getItem(key);
      if (supported(saved)) return saved;
    } catch { /* The language picker also works without storage. */ }
    return (navigator.languages || [navigator.language]).map(match).find(Boolean) || 'en';
  }

  for (const [id, translation] of Object.entries(languages)) {
    const option = new Option(translation.name, id);
    option.lang = id;
    picker.add(option);
  }
  const screenshots = Array.from(document.querySelectorAll('[src^="shots/"], [srcset^="shots/"]'), el => {
    const attr = el.hasAttribute('srcset') ? 'srcset' : 'src';
    return { el, attr, path: el.getAttribute(attr).slice('shots/'.length) };
  });
  const installers = document.querySelectorAll('[data-installer]');
  const release = installers[0].getAttribute('href').replace(/[^/]+$/, '');

  function apply(id) {
    const t = languages[id];
    document.documentElement.lang = id;
    document.title = 'Mejournal — ' + t.hero;
    document.querySelector('meta[name="description"]').content = t.lead + ' ' + t.storage;
    document.querySelector('meta[property="og:locale"]').content = t.region;
    document.querySelector('meta[property="og:title"]').content = document.title;
    document.querySelector('meta[property="og:description"]').content = t.lead;
    const thanks = document.querySelector('.thanks');
    const parts = t.salute.split(/[\[\]]/);
    thanks.title = t.thanks;
    thanks.lang = id;
    for (const [index, child] of Array.from(thanks.children).entries()) child.textContent = parts[index];
    thanks.querySelector('a').setAttribute('aria-label', t.thanks + ' · X');
    picker.value = id;
    picker.previousElementSibling.textContent = t.name;
    picker.setAttribute('aria-label', t.language);
    picker.parentElement.hidden = false;
    for (const el of document.querySelectorAll('[data-copy]')) {
      const text = t[el.dataset.copy];
      const link = el.querySelector('a');
      if (link) {
        const [before, label, after] = text.split(/[\[\]]/);
        link.textContent = label;
        el.replaceChildren(before, link, after);
      } else {
        el.textContent = text;
      }
    }
    for (const el of document.querySelectorAll('[data-label]')) {
      el.setAttribute('aria-label', t[el.dataset.label]);
    }
    for (const el of document.querySelectorAll('[data-alt]')) {
      el.alt = t[el.dataset.alt].replace(/[\[\]]/g, '');
    }
    const original = id === 'zh-Hans';
    const filename = 'Mejournal-macOS' + (original ? '' : '-' + id) + '.dmg';
    for (const el of installers) el.setAttribute('href', release + filename);
    installers[1].textContent = filename + ' ↓';
    const mb = (t.bytes / 1e6).toLocaleString(id, { maximumFractionDigits: 2 });
    document.querySelector('[data-size]').textContent = mb + ' MB';
    document.querySelector('[data-apple]').href = 'https://support.apple.com/' + t.apple + '/102445';
    const base = original ? 'shots/' : 'shots/' + id + '/';
    for (const {el, attr, path} of screenshots) {
      if (el.getAttribute(attr) !== base + path) el.setAttribute(attr, base + path);
    }
  }

  picker.addEventListener('change', () => {
    const id = picker.value;
    apply(id);
    try { localStorage.setItem(key, id); } catch {}
    const url = new URL(location.href);
    url.searchParams.set('lang', id);
    try { history.replaceState(null, '', url); } catch {}
    window.dispatchEvent(new Event('resize'));
  });
  apply(preferred());
})();


// A direct link shows the help alongside the download, below the fixed header.
(() => {
  const help = document.querySelector('.install-guide');
  const link = document.querySelector('.get a[href="#install-help"]');
  if (!help || !link) return;

  function reveal() {
    help.open = true;
  }
  link.addEventListener('click', reveal);
  function followLink() {
    if (location.hash === '#install-help') reveal();
  }
  window.addEventListener('hashchange', followLink);
  followLink();
})();

// The same logo travels between the space reserved in the hero and the one in the header.
(() => {
  const logo = document.querySelector('[data-morph-el="logo"]');
  const from = document.querySelector('[data-morph-from="logo"]');
  const to = document.querySelector('[data-morph-to="logo"]');
  const bar = document.querySelector('.bar');
  const nav = bar?.querySelector('nav');
  const nightShot = document.querySelector('[data-dark-paper]');
  if (!logo || !from || !to || !nav) return;

  const calm = window.matchMedia('(prefers-reduced-motion: reduce)');
  // Angular frequency of the critically damped spring, in radians per second.
  const quickness = 18;
  let start, end;
  let nightStart = Infinity, nightEnd = Infinity;
  let trip = 1;
  let target = 0;
  let progress = 0;
  let speed = 0;
  let frame = 0;
  let last = 0;

  function measure() {
    const a = from.getBoundingClientRect();
    const b = to.getBoundingClientRect();
    const y = window.scrollY;
    start = { x: a.left + a.width / 2, y: a.top + y + a.height / 2, size: a.height };
    end = { x: b.left + b.width / 2, y: b.top + b.height / 2, size: b.height };
    if (nightShot) {
      const shot = nightShot.getBoundingClientRect();
      nightStart = shot.top + y - end.y;
      nightEnd = shot.bottom + y - end.y;
    }
    bar.style.setProperty('--nav-width', `${nav.offsetWidth}px`);
    trip = Math.max(1, start.y - end.y);
  }

  function lerp(a, b, t) {
    return a + (b - a) * t;
  }

  function updateScroll() {
    const y = window.scrollY;
    target = Math.min(Math.max(0, y) / trip, 1);
    bar.toggleAttribute('data-over-night', y >= nightStart && y < nightEnd);
  }

  function draw() {
    // Position and scale share one continuous scroll position, even across a Page Down.
    const p = progress;
    const t = p * p * p * (p * (p * 6 - 15) + 10);
    const x = lerp(start.x, end.x, t);
    const y = lerp(start.y, end.y, p);
    logo.style.transform =
      `translate3d(${(x - start.size / 2).toFixed(2)}px, ${(y - start.size / 2).toFixed(2)}px, 0)` +
      ` scale(${lerp(1, end.size / start.size, t).toFixed(4)})`;
    bar.style.setProperty('--morph-t', t.toFixed(4));
    const links = Math.max(0, 4 * t - 3);
    bar.style.setProperty('--links-t', links.toFixed(4));
    bar.toggleAttribute('data-links', links > 0);
  }

  function tick(now) {
    const dt = Math.max(0, (now - last) / 1000);
    last = now;
    // The exact spring step keeps the same timing at different refresh rates.
    const gap = progress - target;
    const velocity = speed + quickness * gap;
    const decay = Math.exp(-quickness * dt);
    progress = target + (gap + velocity * dt) * decay;
    speed = (speed - quickness * velocity * dt) * decay;
    if (Math.abs(target - progress) < 0.0005 && Math.abs(speed) < 0.002) {
      progress = target;
      speed = 0;
    }
    draw();
    frame = progress === target && speed === 0 ? 0 : requestAnimationFrame(tick);
  }

  function sync() {
    updateScroll();
    if (calm.matches) {
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      speed = 0;
      if (progress !== target) {
        progress = target;
        draw();
      }
    } else if (!frame && (progress !== target || speed !== 0)) {
      last = performance.now();
      frame = requestAnimationFrame(tick);
    }
  }

  function layout() {
    measure();
    draw();
    sync();
  }

  document.body.classList.add('morph-active');
  measure();
  updateScroll();
  progress = target;
  draw();
  window.addEventListener('scroll', sync, { passive: true });
  window.addEventListener('resize', layout);
  window.addEventListener('pageshow', layout);
  document.fonts.ready.then(layout);
  calm.addEventListener('change', sync);
})();
