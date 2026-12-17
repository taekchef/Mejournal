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
