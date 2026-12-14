/* Wren hero loop: a 12 second timeline that only ever writes transform and
   opacity (plus a --a custom property for the captions under the window).
   Every value is a pure function of time t, so the loop is seamless by
   construction and any moment can be shown with __wrenHero.seek(t).
   The story and timings are documented in MOTION.md. */
(function () {
  'use strict';
  var fig = document.querySelector('[data-hero]');
  if (!fig) return;

  var T = 12;          // loop length in seconds
  var STILL = 9.6;     // the frame shown under prefers-reduced-motion

  // cubic-bezier(0.22, 1, 0.36, 1), the site's base curve
  function bezier(x1, y1, x2, y2) {
    function a(p1, p2) { return 1 - 3 * p2 + 3 * p1; }
    function b(p1, p2) { return 3 * p2 - 6 * p1; }
    function c(p1) { return 3 * p1; }
    function calc(t, p1, p2) { return ((a(p1, p2) * t + b(p1, p2)) * t + c(p1)) * t; }
    function slope(t, p1, p2) { return 3 * a(p1, p2) * t * t + 2 * b(p1, p2) * t + c(p1); }
    return function (x) {
      if (x <= 0) return 0;
      if (x >= 1) return 1;
      var t = x;
      for (var i = 0; i < 8; i++) {
        var s = slope(t, x1, x2);
        if (Math.abs(s) < 1e-6) break;
        t -= (calc(t, x1, x2) - x) / s;
      }
      t = Math.min(1, Math.max(0, t));
      return calc(t, y1, y2);
    };
  }
  var ease = bezier(0.22, 1, 0.36, 1);

  function all(k) { return Array.prototype.slice.call(fig.querySelectorAll('[data-k="' + k + '"]')); }
  function one(k) { return fig.querySelector('[data-k="' + k + '"]'); }

  // ---- tracks: {el, prop: 'x'|'y'|'s'|'o'|'a', kf: [[t, v, 'step'?], ...]} ----
  var tracks = [];
  function add(els, prop, kf) {
    if (!els) return;
    if (!Array.isArray(els)) els = [els];
    els.forEach(function (el) { if (el) tracks.push({ el: el, prop: prop, kf: kf }); });
  }
  function value(kf, t) {
    if (t <= kf[0][0]) return kf[0][1];
    for (var i = 0; i < kf.length - 1; i++) {
      var a = kf[i], b = kf[i + 1];
      if (t < b[0]) {
        if (b[2] === 'step') return a[1];
        var p = (t - a[0]) / (b[0] - a[0]);
        return a[1] + (b[1] - a[1]) * ease(p);
      }
    }
    return kf[kf.length - 1][1];
  }
  // appear: fade in and rise; leave: fade out with a small lift
  function popIn(t0, d) { return [[0, 0], [t0, 0], [t0 + (d || 0.45), 1]]; }

  // ---------------- the story ----------------
  var R = [34, 29];                      // cursor resting point (em, window space)
  var HOME = [5.1, 35.8], WORK = [7.6, 35.8], STUDY = [10.1, 35.8], READ = [31, 21];

  // Beat 1: Command T, type, Return, new tab (0.5 to 4.5 s)
  add(one('k1'), 'o', [[0, 0], [0.55, 0], [0.95, 1], [2.0, 1], [2.4, 0]]);
  add(one('k1'), 'y', [[0, 1.5], [0.55, 1.5], [0.95, 0], [2.0, 0], [2.4, 0.75], [2.45, 1.5, 'step']]);
  add([one('k1a'), one('k1b')], 'y', [[0, 0], [1.12, 0], [1.22, 0.25], [1.5, 0]]);
  add(one('scrim'), 'o', [[0, 0], [1.3, 0], [1.8, 1], [3.75, 1], [4.2, 0]]);
  add(one('cmd'), 'o', [[0, 0], [1.3, 0], [1.75, 1], [3.7, 1], [4.05, 0]]);
  add(one('cmd'), 'y', [[0, 1.25], [1.3, 1.25], [1.8, 0], [3.7, 0], [4.1, -0.5], [4.2, 1.25, 'step']]);
  add(one('cmd'), 's', [[0, 0.96], [1.3, 0.96], [1.8, 1], [3.7, 1], [4.1, 0.98], [4.2, 0.96, 'step']]);
  var TYPE0 = 1.9, TYPE_STEP = 0.07;
  add(one('ph'), 'o', [[0, 1], [TYPE0, 0, 'step'], [4.3, 1, 'step']]);
  var chars = [];
  (function splitQuery() {
    var q = fig.querySelector('[data-q]');
    if (!q) return;
    var text = q.textContent; q.textContent = '';
    for (var i = 0; i < text.length; i++) {
      var sp = document.createElement('span'); sp.textContent = text[i];
      q.appendChild(sp); chars.push(sp);
    }
    chars.forEach(function (sp, i) {
      add(sp, 'o', [[0, 0], [TYPE0 + i * TYPE_STEP, 1, 'step'], [4.3, 0, 'step']]);
    });
  })();
  var caretTrack = { el: one('caret'), prop: 'x', kf: [[0, 0]] };
  tracks.push(caretTrack);
  function measureCaret() {
    if (!chars.length || !caretTrack.el) return;
    var em = parseFloat(getComputedStyle(caretTrack.el).fontSize) || 16;
    var kf = [[0, 0]];
    chars.forEach(function (sp, i) {
      var right = (sp.offsetLeft + sp.offsetWidth) / em;
      kf.push([TYPE0 + i * TYPE_STEP, right, 'step']);
    });
    kf.push([4.3, 0, 'step']);
    caretTrack.kf = kf;
  }
  // suggestions show while the bar opens; results replace them once a few letters are typed
  var RES0 = TYPE0 + 5 * TYPE_STEP;
  add(one('sug'), 'o', [[0, 1], [RES0 - 0.05, 1], [RES0 + 0.2, 0], [4.3, 1, 'step']]);
  all('res').forEach(function (li, i) {
    var t0 = RES0 + i * 0.08;
    add(li, 'o', [[0, 0], [t0, 0], [t0 + 0.4, 1], [4.3, 0, 'step']]);
    add(li, 'y', [[0, 0.5], [t0, 0.5], [t0 + 0.5, 0], [4.3, 0.5, 'step']]);
  });
  add(one('k2'), 'o', [[0, 0], [3.0, 0], [3.35, 1], [3.85, 1], [4.25, 0]]);
  add(one('k2'), 'y', [[0, 1.5], [3.0, 1.5], [3.35, 0], [3.85, 0], [4.25, 0.75], [4.3, 1.5, 'step']]);
  add(one('k2a'), 'y', [[0, 0], [3.45, 0], [3.55, 0.25], [3.8, 0]]);
  // the page swaps and the tab appears; everything in Home resets at 6.2 s, while Home is off screen
  var RESET = 6.2;
  add(one('pgRecipe'), 'o', [[0, 1], [3.75, 1], [4.2, 0], [RESET, 1, 'step']]);
  add(one('pgMap'), 'o', [[0, 0], [3.85, 0], [4.35, 1], [RESET, 0, 'step']]);
  add(one('pgMap'), 'y', [[0, 1], [3.85, 1], [4.45, 0], [RESET, 1, 'step']]);
  add(one('url1'), 'o', [[0, 1], [3.8, 1], [4.2, 0], [RESET, 1, 'step']]);
  add(one('url2'), 'o', [[0, 0], [3.8, 0], [4.2, 1], [RESET, 0, 'step']]);
  add(all('tabRow0').concat(all('tabRow')), 'y', [[0, 0], [3.8, 0], [4.3, 2.25], [RESET, 0, 'step']]);
  add(one('tabNew'), 'o', [[0, 0], [3.9, 0], [4.35, 1], [RESET, 0, 'step']]);
  add(one('tabNew'), 'x', [[0, -1], [3.9, -1], [4.4, 0], [RESET, -1, 'step']]);
  add(one('lblDark'), 'o', [[0, 1], [3.8, 1], [4.15, 0], [RESET, 1, 'step']]);
  add(one('lblLight'), 'o', [[0, 0], [3.8, 0], [4.15, 1], [RESET, 0, 'step']]);

  // Beat 2: click Work, then Study; colour and pages swipe (4.5 to 7.4 s)
  var C1 = 5.0, C2 = 6.5, C3 = 10.8;
  function cursorPath(axis) {
    var i = axis === 'x' ? 0 : 1;
    return [[0, R[i]], [4.35, R[i]], [C1, WORK[i]], [6.0, WORK[i]], [C2, STUDY[i]], [7.3, STUDY[i]], [8.0, READ[i]],
            [10.15, READ[i]], [C3, HOME[i]], [11.15, HOME[i]], [11.95, R[i]]];
  }
  add(one('cursor'), 'x', cursorPath('x'));
  add(one('cursor'), 'y', cursorPath('y'));
  add(one('cursor'), 's', [[0, 1], [C1, 1], [C1 + 0.08, 0.85], [C1 + 0.3, 1], [C2, 1], [C2 + 0.08, 0.85], [C2 + 0.3, 1],
                          [C3, 1], [C3 + 0.08, 0.85], [C3 + 0.3, 1]]);
  var ring = one('ring');
  add(ring, 'x', [[0, WORK[0]], [C2, STUDY[0], 'step'], [C3, HOME[0], 'step'], [11.6, WORK[0], 'step']]);
  add(ring, 'y', [[0, WORK[1]]]);
  add(ring, 's', [[0, 0.4], [C1 + 0.05, 0.4], [C1 + 0.6, 1.4], [C2 + 0.05, 0.4, 'step'], [C2 + 0.6, 1.4], [C3 + 0.05, 0.4, 'step'], [C3 + 0.6, 1.4], [11.6, 0.4, 'step']]);
  add(ring, 'o', [[0, 0], [C1 + 0.05, 0.9, 'step'], [C1 + 0.6, 0], [C2 + 0.05, 0.9, 'step'], [C2 + 0.6, 0], [C3 + 0.05, 0.9, 'step'], [C3 + 0.6, 0]]);
  var S1 = C1 + 0.05, S2 = C2 + 0.05, S3 = C3 + 0.05, SW = 0.6;
  add(one('frameWork'), 'o', [[0, 0], [S1, 0], [S1 + 0.5, 1], [S2 + SW + 0.05, 0, 'step']]);
  add(one('frameStudy'), 'o', [[0, 0], [S2, 0], [S2 + 0.5, 1], [S3, 1], [S3 + 0.6, 0]]);
  add(one('sideStrip'), 'x', [[0, 0], [S1, 0], [S1 + SW, -15], [S2, -15], [S2 + SW, -30], [S3, -30], [S3 + 0.8, 0]]);
  add(one('pgStrip'), 'x', [[0, 0], [S1, 0], [S1 + SW, -44.5], [S2, -44.5], [S2 + SW, -89], [S3, -89], [S3 + 0.8, 0]]);
  add(one('swHl'), 'x', [[0, 0], [S1, 0], [S1 + 0.5, 2.5], [S2, 2.5], [S2 + 0.5, 5], [S3, 5], [S3 + 0.55, 0]]);

  // Beat 3: Option Command S, the article becomes three points (7.4 to 10.8 s)
  add(one('k3'), 'o', [[0, 0], [7.45, 0], [7.85, 1], [8.6, 1], [9.0, 0]]);
  add(one('k3'), 'y', [[0, 1.5], [7.45, 1.5], [7.85, 0], [8.6, 0], [9.0, 0.75], [9.05, 1.5, 'step']]);
  add([one('k3a'), one('k3b'), one('k3c')], 'y', [[0, 0], [7.98, 0], [8.08, 0.25], [8.35, 0]]);
  add(one('article'), 'o', [[0, 1], [8.15, 1], [8.65, 0.35], [10.3, 0.35], [10.8, 1]]);
  add(one('summary'), 'o', [[0, 0], [8.2, 0], [8.65, 1], [10.25, 1], [10.7, 0]]);
  add(one('summary'), 'x', [[0, 1.5], [8.2, 1.5], [8.75, 0], [10.25, 0], [10.7, 0.75], [10.75, 1.5, 'step']]);
  all('pt').forEach(function (li, i) {
    var t0 = 8.75 + i * 0.32;
    add(li, 'o', [[0, 0], [t0, 0], [t0 + 0.45, 1], [11.0, 0, 'step']]);
    add(li, 'y', [[0, 0.5], [t0, 0.5], [t0 + 0.5, 0], [11.0, 0.5, 'step']]);
  });

  // captions under the window (--a: 0 resting, 1 active)
  var capTracks = [];
  function cap(k, kf) { var el = one(k); if (el) { var tr = { el: el, prop: 'a', kf: kf }; tracks.push(tr); capTracks.push(tr); } }
  cap('beat1', [[0, 1], [4.45, 1], [4.85, 0], [11.35, 0], [11.8, 1]]);
  cap('beat2', [[0, 0], [4.45, 0], [4.85, 1], [7.3, 1], [7.7, 0]]);
  cap('beat3', [[0, 0], [7.3, 0], [7.7, 1], [10.95, 1], [11.35, 0]]);

  // ---------------- renderer ----------------
  var state = new Map();
  function render(t) {
    state.clear();
    for (var i = 0; i < tracks.length; i++) {
      var tr = tracks[i];
      var s = state.get(tr.el);
      if (!s) { s = {}; state.set(tr.el, s); }
      s[tr.prop] = value(tr.kf, t);
    }
    state.forEach(function (s, el) {
      if ('x' in s || 'y' in s || 's' in s) {
        var tf = 'translate3d(' + (s.x || 0).toFixed(3) + 'em,' + (s.y || 0).toFixed(3) + 'em,0)';
        if ('s' in s) tf += ' scale(' + s.s.toFixed(4) + ')';
        if (el.__tf !== tf) { el.style.transform = tf; el.__tf = tf; }
      }
      if ('o' in s) {
        var o = s.o.toFixed(3);
        if (el.__o !== o) { el.style.opacity = o; el.__o = o; }
      }
      if ('a' in s) {
        var a = s.a.toFixed(3);
        if (el.__a !== a) { el.style.setProperty('--a', a); el.__a = a; }
      }
    });
  }

  // ---------------- playback ----------------
  var reduce = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false };
  var elapsed = 0, last = 0, raf = 0, onScreen = true, held = false;
  function frame(now) {
    var dt = last ? Math.min(0.1, (now - last) / 1000) : 0;
    last = now; elapsed = (elapsed + dt) % T;
    render(elapsed);
    raf = requestAnimationFrame(frame);
  }
  function play() {
    if (raf || held || reduce.matches || !onScreen || document.hidden) return;
    last = 0; raf = requestAnimationFrame(frame);
  }
  function stop() { if (raf) cancelAnimationFrame(raf); raf = 0; }
  function sync() {
    if (reduce.matches) { stop(); fig.classList.add('is-still'); render(STILL); return; }
    fig.classList.remove('is-still');
    if (!onScreen || document.hidden || held) stop(); else play();
  }

  fig.classList.add('is-live');
  measureCaret();
  render(reduce.matches ? STILL : 0);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { measureCaret(); render(reduce.matches ? STILL : elapsed); });
  window.addEventListener('resize', function () { measureCaret(); });
  if ('IntersectionObserver' in window) {
    new IntersectionObserver(function (entries) { onScreen = entries[0].isIntersecting; sync(); }, { threshold: 0.05 }).observe(fig);
  }
  document.addEventListener('visibilitychange', sync);
  if (reduce.addEventListener) reduce.addEventListener('change', sync);
  sync();

  // hooks for automated checks (used by the screenshot script, harmless otherwise)
  window.__wrenHero = {
    T: T, STILL: STILL,
    seek: function (t) { held = true; stop(); elapsed = ((t % T) + T) % T; render(elapsed); },
    play: function () { held = false; sync(); },
    loopGap: function () {
      var worst = 0;
      var bad = [];
      tracks.forEach(function (tr) {
        var d = Math.abs(value(tr.kf, 0) - value(tr.kf, T - 1e-6));
        if (d > 1e-3) bad.push((tr.el.getAttribute('data-k') || tr.el.tagName) + '.' + tr.prop + ' ' + d.toFixed(3));
        worst = Math.max(worst, d);
      });
      return bad.length ? bad : worst;
    }
  };
})();
