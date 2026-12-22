// All behavior lives here, loaded from our own origin, so the
// Content Security Policy can forbid inline and third-party scripts.
(function () {
  'use strict';

  var root = document.documentElement;

  // Theme: dark by default, light if the visitor picks it (remembered on this device).
  var saved = null;
  try { saved = localStorage.getItem('theme'); } catch (e) { /* storage blocked */ }
  if (saved === 'light') root.dataset.theme = 'light';

  function applyThemeUi() {
    var light = root.dataset.theme === 'light';
    var btn = document.getElementById('theme-toggle');
    if (btn) {
      btn.textContent = light ? '\u263E' : '\u2600';
      btn.setAttribute('aria-label', light ? 'Switch to dark theme' : 'Switch to light theme');
    }
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', light ? '#f4f7fb' : '#070b12');
  }

  document.addEventListener('DOMContentLoaded', function () {
    applyThemeUi();
    var toggle = document.getElementById('theme-toggle');
    if (toggle) {
      toggle.addEventListener('click', function () {
        if (root.dataset.theme === 'light') delete root.dataset.theme;
        else root.dataset.theme = 'light';
        try { localStorage.setItem('theme', root.dataset.theme || 'dark'); } catch (e) { /* ignore */ }
        applyThemeUi();
      });
    }

    // Phone menu
    var nav = document.querySelector('.nav');
    var menu = document.getElementById('menu-toggle');
    if (nav && menu) {
      var setOpen = function (open) {
        nav.classList.toggle('open', open);
        menu.setAttribute('aria-expanded', String(open));
        menu.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
        menu.textContent = open ? '\u2715' : '\u2630';
      };
      menu.addEventListener('click', function () { setOpen(!nav.classList.contains('open')); });
      nav.querySelectorAll('#nav-links a').forEach(function (a) {
        a.addEventListener('click', function () { setOpen(false); });
      });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape') setOpen(false); });
    }

    var year = document.getElementById('year');
    if (year) year.textContent = String(new Date().getFullYear());

    loadProjects();
    countVisit();
  });

  // Build elements with textContent only, never innerHTML, so nothing in the
  // data file can inject markup.
  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text) n.textContent = text;
    return n;
  }

  function safeLink(url) {
    try {
      var u = new URL(url, window.location.origin);
      return u.protocol === 'https:' ? u.href : null;
    } catch (e) {
      return null;
    }
  }

  function loadProjects() {
    var list = document.getElementById('project-list');
    var hobbies = document.getElementById('hobby-list');
    if (!list) return;

    fetch('/assets/data/projects.json', { credentials: 'same-origin' })
      .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
      .then(function (data) {
        (data.projects || []).filter(function (p) { return !p.draft; }).forEach(function (p) {
          var card = el('article', 'card');
          card.appendChild(el('h3', null, p.title));
          card.appendChild(el('p', null, p.summary));
          var tags = el('ul', 'tags small');
          (p.tags || []).forEach(function (t) { tags.appendChild(el('li', null, t)); });
          card.appendChild(tags);
          var href = p.link ? safeLink(p.link) : null;
          if (href) {
            var a = el('a', 'more', 'View the code');
            a.href = href;
            a.rel = 'noopener';
            a.target = '_blank';
            card.appendChild(a);
          }
          list.appendChild(card);
        });

        var shown = (data.hobbies || []).filter(function (h) { return !h.draft; });
        if (hobbies) {
          if (shown.length === 0) {
            var section = document.getElementById('hobbies');
            if (section) section.hidden = true;
          }
          shown.forEach(function (h) { hobbies.appendChild(el('li', null, h.name)); });
        }
      })
      .catch(function () {
        list.appendChild(el('p', 'sub', 'Projects could not be loaded right now.'));
      });
  }

  // One count per browser session, so reloads don't inflate it.
  function countVisit() {
    var out = document.getElementById('visits');
    if (!out) return;
    var counted = null;
    try { counted = sessionStorage.getItem('visits'); } catch (e) { /* ignore */ }
    if (counted) { out.textContent = counted; return; }

    fetch('/api/visits', { method: 'POST', credentials: 'same-origin' })
      .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
      .then(function (d) {
        var n = Number(d.visits);
        if (!Number.isFinite(n)) throw new Error('bad count');
        var text = n.toLocaleString();
        out.textContent = text;
        try { sessionStorage.setItem('visits', text); } catch (e) { /* ignore */ }
      })
      .catch(function () { out.textContent = 'unavailable'; });
  }
})();
