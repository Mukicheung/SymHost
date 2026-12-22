(function () {
  'use strict';
  if (window.__AGY_THEME__) return;

  var STORAGE_KEY = 'agy_theme_override';
  var PRESETS = [
    { id: 'default-light', label: '原装极简浅色', shortLabel: '浅色', dark: false, themeColor: '#f5f5f7' },
    { id: 'obsidian-dark', label: '曜石深色算力版', shortLabel: '曜石', dark: true, themeColor: '#0b0f17' },
    { id: 'warm-studio', label: '暖砂创作者版', shortLabel: '暖砂', dark: false, themeColor: '#eae0ce' }
  ];

  function isValidTheme(id) {
    for (var i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id === id) return true;
    }
    return false;
  }

  function getPresetMeta(id) {
    for (var i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id === id) return PRESETS[i];
    }
    return PRESETS[0];
  }

  var serverDefault = isValidTheme(window.__AGY_DEFAULT_THEME__) ? window.__AGY_DEFAULT_THEME__ : 'default-light';
  var hadCustomDarkTouched = false;

  function resolveInitialTheme() {
    try {
      var params = new URLSearchParams(window.location.search || '');
      var q = (params.get('theme') || '').trim();
      if (q === 'reset' || q === 'default') {
        try { localStorage.removeItem(STORAGE_KEY); } catch (_) {}
        return serverDefault;
      }
      if (isValidTheme(q)) {
        if (params.get('persist') !== '0') {
          try { localStorage.setItem(STORAGE_KEY, q); } catch (_) {}
        }
        return q;
      }
    } catch (_) {}

    try {
      var saved = localStorage.getItem(STORAGE_KEY);
      if (isValidTheme(saved)) return saved;
    } catch (_) {}

    return serverDefault;
  }

  var currentTheme = resolveInitialTheme();

  function ensureLinkElement() {
    var link = document.getElementById('agy-theme-css');
    if (!link && document.head) {
      link = document.createElement('link');
      link.id = 'agy-theme-css';
      link.rel = 'stylesheet';
      document.head.appendChild(link);
    }
    return link;
  }

  function updateThemeColorMeta(color) {
    if (!document.head) return;
    var meta = document.querySelector('meta[name="theme-color"]');
    if (!meta) {
      meta = document.createElement('meta');
      meta.name = 'theme-color';
      document.head.appendChild(meta);
    }
    meta.setAttribute('content', color);
  }

  var pillEl = null;
  var menuEl = null;
  var menuOpen = false;

  function syncDomAttributes(themeId) {
    var meta = getPresetMeta(themeId);
    var root = document.documentElement;
    if (root) {
      root.setAttribute('data-agy-preset', meta.id);
      if (meta.dark) {
        root.classList.add('dark');
        hadCustomDarkTouched = true;
      } else if (hadCustomDarkTouched || meta.id === 'warm-studio') {
        root.classList.remove('dark');
      }
    }
    if (document.body) {
      document.body.setAttribute('data-agy-preset', meta.id);
      if (meta.dark) {
        document.body.classList.add('dark');
      } else if (hadCustomDarkTouched || meta.id === 'warm-studio') {
        document.body.classList.remove('dark');
      }
    }
    updateThemeColorMeta(meta.themeColor);
    updatePillAndMenu(meta);
    try {
      window.dispatchEvent(new CustomEvent('agy-theme-change', { detail: { theme: meta.id, meta: meta } }));
    } catch (_) {}
  }

  var toastEl = null;
  var toastTimer = null;
  function showThemeToast(text) {
    if (!document.body) return;
    if (!toastEl || !document.body.contains(toastEl)) {
      toastEl = document.createElement('div');
      toastEl.id = 'agy-theme-toast';
      toastEl.setAttribute('role', 'status');
      toastEl.setAttribute('aria-live', 'polite');
      toastEl.setAttribute('data-ag-zh-skip', '1');
      toastEl.style.cssText = [
        'position:fixed',
        'right:16px',
        'bottom:calc(46px + env(safe-area-inset-bottom, 0px))',
        'z-index:9999',
        'padding:7px 14px',
        'border-radius:980px',
        'font-family:"Source Han Sans SC","思源黑体",-apple-system,BlinkMacSystemFont,sans-serif',
        'font-size:12.5px',
        'font-weight:500',
        'background:rgba(24,26,32,0.92)',
        'color:#f5f7fa',
        'border:1px solid rgba(255,255,255,0.16)',
        'box-shadow:0 8px 24px rgba(0,0,0,0.28)',
        'backdrop-filter:blur(16px)',
        '-webkit-backdrop-filter:blur(16px)',
        'pointer-events:none',
        'opacity:0',
        'transition:opacity 0.18s ease'
      ].join(';');
      document.body.appendChild(toastEl);
    }
    toastEl.textContent = text;
    toastEl.style.opacity = '1';
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      if (toastEl) toastEl.style.opacity = '0';
    }, 1500);
  }

  function updatePillAndMenu(meta) {
    if (pillEl) {
      pillEl.textContent = '主题 · ' + meta.shortLabel;
      pillEl.title = '当前：' + meta.label + '（点击展开菜单，Alt+Shift+T 快速切换）';
    }
    if (menuEl) {
      var items = menuEl.querySelectorAll('[data-theme-opt]');
      for (var i = 0; i < items.length; i++) {
        var id = items[i].getAttribute('data-theme-opt');
        var active = id === meta.id;
        items[i].classList.toggle('is-active', active);
        var mark = items[i].querySelector('.agy-tm-mark');
        if (mark) mark.textContent = active ? '当前' : '';
      }
    }
  }

  function setMenuOpen(flag) {
    menuOpen = Boolean(flag);
    if (menuEl) {
      menuEl.classList.toggle('is-open', menuOpen);
    }
    if (pillEl) {
      pillEl.setAttribute('aria-expanded', menuOpen ? 'true' : 'false');
    }
  }

  function doWanLogout() {
    setMenuOpen(false);
    fetch('/api/__agy_logout', { method: 'POST' })
      .then(function () { location.replace('/__agy_login'); })
      .catch(function () { location.replace('/__agy_login'); });
  }

  function mountThemeControls() {
    if (!document.body || document.getElementById('agy-theme-switcher')) return;
    if (window.location.search.indexOf('nothemepill=1') !== -1) return;

    var st = document.createElement('style');
    st.id = 'agy-theme-switcher-style';
    st.textContent = [
      '#agy-theme-switcher{position:fixed;right:12px;bottom:calc(10px + env(safe-area-inset-bottom,0px));z-index:90;',
      'height:26px;padding:0 11px;border-radius:980px;border:1px solid rgba(128,128,128,0.26);',
      'background:var(--card,rgba(255,255,255,0.86));color:var(--foreground,var(--text,#1d1d1f));',
      'font-family:"Source Han Sans SC","思源黑体",-apple-system,BlinkMacSystemFont,sans-serif;font-size:11.5px;font-weight:500;',
      'line-height:24px;cursor:pointer;opacity:0.68;box-shadow:0 2px 10px rgba(0,0,0,0.1);',
      'backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px);',
      'transition:opacity 0.18s ease,transform 0.14s ease;user-select:none;-webkit-tap-highlight-color:transparent;}',
      '#agy-theme-switcher:hover,#agy-theme-switcher[aria-expanded="true"]{opacity:1;}',
      '#agy-theme-switcher:active{transform:scale(0.96);}',
      '#agy-theme-menu{position:fixed;right:12px;bottom:calc(42px + env(safe-area-inset-bottom,0px));z-index:91;',
      'min-width:196px;padding:6px;border-radius:14px;border:1px solid rgba(128,128,128,0.22);',
      'background:var(--card,#ffffff);color:var(--foreground,var(--text,#1d1d1f));',
      'box-shadow:0 14px 36px rgba(0,0,0,0.22);backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px);',
      'font-family:"Source Han Sans SC","思源黑体",-apple-system,BlinkMacSystemFont,sans-serif;',
      'opacity:0;transform:translateY(6px) scale(0.97);pointer-events:none;',
      'transition:opacity 0.16s ease,transform 0.16s ease;}',
      '#agy-theme-menu.is-open{opacity:1;transform:translateY(0) scale(1);pointer-events:auto;}',
      '.agy-tm-head{padding:5px 10px 4px;font-size:11px;font-weight:500;opacity:0.58;}',
      '.agy-tm-btn{width:100%;display:flex;align-items:center;justify-content:space-between;gap:10px;',
      'padding:8px 10px;border:none;border-radius:9px;background:transparent;color:inherit;',
      'font-size:13px;font-weight:400;text-align:left;cursor:pointer;}',
      '.agy-tm-btn:hover{background:rgba(128,128,128,0.12);}',
      '.agy-tm-btn.is-active{font-weight:600;background:rgba(128,128,128,0.14);}',
      '.agy-tm-mark{font-size:11px;opacity:0.68;}',
      '.agy-tm-sep{height:1px;margin:5px 6px;background:rgba(128,128,128,0.18);}',
      '.agy-tm-logout{color:var(--error,var(--danger,#d70015));}',
      '@media (max-width:720px){',
      '  #agy-theme-switcher{top:calc(7px + env(safe-area-inset-top,0px));bottom:auto;right:84px;height:26px;padding:0 9px;font-size:11px;opacity:0.86;}',
      '  body[data-agy-standalone-page="1"] #agy-theme-switcher{right:12px;top:calc(10px + env(safe-area-inset-top,0px));}',
      '  #agy-theme-menu{top:calc(38px + env(safe-area-inset-top,0px));bottom:auto;right:12px;min-width:204px;}',
      '}'
    ].join('');
    if (document.head) document.head.appendChild(st);

    pillEl = document.createElement('button');
    pillEl.id = 'agy-theme-switcher';
    pillEl.type = 'button';
    pillEl.setAttribute('aria-haspopup', 'menu');
    pillEl.setAttribute('aria-expanded', 'false');
    pillEl.setAttribute('data-ag-zh-skip', '1');

    menuEl = document.createElement('div');
    menuEl.id = 'agy-theme-menu';
    menuEl.setAttribute('role', 'menu');
    menuEl.setAttribute('data-ag-zh-skip', '1');

    var html = '<div class="agy-tm-head">界面主题预设</div>';
    for (var i = 0; i < PRESETS.length; i++) {
      var p = PRESETS[i];
      html += '<button type="button" class="agy-tm-btn" role="menuitemradio" data-theme-opt="' + p.id + '">'
        + '<span>' + p.label + '</span><span class="agy-tm-mark"></span></button>';
    }
    if (window.__AGY_WAN_AUTHED__ === true) {
      html += '<div class="agy-tm-sep"></div>'
        + '<button type="button" class="agy-tm-btn agy-tm-logout" role="menuitem" data-agy-action="logout">'
        + '<span>退出登录</span><span class="agy-tm-mark">安全注销</span></button>';
    }
    menuEl.innerHTML = html;

    pillEl.addEventListener('click', function (e) {
      e.preventDefault();
      e.stopPropagation();
      setMenuOpen(!menuOpen);
    });

    menuEl.addEventListener('click', function (e) {
      var optBtn = e.target && e.target.closest ? e.target.closest('[data-theme-opt]') : null;
      if (optBtn) {
        e.preventDefault();
        e.stopPropagation();
        var nextId = optBtn.getAttribute('data-theme-opt');
        setMenuOpen(false);
        applyTheme(nextId, true, true);
        return;
      }
      var actBtn = e.target && e.target.closest ? e.target.closest('[data-agy-action="logout"]') : null;
      if (actBtn) {
        e.preventDefault();
        e.stopPropagation();
        doWanLogout();
      }
    });

    document.addEventListener('click', function (e) {
      if (!menuOpen) return;
      if (menuEl.contains(e.target) || pillEl.contains(e.target)) return;
      setMenuOpen(false);
    });

    document.body.appendChild(pillEl);
    document.body.appendChild(menuEl);
    updatePillAndMenu(getPresetMeta(currentTheme));
  }

  function applyTheme(themeId, persist, notify) {
    if (!isValidTheme(themeId)) return currentTheme;
    hadCustomDarkTouched = true;
    currentTheme = themeId;
    var link = ensureLinkElement();
    if (link) {
      var targetHref = '/themes/' + themeId + '.css';
      if (link.getAttribute('href') !== targetHref) {
        link.setAttribute('href', targetHref);
      }
    }
    if (persist) {
      try { localStorage.setItem(STORAGE_KEY, themeId); } catch (_) {}
    }
    syncDomAttributes(themeId);
    if (notify) {
      showThemeToast('主题：' + getPresetMeta(themeId).label);
    }
    return currentTheme;
  }

  function cycleTheme(notify) {
    var idx = 0;
    for (var i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id === currentTheme) {
        idx = i;
        break;
      }
    }
    var next = PRESETS[(idx + 1) % PRESETS.length];
    return applyTheme(next.id, true, notify !== false);
  }

  var initLink = ensureLinkElement();
  if (initLink && currentTheme !== serverDefault) {
    initLink.setAttribute('href', '/themes/' + currentTheme + '.css');
  }
  if (currentTheme === 'obsidian-dark') {
    hadCustomDarkTouched = true;
  }
  syncDomAttributes(currentTheme);

  document.addEventListener('keydown', function (e) {
    if (e.altKey && e.shiftKey && (e.code === 'KeyT' || e.key === 'T' || e.key === 't')) {
      e.preventDefault();
      setMenuOpen(false);
      cycleTheme(true);
    } else if (e.key === 'Escape' && menuOpen) {
      setMenuOpen(false);
    }
  });

  function registerPwaServiceWorker() {
    try {
      if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost' || location.hostname === '127.0.0.1')) {
        navigator.serviceWorker.register('/sw.js').catch(function () {});
      }
    } catch (_) {}
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () {
      syncDomAttributes(currentTheme);
      mountThemeControls();
      registerPwaServiceWorker();
    });
  } else {
    mountThemeControls();
    registerPwaServiceWorker();
  }

  window.__AGY_THEME__ = {
    get: function () { return currentTheme; },
    list: function () { return PRESETS.slice(); },
    set: function (id, persist) { return applyTheme(id, persist !== false, true); },
    cycle: function () { return cycleTheme(true); },
    logout: doWanLogout,
    reset: function () {
      try { localStorage.removeItem(STORAGE_KEY); } catch (_) {}
      return applyTheme(serverDefault, false, true);
    }
  };
})();
