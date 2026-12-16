(function () {
  if (window.__arcx) return;
  window.__arcx = true;
  var post = function (m) { try { window.chrome.webview.postMessage(m); } catch (e) {} };

  // Keyboard shortcuts: WebView2 swallows keys, so forward the browser-level ones to the app.
  window.addEventListener('keydown', function (e) {
    if (!(e.ctrlKey || e.metaKey) || e.altKey) return;
    var k = e.key.toLowerCase();
    if (k === 't' || k === 'w' || k === 'l' || k === 'd' || k === 'tab' || (k >= '1' && k <= '9')) {
      e.preventDefault();
      e.stopPropagation();
      post({ t: 'key', key: k, shift: e.shiftKey });
    }
  }, true);

  if (window !== window.top) return;   // password handling runs in the top page only

  function visible(el) { return !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); }
  function findPassword() {
    var all = document.querySelectorAll('input[type=password]');
    for (var i = 0; i < all.length; i++) if (visible(all[i])) return all[i];
    return null;
  }
  function findUser(pw) {
    var inputs = Array.prototype.slice.call(document.querySelectorAll('input'));
    for (var i = inputs.indexOf(pw) - 1; i >= 0; i--) {
      var t = (inputs[i].type || 'text').toLowerCase();
      if ((t === 'text' || t === 'email' || t === 'tel') && visible(inputs[i])) return inputs[i];
    }
    return null;
  }
  function setValue(el, v) {
    var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    setter.call(el, v);
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function capture() {
    var pw = findPassword();
    if (!pw || !pw.value) return;
    var u = findUser(pw);
    post({ t: 'save', user: u ? u.value : '', pass: pw.value });
  }

  document.addEventListener('submit', capture, true);
  document.addEventListener('click', function (e) {
    var b = e.target && e.target.closest && e.target.closest('button, input[type=submit], [role=button]');
    if (b) capture();
  }, true);
  document.addEventListener('keydown', function (e) { if (e.key === 'Enter') capture(); }, true);

  var asked = false;
  function ask() {
    if (asked) return;
    var pw = findPassword();
    if (pw && !pw.value) { asked = true; post({ t: 'need' }); }
  }
  new MutationObserver(function () { ask(); }).observe(document.documentElement, { childList: true, subtree: true });
  document.addEventListener('DOMContentLoaded', ask);
  setTimeout(ask, 800);

  window.chrome.webview.addEventListener('message', function (e) {
    var m = e.data;
    if (!m || m.t !== 'fill') return;
    var pw = findPassword();
    if (!pw || pw.value) return;
    var u = findUser(pw);
    if (u && m.user && !u.value) setValue(u, m.user);
    setValue(pw, m.pass);
  });
})();
