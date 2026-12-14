/* Page behaviour: mobile menu, scroll reveals, the tagline word reveal and
   the current section in the navigation. No scroll work runs outside
   requestAnimationFrame. */
(function () {
  'use strict';
  var reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // ---- mobile menu ----
  var nav = document.getElementById('nav');
  var toggle = nav && nav.querySelector('.nav-toggle');
  var menu = document.getElementById('menu');
  var root = document.documentElement;
  function setMenu(open) {
    if (!toggle || !menu) return;
    toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    toggle.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
    if (open) {
      menu.hidden = false;
      requestAnimationFrame(function () { requestAnimationFrame(function () { root.classList.add('nav-open'); }); });
      document.body.style.overflow = 'hidden';
    } else {
      root.classList.remove('nav-open');
      document.body.style.overflow = '';
      setTimeout(function () { if (!root.classList.contains('nav-open')) menu.hidden = true; }, 300);
    }
  }
  if (toggle) {
    toggle.addEventListener('click', function () { setMenu(toggle.getAttribute('aria-expanded') !== 'true'); });
    menu.addEventListener('click', function (e) { if (e.target.closest('a')) setMenu(false); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && root.classList.contains('nav-open')) { setMenu(false); toggle.focus(); } });
  }

  // ---- scroll reveals: once per element ----
  var reveals = document.querySelectorAll('.reveal');
  if ('IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); } });
    }, { rootMargin: '0px 0px -10% 0px', threshold: 0.1 });
    reveals.forEach(function (el) { io.observe(el); });
  } else {
    reveals.forEach(function (el) { el.classList.add('in'); });
  }

  // ---- tagline: words go from muted to full, one at a time, in reading order ----
  var tag = document.querySelector('[data-tagline]');
  if (tag) {
    var words = [];
    var parts = tag.innerHTML.split(/(<br\s*\/?>)/i);
    tag.innerHTML = parts.map(function (part) {
      if (/^<br/i.test(part)) return '';
      return '<span class="ln">' + part.split(/\s+/).filter(Boolean).map(function (w) { return '<span class="w">' + w + '</span>'; }).join(' ') + '</span>';
    }).join('');
    words = Array.prototype.slice.call(tag.querySelectorAll('.w'));
    if (reduce) {
      words.forEach(function (w) { w.classList.add('on'); });
    } else {
      var lit = 0, ticking = false;
      var update = function () {
        ticking = false;
        var r = tag.getBoundingClientRect(), vh = window.innerHeight || 800;
        // progress runs from 0 when the block's top reaches 85% of the screen to 1 when its bottom reaches 45%
        var start = vh * 0.85, end = vh * 0.45;
        var p = (start - r.top) / ((start - end) + r.height);
        var target = Math.max(0, Math.min(words.length, Math.floor(p * (words.length + 1))));
        while (lit < target) { words[lit].classList.add('on'); lit++; }
        if (lit >= words.length) window.removeEventListener('scroll', onScroll);
      };
      var onScroll = function () { if (!ticking) { ticking = true; requestAnimationFrame(update); } };
      window.addEventListener('scroll', onScroll, { passive: true });
      update();
    }
  }

  // ---- current section in the navigation ----
  var links = document.querySelectorAll('.nav-links a[href^="#"]');
  if ('IntersectionObserver' in window && links.length) {
    var byId = {};
    links.forEach(function (a) { byId[a.getAttribute('href').slice(1)] = a; });
    var spy = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        var a = byId[e.target.id];
        if (!a) return;
        if (e.isIntersecting) { links.forEach(function (l) { l.removeAttribute('aria-current'); }); a.setAttribute('aria-current', 'true'); }
        else if (a.getAttribute('aria-current')) a.removeAttribute('aria-current');
      });
    }, { rootMargin: '-45% 0px -50% 0px' });
    Object.keys(byId).forEach(function (id) { var s = document.getElementById(id); if (s) spy.observe(s); });
  }
})();
