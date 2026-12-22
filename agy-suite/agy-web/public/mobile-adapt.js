(function () {
  'use strict';
  if (window.__AGY_MOBILE_ADAPT__) return;
  window.__AGY_MOBILE_ADAPT__ = true;

  var BP_LEFT_DRAWER = 960;
  var BP_RIGHT_DRAWER = 1024;
  var BP_PHONE = 680;

  function fireNativeHaptic(kind) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.agyHaptic) {
        window.webkit.messageHandlers.agyHaptic.postMessage(kind || 'light');
      }
    } catch (_) {}
  }

  // ---------- 1. 划词「引用 / 修改标注 / 旁路追问」桥接（供 iOS 原生菜单与触屏胶囊共用） ----------
  function findActiveComposer() {
    var candidates = document.querySelectorAll(
      '[data-lexical-editor="true"][contenteditable="true"], [contenteditable="true"][role="textbox"], textarea'
    );
    for (var i = candidates.length - 1; i >= 0; i--) {
      var el = candidates[i];
      if (el.closest('[data-testid="comment-box"]')) continue;
      var r = el.getBoundingClientRect();
      if (r.width > 40 && r.height > 16) return el;
    }
    return candidates[0] || null;
  }

  function insertTextIntoComposer(text) {
    var ed = findActiveComposer();
    if (!ed || !text) return false;
    try {
      ed.focus();
      var ok = document.execCommand && document.execCommand('insertText', false, text);
      if (!ok) {
        var ev = new InputEvent('beforeinput', {
          inputType: 'insertText',
          data: text,
          bubbles: true,
          cancelable: true
        });
        ed.dispatchEvent(ev);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  function clickFirstVisible(selectors) {
    for (var i = 0; i < selectors.length; i++) {
      var btn = document.querySelector(selectors[i]);
      if (btn && !btn.disabled) {
        btn.click();
        return true;
      }
    }
    return false;
  }

  // 记住最近一次有效非空选区文本（防止 iOS 点击菜单瞬间选区先折叠）
  var lastSelectedText = '';
  var lastSelectedAt = 0;
  document.addEventListener('selectionchange', function () {
    try {
      var sel = window.getSelection && window.getSelection();
      var t = sel ? String(sel.toString() || '').trim() : '';
      if (t) {
        lastSelectedText = t;
        lastSelectedAt = Date.now();
      }
    } catch (_) {}
  }, { passive: true });

  window.__agyTriggerSelectionAction = function (mode) {
    var sel = window.getSelection && window.getSelection();
    var currentText = sel ? String(sel.toString() || '').trim() : '';
    var text = currentText || (Date.now() - lastSelectedAt < 4000 ? lastSelectedText : '');

    if (mode === 'annotate') {
      // 1) 在交付件(Artifact)或代码查看器中：直接调起官方原生的行内修改批注框 (Comment on Selection)
      if (clickFirstVisible([
        '[data-testid="selection-comment-button"]',
        '[data-testid="html-selection-comment"]'
      ])) {
        fireNativeHaptic('light');
        setTimeout(function () {
          var cb = document.querySelector('[data-testid="comment-box"] textarea, [data-testid="comment-box"] [contenteditable="true"], [data-testid="comment-box"] input');
          if (cb) cb.focus();
        }, 80);
        return 'inline-comment';
      }
      // 2) 在对话正文中：调用官方原生 Quote 生成引用胶囊，并自动聚焦输入框加上修改前缀
      if (clickFirstVisible([
        '[data-testid="selection-quote-button"]',
        '[data-testid="selection-popup-quote-button"]',
        '[data-testid="pane-selection-add-to-chat"]',
        '[data-testid="html-selection-add-to-chat"]',
        '[data-testid="terminal-selection-popup-quote-button"]'
      ])) {
        fireNativeHaptic('light');
        setTimeout(function () {
          var ed = findActiveComposer();
          if (ed) ed.focus();
        }, 60);
        return 'quote-for-edit';
      }
      if (text) {
        var quotedEdit = text.split('\n').map(function (l) { return '> ' + l; }).join('\n') + '\n修改要求：';
        if (sel && sel.removeAllRanges) sel.removeAllRanges();
        insertTextIntoComposer(quotedEdit);
        fireNativeHaptic('light');
        return 'fallback-annotate';
      }
      return 'none';
    }

    if (mode === 'btw') {
      if (clickFirstVisible([
        '[data-testid="selection-btw-button"]',
        '[data-testid="terminal-selection-popup-side-question-button"]'
      ])) {
        fireNativeHaptic('light');
        return 'side-question';
      }
    }

    // 默认 mode === 'quote'
    if (clickFirstVisible([
      '[data-testid="selection-quote-button"]',
      '[data-testid="selection-popup-quote-button"]',
      '[data-testid="pane-selection-add-to-chat"]',
      '[data-testid="html-selection-add-to-chat"]',
      '[data-testid="terminal-selection-popup-quote-button"]'
    ])) {
      fireNativeHaptic('light');
      setTimeout(function () {
        var ed = findActiveComposer();
        if (ed) ed.focus();
      }, 60);
      return 'official-quote';
    }

    if (text) {
      var quoted = text.split('\n').map(function (l) { return '> ' + l; }).join('\n') + '\n\n';
      if (sel && sel.removeAllRanges) sel.removeAllRanges();
      insertTextIntoComposer(quoted);
      fireNativeHaptic('light');
      return 'fallback-quote';
    }
    return 'none';
  };

  // 修复 iOS WebKit 中 .agy-selection-pill 因 onPointerDownCapture(preventDefault) 吞掉手指点击的 Bug
  var pillTouchStart = null;
  document.addEventListener('touchstart', function (e) {
    if (!e.touches || e.touches.length !== 1) { pillTouchStart = null; return; }
    var btn = e.target && e.target.closest ? e.target.closest('.agy-selection-pill button') : null;
    if (btn) {
      pillTouchStart = { btn: btn, x: e.touches[0].clientX, y: e.touches[0].clientY };
    } else {
      pillTouchStart = null;
    }
  }, { capture: true, passive: true });

  document.addEventListener('touchend', function (e) {
    if (!pillTouchStart || !e.changedTouches || !e.changedTouches.length) return;
    var info = pillTouchStart;
    pillTouchStart = null;
    var dx = Math.abs(e.changedTouches[0].clientX - info.x);
    var dy = Math.abs(e.changedTouches[0].clientY - info.y);
    if (dx < 18 && dy < 18 && document.body.contains(info.btn)) {
      e.preventDefault();
      e.stopPropagation();
      fireNativeHaptic('light');
      info.btn.click();
    }
  }, { capture: true, passive: false });

  // ---------- 2. 抽屉遮罩与窄屏返回导航 ----------
  var backdrop = null;
  var auxBackdrop = null;
  function ensureBackdrop() {
    if (!backdrop || !document.body.contains(backdrop)) {
      backdrop = document.getElementById('agy-mobile-backdrop');
      if (!backdrop && document.body) {
        backdrop = document.createElement('div');
        backdrop.id = 'agy-mobile-backdrop';
        backdrop.setAttribute('aria-hidden', 'true');
        backdrop.addEventListener('click', function (e) {
          e.preventDefault();
          e.stopPropagation();
          if (isLeftSidebarOpen()) toggleLeftSidebar();
        });
        document.body.appendChild(backdrop);
      }
    }
    var auxSplit = document.querySelector('[data-testid="aux-pane-split"]');
    if (auxSplit && (!auxBackdrop || !auxSplit.contains(auxBackdrop))) {
      auxBackdrop = document.getElementById('agy-aux-backdrop');
      if (!auxBackdrop) {
        auxBackdrop = document.createElement('div');
        auxBackdrop.id = 'agy-aux-backdrop';
        auxBackdrop.setAttribute('aria-hidden', 'true');
        auxBackdrop.addEventListener('click', function (e) {
          e.preventDefault();
          e.stopPropagation();
          if (isRightAuxOpen()) toggleRightAux();
        });
      }
      auxSplit.appendChild(auxBackdrop);
    }
    return backdrop;
  }

  function isLeftSidebarOpen() {
    var sbWrap = document.querySelector('[data-testid="sidebar-split"] > div:first-child');
    if (!sbWrap) return false;
    var st = sbWrap.getAttribute('style') || '';
    return st.indexOf('width: 0px') === -1;
  }

  function isRightAuxOpen() {
    var auxWrap = document.querySelector('[data-testid="aux-pane-split"] > div:nth-child(3)');
    if (!auxWrap) return false;
    var st = auxWrap.getAttribute('style') || '';
    return st.indexOf('width: 0px') === -1;
  }

  function toggleLeftSidebar() {
    var btn = document.querySelector('[data-testid="sidebar-toggle"]');
    if (btn) {
      btn.click();
      return true;
    }
    return false;
  }

  function toggleRightAux() {
    var btn = document.querySelector('[data-testid="toggle-aux-sidebar"]');
    if (btn) {
      btn.click();
      return true;
    }
    var closeBtn = document.querySelector('[data-testid="aux-pane-split"] > div:nth-child(3) button[aria-label*="Close"], [data-testid="aux-pane-split"] > div:nth-child(3) button[aria-label*="关闭"]');
    if (closeBtn) {
      closeBtn.click();
      return true;
    }
    return false;
  }

  function triggerMobileBackIfAvailable() {
    // 窄屏单栏模式下（如 /c/<id> 会话内页或设置子页），点击顶栏左上角 arrow_back 返回按钮
    var syms = document.querySelectorAll('[data-symbol-name="arrow_back"]');
    for (var i = 0; i < syms.length; i++) {
      var btn = syms[i].closest('button, a');
      if (!btn || btn.disabled) continue;
      var tid = btn.getAttribute('data-testid') || '';
      if (tid === 'builtin-browser-back' || tid === 'url-security-back') continue;
      var rect = btn.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0 && rect.top < 140 && rect.left < 120) {
        fireNativeHaptic('light');
        btn.click();
        return true;
      }
    }
    if (location.pathname && location.pathname !== '/' && history.length > 1) {
      fireNativeHaptic('light');
      history.back();
      return true;
    }
    return false;
  }

  function syncBackdropState() {
    ensureBackdrop();
    var w = window.innerWidth;
    var leftDrawerActive = w <= BP_LEFT_DRAWER && isLeftSidebarOpen();
    var rightDrawerActive = w <= BP_RIGHT_DRAWER && isRightAuxOpen();
    if (backdrop) backdrop.classList.toggle('is-visible', leftDrawerActive);
    if (auxBackdrop) auxBackdrop.classList.toggle('is-visible', rightDrawerActive && !leftDrawerActive);
  }

  var didInitialPhoneCollapse = false;
  function maybeCollapseInitialPhoneSidebar() {
    if (didInitialPhoneCollapse) return;
    var sbWrap = document.querySelector('[data-testid="sidebar-split"] > div:first-child');
    if (!sbWrap) return;
    didInitialPhoneCollapse = true;
    if (window.innerWidth <= BP_PHONE && isLeftSidebarOpen()) {
      toggleLeftSidebar();
    }
  }

  document.addEventListener('click', function (e) {
    if (window.innerWidth > BP_LEFT_DRAWER || !isLeftSidebarOpen()) return;
    var target = e.target;
    if (!target || !target.closest) return;
    var inSidebar = target.closest('[aria-label="Sidebar"]');
    if (!inSidebar) return;

    var btn = target.closest('button');
    if (btn) {
      var aria = (btn.getAttribute('aria-label') || '').toLowerCase();
      var tid = (btn.getAttribute('data-testid') || '').toLowerCase();
      var btnTxt = (btn.textContent || '').trim();
      if (
        aria.indexOf('more') >= 0 || aria.indexOf('更多') >= 0 ||
        aria.indexOf('option') >= 0 || aria.indexOf('选项') >= 0 ||
        aria.indexOf('pin') >= 0 || aria.indexOf('置顶') >= 0 || aria.indexOf('固定') >= 0 ||
        aria.indexOf('archive') >= 0 || aria.indexOf('归档') >= 0 ||
        aria.indexOf('create new project') >= 0 || aria.indexOf('创建') >= 0 || aria.indexOf('新建项目') >= 0 ||
        aria.indexOf('display') >= 0 || aria.indexOf('显示') >= 0 ||
        aria.indexOf('filter') >= 0 || aria.indexOf('筛选') >= 0 ||
        aria.indexOf('expand') >= 0 || aria.indexOf('展开') >= 0 ||
        aria.indexOf('collapse') >= 0 || aria.indexOf('折叠') >= 0 || aria.indexOf('收起') >= 0
      ) {
        return;
      }
      if (tid === 'automations-button' || btnTxt === 'Settings' || btnTxt === '设置' || btnTxt === 'Customizations' || btnTxt === '自定义' || btnTxt === '个性化定制') {
        setTimeout(function () { if (isLeftSidebarOpen()) toggleLeftSidebar(); }, 90);
        return;
      }
    }

    var link = target.closest('a');
    if (link) {
      setTimeout(function () { if (isLeftSidebarOpen()) toggleLeftSidebar(); }, 90);
      return;
    }

    var navList = target.closest('.overflow-y-auto');
    if (navList && !btn) {
      setTimeout(function () { if (isLeftSidebarOpen()) toggleLeftSidebar(); }, 110);
    }
  }, true);

  var lastHref = location.href;
  setInterval(function () {
    if (location.href !== lastHref) {
      lastHref = location.href;
      if (window.innerWidth <= BP_LEFT_DRAWER && isLeftSidebarOpen()) {
        toggleLeftSidebar();
      }
    }
    maybeCollapseInitialPhoneSidebar();
    syncBackdropState();
  }, 220);

  var observer = new MutationObserver(function () {
    maybeCollapseInitialPhoneSidebar();
    syncBackdropState();
  });

  function startObserver() {
    if (!document.body) {
      requestAnimationFrame(startObserver);
      return;
    }
    ensureBackdrop();
    observer.observe(document.body, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ['style', 'data-sidebar-closed']
    });
    syncBackdropState();
  }

  // ---------- 3. iPhone / iPad 边缘手势（左边缘右滑返回会话列表 / 开关左右抽屉） ----------
  var touchStartX = 0;
  var touchStartY = 0;
  var touchTracking = false;

  document.addEventListener('touchstart', function (e) {
    if (!e.touches || e.touches.length !== 1) return;
    touchStartX = e.touches[0].clientX;
    touchStartY = e.touches[0].clientY;
    touchTracking = true;
  }, { passive: true });

  document.addEventListener('touchend', function (e) {
    if (!touchTracking || !e.changedTouches || !e.changedTouches.length) return;
    touchTracking = false;
    var w = window.innerWidth;
    if (w > BP_RIGHT_DRAWER) return;

    var sel = window.getSelection && window.getSelection();
    if (sel && !sel.isCollapsed) return;

    var dx = e.changedTouches[0].clientX - touchStartX;
    var dy = e.changedTouches[0].clientY - touchStartY;
    if (Math.abs(dy) > 48 || Math.abs(dx) < 54) return;

    // 右侧辅助面板（交付件 / 代码变更）展开时，右滑优先关闭它
    if (dx > 54 && w <= BP_RIGHT_DRAWER && isRightAuxOpen()) {
      fireNativeHaptic('light');
      toggleRightAux();
      return;
    }

    // 左侧边缘（<= 30px）右滑：优先打开左侧抽屉；若处于单栏会话内页（/c/<id>）则直接触发返回！
    if (dx > 54 && touchStartX <= 30 && w <= BP_LEFT_DRAWER && !isLeftSidebarOpen()) {
      if (!toggleLeftSidebar()) {
        triggerMobileBackIfAvailable();
      } else {
        fireNativeHaptic('light');
      }
      return;
    }

    // 左侧抽屉打开时左滑收起
    if (dx < -54 && w <= BP_LEFT_DRAWER && isLeftSidebarOpen()) {
      fireNativeHaptic('light');
      toggleLeftSidebar();
    }
  }, { passive: true });

  window.addEventListener('resize', syncBackdropState, { passive: true });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startObserver);
  } else {
    startObserver();
  }
})();
