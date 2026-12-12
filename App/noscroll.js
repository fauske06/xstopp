// ==UserScript==
// @name         X: Ingen videoscrolling og reklame
// @description  Se én video på X uten å kunne sveipe/scrolle videre til neste. Videoen går i loop i stedet for å hoppe til neste. Skjuler også reklame, og gjemmer menyer og knapper ved scrolling.
// @version      1.4
// @match        https://x.com/*
// @match        https://mobile.x.com/*
// @match        https://twitter.com/*
// @match        https://mobile.twitter.com/*
// @run-at       document-start
// @inject-into  content
// ==/UserScript==

(function () {
  'use strict';

  // Den fullskjerms videofeeden på X. To varianter finnes:
  // - nyere: [data-immersive-viewer] med en .snap-y-container som scroller
  // - mobil: [data-testid="vss-scroll-view"] på /<bruker>/status/<id>/mediaviewer
  const PAGER = '[data-immersive-viewer] .snap-y, [data-testid="vss-scroll-view"]';
  const VIEWER_ROUTE = /^\/[A-Za-z0-9_]{1,20}\/status\/(\d+)\/mediaviewer\/?$/i;
  const IGNORE = 'input, textarea, select, [contenteditable="true"], [role="slider"], [role="spinbutton"], [role="menu"]';
  const KEYS = new Set(['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp', ' ', 'j', 'k']);

  // 1) Skru av selve scrollingen i videofeeden
  const style = document.createElement('style');
  style.textContent = `
    [data-immersive-viewer] .snap-y,
    [data-testid="vss-scroll-view"] {
      overflow-y: hidden !important;
      overscroll-behavior: none !important;
      touch-action: pan-x pinch-zoom !important;
    }
  `;
  // Ved document-start finnes ikke <html> alltid ennå, så vent på den
  const addStyle = () => {
    const root = document.head || document.documentElement;
    if (root) root.appendChild(style);
    return !!root;
  };
  if (!addStyle()) {
    const mo = new MutationObserver(() => { if (addStyle()) mo.disconnect(); });
    mo.observe(document, { childList: true, subtree: true });
  }

  const onViewerRoute = () => VIEWER_ROUTE.test(location.pathname);

  function inVideoFeed(target) {
    const el = target instanceof Element ? target : target && target.parentElement;
    if (!el || el.closest(IGNORE)) return false;
    // Kommentarfelt o.l. som åpnes oppå videoen skal fortsatt kunne scrolles
    const dialog = el.closest('[role="dialog"]');
    if (dialog && !dialog.querySelector('video')) return false;
    return !!el.closest(PAGER) || onViewerRoute();
  }

  function block(event) {
    event.preventDefault();
    event.stopImmediatePropagation();
  }

  // 2) Blokker loddrette sveip (mobil)
  let startX = 0, startY = 0;
  window.addEventListener('touchstart', (e) => {
    const t = e.touches[0];
    if (t) { startX = t.clientX; startY = t.clientY; }
  }, { capture: true, passive: true });

  function onTouchMove(e) {
    const t = e.touches[0];
    if (!t || e.touches.length > 1) return; // la zoom med to fingre være
    const dx = Math.abs(t.clientX - startX);
    const dy = Math.abs(t.clientY - startY);
    if (dy > dx && inVideoFeed(e.target)) block(e);
  }

  // Noen sveip styres med pointer-hendelser i stedet for touch
  let pStartX = 0, pStartY = 0;
  window.addEventListener('pointerdown', (e) => {
    if (e.pointerType === 'touch') { pStartX = e.clientX; pStartY = e.clientY; }
  }, { capture: true, passive: true });

  window.addEventListener('pointermove', (e) => {
    if (e.pointerType !== 'touch') return;
    const dx = Math.abs(e.clientX - pStartX);
    const dy = Math.abs(e.clientY - pStartY);
    if (dy > dx && inVideoFeed(e.target)) e.stopImmediatePropagation();
  }, { capture: true, passive: true });

  // 3) Blokker scrollhjul/styreflate (PC/Mac)
  function onWheel(e) {
    if (Math.abs(e.deltaY) >= Math.abs(e.deltaX) && inVideoFeed(e.target)) block(e);
  }

  // Lyttere som kan stoppe scrolling gjør resten av X tregere å scrolle i.
  // Derfor kobles de bare på mens videofeeden faktisk er åpen.
  const BLOCK_OPTS = { capture: true, passive: false };
  let blocking = false;
  function updateBlocking() {
    const open = onViewerRoute() || !!document.querySelector(PAGER);
    if (open === blocking) return;
    blocking = open;
    const fn = open ? 'addEventListener' : 'removeEventListener';
    window[fn]('touchmove', onTouchMove, BLOCK_OPTS);
    window[fn]('wheel', onWheel, BLOCK_OPTS);
  }
  setInterval(updateBlocking, 250);
  window.addEventListener('pointerdown', updateBlocking, { capture: true, passive: true });
  window.addEventListener('popstate', updateBlocking);

  // 4) Blokker piltaster, j/k, Page Up/Down og mellomrom i feeden
  window.addEventListener('keydown', (e) => {
    if (e.altKey || e.ctrlKey || e.metaKey || e.isComposing) return;
    const key = e.key.length === 1 ? e.key.toLowerCase() : e.key;
    if (KEYS.has(key) && inVideoFeed(e.target)) block(e);
  }, true);

  // 5) Ingen automatisk hopp til neste video: loop i stedet
  document.addEventListener('play', (e) => {
    const v = e.target;
    if (v instanceof HTMLVideoElement && inVideoFeed(v)) v.loop = true;
  }, true);

  window.addEventListener('ended', (e) => {
    const v = e.target;
    if (!(v instanceof HTMLVideoElement) || !inVideoFeed(v)) return;
    e.stopImmediatePropagation(); // X bruker "ended" til å gå videre
    v.currentTime = 0;
    v.play().catch(() => {});
  }, true);

  // 6) Sikkerhetsnett: hvis X likevel bytter til en annen video i feeden
  //    (ny status-id i adressen), gå tilbake.
  let lockedId = null;
  let lastBack = 0;
  setInterval(() => {
    const m = location.pathname.match(VIEWER_ROUTE);
    if (!m) { lockedId = null; return; }
    if (lockedId === null) { lockedId = m[1]; return; }
    if (m[1] === lockedId) return;
    const now = Date.now();
    if (now - lastBack < 1500) return; // venter på at tilbake-hoppet skjer
    if (now - lastBack < 4000) { lockedId = m[1]; return; } // virket ikke: gi opp, ingen evig løkke
    lastBack = now;
    history.back();
  }, 300);
  // 7) Skjul reklame (promoterte innlegg, kort-annonser, betalte samarbeid, trender, varsler)
  const PROMOTED_PATH = 'M19.498 3h-15c-1.381 0-2.5 1.12-2.5 2.5v13c0 1.38 1.119 2.5 2.5 2.5h15c1.381 0 2.5-1.12 2.5-2.5v-13c0-1.38-1.119-2.5-2.5-2.5zm-3.502 12h-2v-3.59l-5.293 5.3-1.414-1.42L12.581 10H8.996V8h7v7z';
  const AD_NOTIFICATION_PATH = 'M18.766 2H7.323l-4.8 12h5.324l';
  const ITEM = '[data-testid="cellInnerDiv"], li[data-index]';
  // "Annonse fra nettside.no" står på lenkekort i annonser (engelsk, norsk, svensk, dansk, tysk)
  const AD_FROM = new RegExp('^(?:' + ['Ad from', 'Annonse fra', 'Annons från', 'Annonce fra', 'Anzeige von']
    .join('|') + ') \\S+\\.\\S+$');

  const adStyle = document.createElement('style');
  adStyle.textContent = `
    .xstopp-ad { height: 1px !important; min-height: 1px !important; overflow: hidden !important; }
    .xstopp-ad > * { display: none !important; }
    [data-testid="trend"]:has(path[d="${PROMOTED_PATH}"]) { display: none !important; }
    main + aside > div > div > section [data-navigation-stop]:has([data-icon="icon-promoted-square-fill"]) { display: none !important; }
    [role="dialog"] div:has(> a[href^="https://apps.apple.com/app/apple-store/id333903271"]) { display: none !important; }
  `;
  const addAdStyle = () => {
    const root = document.head || document.documentElement;
    if (root) root.appendChild(adStyle);
    return !!root;
  };
  if (!addAdStyle()) {
    const mo2 = new MutationObserver(() => { if (addAdStyle()) mo2.disconnect(); });
    mo2.observe(document, { childList: true, subtree: true });
  }

  // Leter i Reacts interne data etter merket "promoted" (virker inne i XStopp-appen)
  function promotedInReact(article) {
    const key = Object.keys(article).find((k) => k.startsWith('__reactFiber$'));
    let fiber = key ? article[key] : null;
    for (let depth = 0; fiber && depth < 50; fiber = fiber.return, depth++) {
      if (fiber.stateNode && fiber.stateNode.matches && fiber.stateNode.matches(ITEM)) break;
      for (const props of [fiber.memoizedProps, fiber.alternate && fiber.alternate.memoizedProps]) {
        if (props && props.promotion && props.promotion.type === 'promoted') return true;
      }
    }
    return false;
  }

  function isAd(article) {
    // Gammel layout: hele innlegget ligger inni annonse-sporingen.
    // (Bare closest: videospillere i vanlige innlegg bruker samme merke inni seg.)
    if (article.closest('[data-testid="placementTracking"]')) return true;
    const body = article.querySelector(':scope > article') || article;
    // "Annonse"-merket er en lenke til profilen rett ved siden av ...-knappen
    const disclosure = body.querySelector('a[href]:has(+ button use[href="#icon-more-dots-hor"])');
    if (disclosure && /^\/[A-Za-z0-9_]{1,20}$/.test(disclosure.getAttribute('href') || '')) return true;
    // Lenkekort med "Annonse fra nettside"
    for (const label of body.querySelectorAll('a[href][target="_blank"] div:not(:has(div))')) {
      if (label.closest('[data-slot="embedded-tweet-frame"]')) continue;
      if (AD_FROM.test(label.textContent.trim())) return true;
    }
    // Betalt «boost»
    if (body.querySelector(':scope > :is(span, button) [data-icon="icon-rocket"]')) return true;
    // Betalt samarbeid (merket med X sin regel-lenke for sponsing)
    if (body.querySelector('a[href^="https://help.x.com/"][href$="/rules-and-policies/paid-partnerships-policy"]:has([data-icon="icon-promoted-square-fill"])')) return true;
    try { return promotedInReact(article); } catch (e) { return false; }
  }

  function scanAds() {
    try { markChrome(); } catch (e) {}
    for (const article of document.querySelectorAll('article')) {
      if (article.parentElement && article.parentElement.closest('article')) continue; // sitat inni et innlegg
      const item = article.closest(ITEM);
      if (!item) continue;
      item.classList.toggle('xstopp-ad', isAd(article));
    }
    // Reklame i varsler
    for (const note of document.querySelectorAll('[data-testid="notification"]')) {
      const item = note.closest(ITEM);
      if (!item) continue;
      const path = note.querySelector('svg path');
      const d = path ? path.getAttribute('d') || '' : '';
      item.classList.toggle('xstopp-ad', d.startsWith(AD_NOTIFICATION_PATH));
    }
  }

  // 8) Bunnmeny, skriveknapp og «nye innlegg»-boblen gjemmes ved scrolling nedover (som toppmenyen)
  const CHROME_BOTTOM = [
    'nav:has(> div > a[href="/home"], > div svg:is([data-icon="icon-home"], [data-icon="icon-home-fill"]))',
    '[data-testid="BottomBar"]',
    'button[data-compose-fab="true"]',
    '[data-testid="FloatingActionButtons_Tweet_Button"]',
  ].join(', ');
  const CHROME_TOP = [
    '[role="status"]:has(button[aria-keyshortcuts="."])',
    'button[aria-keyshortcuts="."]',
    '[data-testid="pillLabel"]',
  ].join(', ');
  // «Nye innlegg»-boblen: liten knapp øverst med profilbilder og teksten «posted»
  const PILL_TEXT = /\b(posted|postet|publiserte|har lagt ut)\b/i;
  function isNewPostsPill(el) {
    if (el.closest('article')) return false;
    const text = (el.textContent || '').trim();
    if (!text || text.length > 40 || !PILL_TEXT.test(text)) return false;
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0 || r.height > 80 || r.width > window.innerWidth * 0.85) return false;
    return r.top < window.innerHeight * 0.4;
  }
  const chromeStyle = document.createElement('style');
  chromeStyle.textContent = `
    .xstopp-chrome-bottom, .xstopp-chrome-top {
      transition: transform 0.25s ease, opacity 0.25s ease !important;
    }
    html.xstopp-chrome-hidden .xstopp-chrome-bottom {
      transform: translateY(calc(100% + 60px)) !important;
      opacity: 0 !important;
      pointer-events: none !important;
    }
    html.xstopp-chrome-hidden .xstopp-chrome-top {
      transform: translateY(-200%) !important;
      opacity: 0 !important;
      pointer-events: none !important;
    }
  `;
  const addChromeStyle = () => {
    const root = document.head || document.documentElement;
    if (root) root.appendChild(chromeStyle);
    return !!root;
  };
  if (!addChromeStyle()) {
    const mo3 = new MutationObserver(() => { if (addChromeStyle()) mo3.disconnect(); });
    mo3.observe(document, { childList: true, subtree: true });
  }

  // Flytt den nærmeste faste «holderen» (så bakgrunnen blir med), men aldri en stor container
  function chromeTarget(el) {
    let target = el;
    for (let p = el, i = 0; p && p !== document.body && i < 6; p = p.parentElement, i++) {
      const pos = getComputedStyle(p).position;
      if (pos === 'fixed' || pos === 'sticky') {
        if (p.offsetHeight < window.innerHeight * 0.4) target = p;
        break;
      }
    }
    return target;
  }

  function markChrome() {
    for (const el of document.querySelectorAll(CHROME_BOTTOM)) chromeTarget(el).classList.add('xstopp-chrome-bottom');
    for (const el of document.querySelectorAll(CHROME_TOP)) el.classList.add('xstopp-chrome-top');
    for (const el of document.querySelectorAll('button, [role="button"]')) {
      if (!el.classList.contains('xstopp-chrome-top') && isNewPostsPill(el)) el.classList.add('xstopp-chrome-top');
    }
  }

  function setChromeHidden(hidden) {
    document.documentElement.classList.toggle('xstopp-chrome-hidden', hidden);
  }

  // Retning på scrollingen: litt «dødsone» så det ikke blinker ved små bevegelser
  const lastScroll = new WeakMap();
  let travel = 0;
  document.addEventListener('scroll', (e) => {
    const el = e.target === document ? (document.scrollingElement || document.documentElement) : e.target;
    if (!(el instanceof Element) || el.clientHeight < window.innerHeight * 0.5) return; // ignorer små rammer
    const y = el.scrollTop;
    const last = lastScroll.has(el) ? lastScroll.get(el) : y;
    lastScroll.set(el, y);
    const delta = y - last;
    if (delta === 0) return;
    if (y < 60) { travel = 0; setChromeHidden(false); return; }
    travel = (Math.sign(delta) === Math.sign(travel)) ? travel + delta : delta;
    if (travel > 12) setChromeHidden(true);
    else if (travel < -12) setChromeHidden(false);
  }, { capture: true, passive: true });

  // Vis alt igjen når man bytter side, eller når videofeeden åpnes
  let lastPath = location.pathname;
  setInterval(() => {
    if (location.pathname !== lastPath) {
      lastPath = location.pathname;
      travel = 0;
      setChromeHidden(false);
    }
  }, 300);

  let adTimer = null;
  const scheduleScan = () => {
    if (adTimer) return;
    adTimer = setTimeout(() => { adTimer = null; scanAds(); }, 200);
  };
  const startAdObserver = () => {
    if (!document.body) return false;
    new MutationObserver(scheduleScan).observe(document.body, { childList: true, subtree: true });
    scheduleScan();
    return true;
  };
  if (!startAdObserver()) document.addEventListener('DOMContentLoaded', startAdObserver);
})();
