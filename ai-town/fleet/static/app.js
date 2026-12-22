'use strict';
(function () {
  const $ = (id) => document.getElementById(id);
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let data = null;
  let cur = 0;
  let slides = [];        // [{el, prod, fans:[img], canvas, motion}]
  let statEls = [];
  let drag = null;

  function setText(el, text) { if (el && el.textContent !== text) el.textContent = text; }

  // ---------- slides ----------
  function build(ms) {
    const track = $('track');
    ms.forEach((m, i) => {
      const slide = document.createElement('div');
      slide.className = 'slide';
      slide.dataset.i = i;
      const prod = document.createElement('div');
      prod.className = 'prod';
      const img = document.createElement('img');
      img.className = 'base';
      img.src = '/' + m.image;
      img.alt = m.name;
      img.draggable = false;
      img.addEventListener('load', () => layout(0));
      prod.append(img);
      const fans = (m.fans || []).map((f) => {
        const fi = document.createElement('img');
        fi.className = 'fan';
        fi.src = '/' + f.src;
        fi.alt = '';
        fi.draggable = false;
        fi.style.left = f.left + '%';
        fi.style.top = f.top + '%';
        fi.style.width = f.width + '%';
        prod.append(fi);
        return fi;
      });
      let canvas = null;
      if (m.exhaust) {
        canvas = document.createElement('canvas');
        canvas.className = 'exhaust';
        canvas.setAttribute('aria-hidden', 'true');
        prod.prepend(canvas);
      }
      slide.append(prod);
      slide.addEventListener('click', () => { if (!drag || !drag.moved) go(i); });
      track.append(slide);
      slides.push({ el: slide, prod, fans, canvas,
        motion: { target: 0.08, speed: 0.08, angle: Math.random() * 360, heat: 0, heatTarget: 0, parts: [], spawn: 0 } });
    });

    const dots = $('dots');
    ms.forEach((m, i) => {
      const d = document.createElement('button');
      d.className = 'dot';
      d.setAttribute('aria-label', m.name);
      d.addEventListener('click', () => go(i));
      dots.append(d);
    });

    const stats = $('stats');
    for (let k = 0; k < 4; k++) {
      const s = document.createElement('div');
      s.className = 'stat';
      s.innerHTML = '<p class="stat-label"></p><p class="stat-num"><span class="v"></span><span class="unit"></span></p>' +
        '<p class="stat-note"></p><div class="meter" hidden><span></span></div>';
      stats.append(s);
      statEls.push(s);
    }
  }

  function layout(dx) {
    const W = $('stage').clientWidth;
    const spacing = Math.min(W * 0.4, 600);
    slides.forEach((s, i) => {
      const off = i - cur;
      const a = Math.abs(off);
      const scale = a === 0 ? 1 : 0.56;
      const x = off * spacing + (dx || 0);
      const t = 'translateX(calc(-50% + ' + x.toFixed(1) + 'px)) scale(' + scale + ')';
      if (s.el.style.transform !== t) s.el.style.transform = t;
      const o = String(a === 0 ? 1 : a === 1 ? 0.45 : 0);
      if (s.el.style.opacity !== o) s.el.style.opacity = o;
      s.el.classList.toggle('is-side', a === 1);
      s.el.setAttribute('aria-hidden', String(a !== 0));
      s.el.style.zIndex = String(10 - a);
    });
    $('prev').disabled = cur === 0;
    $('next').disabled = cur === slides.length - 1;
  }

  function go(i, fromOverview) {
    i = Math.max(0, Math.min(slides.length - 1, i));
    if (i === cur) { layout(0); if (fromOverview) history.replaceState(null, '', '#' + data.machines[cur].id); return; }
    cur = i;
    try { localStorage.setItem('fleet-cur', data.machines[cur].id); } catch (e) { /* private mode */ }
    history.replaceState(null, '', '#' + data.machines[cur].id);
    layout(0);
    renderText(true);
  }

  // ---------- text + numbers for the current machine ----------
  let swapping = 0;   // >0 while the header/numbers are mid fade; polls must not write into them then

  function rise(nodes) {     // first page load only
    nodes.forEach((n, k) => {
      n.style.animationDelay = (k * 70) + 'ms';
      n.classList.add('rise');
      setTimeout(() => { n.classList.remove('rise'); n.style.animationDelay = ''; }, 900 + k * 70 + 100);
    });
  }

  function swapNodes() { return [$('eyebrow'), $('title'), $('now'), $('stats')]; }

  // machine changed: fade the old text out, swap while invisible, rise the new text in
  function swap() {
    const token = ++swapping;
    const nodes = swapNodes();
    nodes.forEach((n) => { n.classList.add('swap'); n.classList.remove('is-in'); n.classList.add('is-out'); });
    setTimeout(() => {
      if (token !== swapping) return;
      writeHeader(); writeStats();
      nodes.forEach((n, k) => {
        n.classList.remove('is-out');
        n.style.animationDelay = (k * 50) + 'ms';
        n.classList.add('is-in');
      });
      setTimeout(() => {
        if (token !== swapping) return;
        nodes.forEach((n) => { n.classList.remove('is-in', 'swap'); n.style.animationDelay = ''; });
        swapping = 0;
        writeHeader(); writeStats();
      }, 760);
    }, 190);
  }

  function writeHeader() {
    const m = data.machines[cur];
    setText($('eyebrow'), m.role + ' · ' + m.spec);
    setText($('title'), m.name);
    setText($('now'), m.assignment);
    $('now').classList.toggle('is-off', !m.online);
  }

  function writeStats() {
    const m = data.machines[cur];
    statEls.forEach((el, k) => {
      const st = m.stats[k];
      el.hidden = !st;
      if (!st) return;
      setText(el.querySelector('.stat-label'), st.label);
      setText(el.querySelector('.v'), String(st.value));
      setText(el.querySelector('.unit'), st.unit ? (st.unit.startsWith('/') ? ' ' : '') + st.unit : '');
      setText(el.querySelector('.stat-note'), st.note || '');
      const meter = el.querySelector('.meter');
      const want = st.meter === null || st.meter === undefined;
      if (meter.hidden !== want) meter.hidden = want;
      if (!want) {
        const w = Math.min(100, st.meter) + '%';
        const bar = meter.querySelector('span');
        if (bar.style.width !== w) bar.style.width = w;
      }
    });
  }

  function writeMeta(m) {
    const sig = JSON.stringify([m.services, m.online]);
    const meta = $('meta');
    if (meta.dataset.sig === sig) return;
    meta.dataset.sig = sig;
    meta.textContent = '';
    (m.services || []).forEach((s, k) => {
      if (k) meta.append(' · ');
      const sp = document.createElement('span');
      const idle = !s.up && s.needed === false;
      sp.textContent = s.name + (s.up ? '' : idle ? ' 未开' : ' 离线');
      if (!s.up && !idle) sp.className = 'down';
      meta.append(sp);
    });
  }

  // ---------- 3090 mode switcher, inline ----------
  let segSig = '';
  let pendingForce = null;
  let toastTimer = 0;

  function writeControl(m) {
    const c = m.control;
    $('seg').hidden = !c;
    $('lockrow').hidden = !c;
    if (!c) return;
    const sig = c.modes.map((x) => x.id + ':' + x.name).join('|');
    const seg = $('seg');
    if (sig !== segSig) {
      segSig = sig;
      seg.querySelectorAll('.seg-btn').forEach((b) => b.remove());
      c.modes.forEach((x) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'seg-btn';
        b.dataset.id = x.id;
        b.setAttribute('role', 'radio');
        b.textContent = x.name;
        b.title = x.desc || '';
        b.addEventListener('click', () => {
          const cc = data.machines[cur].control;
          if (!cc || cc.target || x.id === cc.mode) return;
          switchMode(x.id, false);
        });
        seg.append(b);
      });
    }
    const switching = !!c.target;
    let on = null;
    seg.querySelectorAll('.seg-btn').forEach((b) => {
      const id = b.dataset.id;
      b.classList.toggle('is-current', id === c.mode && !switching);
      b.classList.toggle('is-target', id === c.target);
      const checked = id === (c.target || c.mode);
      if (checked) on = b;
      if (b.getAttribute('aria-checked') !== String(checked)) b.setAttribute('aria-checked', String(checked));
      b.disabled = switching;
    });
    const pill = $('seg-pill');
    if (on) {
      const st = { left: on.offsetLeft + 'px', top: on.offsetTop + 'px', width: on.offsetWidth + 'px', height: on.offsetHeight + 'px' };
      Object.keys(st).forEach((k) => { if (pill.style[k] !== st[k]) pill.style[k] = st[k]; });
      pill.classList.add('is-on');
    }
    const v = String(c.locked);
    if ($('lock').getAttribute('aria-checked') !== v) $('lock').setAttribute('aria-checked', v);
  }

  function toast(text) {
    const t = $('toast');
    t.textContent = text;
    t.hidden = false;
    requestAnimationFrame(() => t.classList.add('is-on'));
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { t.classList.remove('is-on'); setTimeout(() => { t.hidden = true; }, 450); }, 3200);
  }

  async function post(path, body) {
    const r = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
    let j = {};
    try { j = await r.json(); } catch (e) { /* empty */ }
    return { code: r.status, data: j };
  }

  async function switchMode(id, force) {
    const c = data.machines[cur].control;
    const name = (c.modes.find((x) => x.id === id) || {}).name || id;
    const { code, data: j } = await post('/api/3090/mode', { mode: id, force });
    if (code === 409 && /任务在跑/.test(j.message || '')) {
      $('modal-body').textContent = '切换会中断正在跑的 ' + c.jobs + ' 个任务。';
      pendingForce = id;
      openModal();
      return;
    }
    if (code >= 400) { toast(j.message || '切换没有开始'); return; }
    toast(code === 202 ? '开始切换到「' + name + '」' : (j.message || '已经是这个模式'));
    poll();
  }

  function openModal() {
    const m = $('modal');
    m.hidden = false;
    requestAnimationFrame(() => m.classList.add('is-open'));
    $('modal-cancel').focus();
  }

  function closeModal() {
    const m = $('modal');
    m.classList.remove('is-open');
    setTimeout(() => { m.hidden = true; }, 350);
    pendingForce = null;
  }

  function renderText(changed) {
    if (!data) return;
    const m = data.machines[cur];
    if (changed) swap();
    else if (!swapping) { writeHeader(); writeStats(); }
    writeMeta(m);
    writeControl(m);
    document.querySelectorAll('#dots .dot').forEach((d, i) => {
      d.classList.toggle('is-on', i === cur);
      d.classList.toggle('is-busy', !!data.machines[i].busy);
      d.setAttribute('aria-current', String(i === cur));
    });
  }

  // ---------- 全览: compare grid ----------
  const ROWS = [
    ['处理器', (o) => o.cpu == null ? null : { v: o.cpu, u: '%' }],
    ['内存', (o) => o.mem ? { v: o.mem[0], u: '/ ' + o.mem[1] + ' GB', meter: o.mem[0] / o.mem[1] } : null],
    ['显卡占用', (o) => o.gpu == null ? null : { v: o.gpu, u: '%' }],
    ['显存', (o) => o.vram ? { v: o.vram[0], u: '/ ' + o.vram[1] + ' GB' + (o.vram_unified ? ' 统一' : ''), meter: o.vram[0] / o.vram[1] } : null],
    ['功耗 · 温度', (o) => o.power ? { v: o.power[0], u: 'W' + (o.temp ? ' · ' + o.temp + '°C' : '') } : null],
    ['服务', (o) => o.svc ? { v: o.svc[0], u: '/ ' + o.svc[1] + ' 在线', down: !o.svc_all_up } : null],
  ];
  let cells = [];   // cells[i] = {img, name, now, vals:[{el, v, u, meter}]}

  function cell(i, cls) {
    const el = document.createElement('div');
    el.className = 'cell ' + cls;
    el.dataset.i = i;
    el.setAttribute('role', 'cell');
    return el;
  }

  function buildOverview(ms) {
    const cmp = $('cmp');
    cmp.style.setProperty('--n', ms.length);
    cells = ms.map(() => ({ vals: [] }));
    ms.forEach((m, i) => {
      const c = cell(i, 'c-img');
      const img = document.createElement('img');
      img.src = '/' + m.image; img.alt = m.name; img.draggable = false;
      c.append(img); cmp.append(c); cells[i].img = c;
    });
    ms.forEach((m, i) => { const c = cell(i, 'c-name'); c.textContent = m.name; cmp.append(c); cells[i].name = c; });
    ms.forEach((m, i) => { const c = cell(i, 'c-now'); cmp.append(c); cells[i].now = c; });
    ROWS.forEach(([label], r) => {
      const h = document.createElement('div');
      h.className = 'c-row';
      h.setAttribute('role', 'rowheader');
      const sp = document.createElement('span'); sp.textContent = label; h.append(sp);
      cmp.append(h);
      ms.forEach((m, i) => {
        const c = cell(i, 'c-val');
        const v = document.createElement('span'); v.className = 'v';
        const u = document.createElement('span'); u.className = 'u';
        c.append(v, u);
        const meter = document.createElement('div'); meter.className = 'c-meter'; meter.hidden = true;
        meter.append(document.createElement('span'));
        c.append(meter);
        cmp.append(c);
        cells[i].vals[r] = { el: c, v, u, meter };
      });
    });
    // a whole column behaves like one link to that machine's single view
    cmp.addEventListener('mouseover', (e) => hoverCol(e.target.closest('.cell')));
    cmp.addEventListener('mouseleave', () => hoverCol(null));
    cmp.addEventListener('click', (e) => {
      const c = e.target.closest('.cell');
      if (c) { setView('one'); go(+c.dataset.i, true); }
    });
  }

  let hovered = -1;
  function hoverCol(c) {
    const i = c ? +c.dataset.i : -1;
    if (i === hovered) return;
    hovered = i;
    $('cmp').querySelectorAll('.cell').forEach((el) => el.classList.toggle('is-hover', +el.dataset.i === i));
  }

  function writeOverview(d) {
    setText($('ov-sub'), d.online + ' 台在线' + (d.busy ? ' · ' + d.busy + ' 台在干活' : ' · 都空闲'));
    d.machines.forEach((m, i) => {
      const c = cells[i];
      if (!c) return;
      [c.img, c.name, c.now].concat(c.vals.map((x) => x.el)).forEach((el) => el.classList.toggle('is-off', !m.online));
      c.name.classList.toggle('is-busy', !!m.busy);
      setText(c.now, m.assignment);
      ROWS.forEach(([, f], r) => {
        const x = c.vals[r];
        const val = m.ov ? f(m.ov) : null;
        x.el.classList.toggle('na', !val);
        x.el.classList.toggle('down', !!(val && val.down));
        setText(x.v, val ? String(val.v) : '—');
        setText(x.u, val ? val.u : '');
        const hide = !val || val.meter === undefined;
        if (x.meter.hidden !== hide) x.meter.hidden = hide;
        if (!hide) {
          const w = Math.min(100, val.meter * 100).toFixed(1) + '%';
          const bar = x.meter.firstChild;
          if (bar.style.width !== w) bar.style.width = w;
        }
      });
    });
  }

  // ---------- view switch ----------
  let view = 'all';
  function setView(v, initial) {
    view = v;
    $('overview').hidden = v !== 'all';
    $('single').hidden = v !== 'one';
    document.querySelectorAll('#viewseg .seg-btn').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.view === v)));
    const on = document.querySelector('#viewseg .seg-btn[data-view="' + v + '"]');
    const pill = $('view-pill');
    pill.style.left = on.offsetLeft + 'px'; pill.style.top = on.offsetTop + 'px';
    pill.style.width = on.offsetWidth + 'px'; pill.style.height = on.offsetHeight + 'px';
    pill.classList.add('is-on');
    try { localStorage.setItem('fleet-view', v); } catch (e) { /* private mode */ }
    if (!data) return;
    if (v === 'all') {
      history.replaceState(null, '', '#all');
      const cols = Array.from($('cmp').querySelectorAll('.c-img, .c-name, .c-now'));
      if (!initial) rise([document.querySelector('.ov-title'), $('ov-sub')]);
      if (!initial) staggerCols(cols);
    } else {
      history.replaceState(null, '', '#' + data.machines[cur].id);
      layout(0);
      writeControl(data.machines[cur]);
      if (!initial) rise([$('eyebrow'), $('title'), $('now'), $('stats')]);
    }
  }

  function staggerCols(nodes) {
    nodes.forEach((n) => {
      const k = +n.dataset.i;
      n.style.animationDelay = (k * 35) + 'ms';
      n.classList.add('rise');
      setTimeout(() => { n.classList.remove('rise'); n.style.animationDelay = ''; }, 900 + k * 35 + 100);
    });
  }

  function render(d) {
    const first = !data;
    data = d;
    if (first) {
      build(d.machines);
      const want = (location.hash || '').slice(1) || (() => { try { return localStorage.getItem('fleet-cur'); } catch (e) { return null; } })();
      const idx = d.machines.findIndex((m) => m.id === want);
      cur = idx >= 0 ? idx : 0;
      buildOverview(d.machines);
      // first placement without the slide transition, otherwise every machine glides in from the centre
      $('stage').classList.add('is-drag');
      layout(0);
      void $('stage').offsetWidth;
      requestAnimationFrame(() => requestAnimationFrame(() => $('stage').classList.remove('is-drag')));
    }
    setText($('nav-state'), d.online + ' 台在线' + (d.busy ? ' · ' + d.busy + ' 台在干活' : ''));
    d.machines.forEach((m, i) => {
      const s = slides[i];
      s.prod.classList.toggle('is-off', !m.online);
      const pct = m.motion.fan;
      s.motion.target = m.online ? (pct > 0 ? 0.3 + (pct / 100) * 2.6 : 0.08) : 0;
      s.motion.heatTarget = Math.max(0, Math.min(1, (m.motion.power - 70) / ((m.motion.power_limit || 300) - 70)));
    });
    renderText(false);
    writeOverview(d);
    if (first) {
      const h = (location.hash || '').slice(1);
      let v = 'all';
      if (h && h !== 'all' && d.machines.some((m) => m.id === h)) v = 'one';
      else if (!h) { try { v = localStorage.getItem('fleet-view') || 'all'; } catch (e) { v = 'all'; } }
      setView(v, true);
      if (v === 'one') rise([$('eyebrow'), $('title'), $('now'), $('stats')]);
      else { rise([document.querySelector('.ov-title'), $('ov-sub')]); staggerCols(Array.from($('cmp').querySelectorAll('.c-img, .c-name, .c-now'))); }
    }
  }

  async function poll() {
    try {
      const r = await fetch('/api/fleet');
      if (r.ok) render(await r.json());
    } catch (e) {
      setText($('nav-state'), '连不上总览服务');
    }
  }

  // ---------- fan + exhaust loop ----------
  let last = 0;
  function frame(t) {
    const dt = Math.min(0.05, last ? (t - last) / 1000 : 0);
    last = t;
    slides.forEach((s, i) => {
      const mo = s.motion;
      mo.speed += (mo.target - mo.speed) * Math.min(1, dt * 0.9);
      mo.heat += (mo.heatTarget - mo.heat) * Math.min(1, dt * 0.6);
      if (s.fans.length && mo.speed > 0.002) {
        mo.angle = (mo.angle + mo.speed * 360 * dt) % 360;
        const tr = 'rotate(' + mo.angle.toFixed(2) + 'deg)';
        s.fans.forEach((f) => { f.style.transform = tr; });
      }
      if (s.canvas) drawExhaust(s, i === cur ? mo.heat : 0, dt);
    });
    requestAnimationFrame(frame);
  }

  function drawExhaust(s, heat, dt) {
    const cv = s.canvas, mo = s.motion;
    const w = cv.clientWidth, h = cv.clientHeight, dpr = window.devicePixelRatio || 1;
    if (!w || !h) return;
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) { cv.width = Math.round(w * dpr); cv.height = Math.round(h * dpr); }
    const ctx = cv.getContext('2d');
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    mo.spawn += heat * 11 * dt;
    while (mo.spawn >= 1) {
      mo.spawn -= 1;
      const u = (Math.random() + Math.random() + Math.random()) / 3;
      mo.parts.push({ x: w * (0.08 + u * 0.84), y: h + 6, vx: (Math.random() - 0.5) * 10,
        vy: -(h * (0.26 + Math.random() * 0.16)) * (0.7 + heat * 0.5), r: 16 + Math.random() * 12, age: 0, life: 1.8 + Math.random() * 1.2 });
    }
    mo.parts = mo.parts.filter((p) => {
      p.age += dt;
      if (p.age >= p.life) return false;
      const k = p.age / p.life;
      p.x += (p.vx + Math.sin((p.age + p.r) * 2.1) * 6) * dt;
      p.y += p.vy * dt;
      const r = p.r * (1 + k * 2.2);
      const a = Math.min(1, k * 4) * (1 - k) * (1 - k) * (0.04 + heat * 0.09);
      const g = ctx.createRadialGradient(p.x, p.y, 0, p.x, p.y, r);
      g.addColorStop(0, 'rgba(160,160,168,' + a.toFixed(3) + ')');
      g.addColorStop(0.55, 'rgba(160,160,168,' + (a * 0.45).toFixed(3) + ')');
      g.addColorStop(1, 'rgba(160,160,168,0)');
      ctx.fillStyle = g;
      ctx.beginPath(); ctx.arc(p.x, p.y, r, 0, Math.PI * 2); ctx.fill();
      return true;
    });
  }

  // ---------- input: paddles, keys, swipe/drag ----------
  function bindInput() {
    document.querySelectorAll('#viewseg .seg-btn').forEach((b) => b.addEventListener('click', () => { if (b.dataset.view !== view) setView(b.dataset.view); }));
    $('prev').addEventListener('click', () => go(cur - 1));
    $('lock').addEventListener('click', async () => {
      const next = $('lock').getAttribute('aria-checked') !== 'true';
      const { code, data: j } = await post('/api/3090/lock', { locked: next });
      if (code >= 400) { toast(j.message || '没有改成'); return; }
      $('lock').setAttribute('aria-checked', String(next));
      toast(next ? '已锁定，脚本不会再自动切换 3090' : '已解锁');
    });
    $('modal-cancel').addEventListener('click', closeModal);
    $('modal-ok').addEventListener('click', () => { const id = pendingForce; closeModal(); if (id) switchMode(id, true); });
    $('modal').addEventListener('click', (e) => { if (e.target === $('modal')) closeModal(); });
    $('next').addEventListener('click', () => go(cur + 1));
    document.addEventListener('keydown', (e) => {
      if (!$('modal').hidden) { if (e.key === 'Escape') closeModal(); return; }
      if (view !== 'one') return;
      if (e.key === 'ArrowLeft') go(cur - 1);
      if (e.key === 'ArrowRight') go(cur + 1);
    });
    const stage = $('stage');
    // drag only while a button is really held; any way the drag ends snaps back to a centred machine
    const finish = (commit) => {
      if (!drag || drag.done) return;     // pointerup and lostpointercapture both land here; act once
      const d = drag;
      d.done = true;
      stage.classList.remove('is-drag');
      try { stage.releasePointerCapture(d.id); } catch (e) { /* already released */ }
      if (commit && d.moved && Math.abs(d.dx) > 60) go(cur + (d.dx < 0 ? 1 : -1));
      else layout(0);
      setTimeout(() => { if (drag === d) drag = null; }, 0);   // let the click handler see `moved`
    };
    stage.addEventListener('pointerdown', (e) => {
      if (e.pointerType === 'mouse' && e.button !== 0) return;
      drag = { x: e.clientX, y: e.clientY, dx: 0, moved: false, id: e.pointerId };
      try { stage.setPointerCapture(e.pointerId); } catch (err) { /* ignore */ }
    });
    stage.addEventListener('pointermove', (e) => {
      if (!drag || e.pointerId !== drag.id) return;
      if (e.pointerType === 'mouse' && !(e.buttons & 1)) { finish(false); return; }   // button was released somewhere we did not see
      drag.dx = e.clientX - drag.x;
      if (!drag.moved && Math.abs(drag.dx) > 8 && Math.abs(drag.dx) > Math.abs(e.clientY - drag.y)) {
        drag.moved = true;
        stage.classList.add('is-drag');
      }
      if (drag.moved) {
        const edge = (cur === 0 && drag.dx > 0) || (cur === slides.length - 1 && drag.dx < 0);
        layout(Math.max(-400, Math.min(400, drag.dx * (edge ? 0.3 : 1))));
      }
    });
    stage.addEventListener('pointerup', (e) => { if (drag && e.pointerId === drag.id) finish(true); });
    stage.addEventListener('pointercancel', () => finish(false));
    stage.addEventListener('lostpointercapture', () => finish(true));
    window.addEventListener('blur', () => finish(false));
    stage.addEventListener('dragstart', (e) => e.preventDefault());
    window.addEventListener('resize', () => { layout(0); if (data) { writeControl(data.machines[cur]); setView(view, true); } });
    window.addEventListener('hashchange', () => {
      if (!data) return;
      if (location.hash === '#all') { if (view !== 'all') setView('all'); return; }
      const i = data.machines.findIndex((m) => '#' + m.id === location.hash);
      if (i >= 0) { if (view !== 'one') setView('one'); go(i); }
    });
  }

  document.addEventListener('DOMContentLoaded', () => {
    bindInput();
    poll();
    setInterval(poll, 2000);
    if (!reduced) requestAnimationFrame(frame);
  });
})();
