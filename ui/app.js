/* SRTN TV arayuzu. Veri ve oynatma arka ucta, window.pywebview.api uzerinden:
   Mac'te srtntv_app.py, iPhone'da ios/SRTNTV/Backend.swift. */
'use strict';

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const norm = s => String(s ?? '').toLocaleLowerCase('tr').normalize('NFD').replace(/[̀-ͯ]/g, '');

const ICON_STAR = '<svg viewBox="0 0 24 24"><path d="M12 17.3l-5.6 3.2 1.1-6.3L2.9 9.7l6.3-.9L12 3l2.8 5.8 6.3.9-4.6 4.5 1.1 6.3z"/></svg>';
const ICON_X = '<svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg>';
const MODE_NAME = {live: 'Canlı TV', vod: 'Filmler', series: 'Diziler', fav: 'Favoriler'};
const CHUNK = 120;
/* iPhone kabugu <html class="ios"> ekler; tarayicida denemek icin: ?demo&ios */
if (/[?&]ios\b/.test(location.search)) document.documentElement.classList.add('ios');
const IOS = document.documentElement.classList.contains('ios');

const S = {
  mode: 'live', cat: 'all', search: '', catFilter: '',
  data: {live: null, vod: null, series: null},
  catNames: {live: {}, vod: {}, series: {}},
  favs: {live: [], vod: [], series: []}, recent: [], fmt: 'ts',
  epg: new Map(),
};
let api = null;

/* ---------------- yardimcilar ---------------- */
function hue(str) { let h = 0; for (const c of String(str)) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h % 360; }
function initials(name) {
  const w = String(name).replace(/[^\p{L}\p{N} ]/gu, ' ').trim().split(/\s+/).filter(Boolean);
  return (w.length > 1 ? w[0][0] + w[1][0] : (w[0] || '?').slice(0, 2)).toLocaleUpperCase('tr');
}
function gradFor(name) { const h = hue(name); return `linear-gradient(135deg,hsl(${h} 70% 46%),hsl(${(h + 40) % 360} 70% 22%))`; }

function imgOrInitials(url, name, cls = '') {
  const g = gradFor(name);
  if (url && /^https?:/i.test(url)) {
    return `<img class="${cls}" src="${esc(url)}" loading="lazy" decoding="async" alt="" data-n="${esc(name)}" onerror="window.__imgFail(this)">`;
  }
  return `<div class="ini" style="background:${g}">${esc(initials(name))}</div>`;
}
window.__imgFail = img => {
  const name = img.dataset.n || '';
  const d = document.createElement('div');
  d.className = 'ini'; d.style.background = gradFor(name); d.textContent = initials(name);
  if (img.closest('.lg')) img.closest('.lg').style.background = 'transparent';
  img.replaceWith(d);
};

function toast(msg, err = false) {
  const t = document.createElement('div');
  t.className = 'toast' + (err ? ' err' : ''); t.textContent = msg;
  $('#toasts').append(t);
  setTimeout(() => { t.classList.add('out'); setTimeout(() => t.remove(), 300); }, err ? 4200 : 2400);
}

function isFav(mode, id) { return (S.favs[mode] || []).includes(String(id)); }
function favBtn(mode, id) { return `<button class="fav ${isFav(mode, id) ? 'on' : ''}" data-fav="${mode}|${esc(id)}" title="Favori">${ICON_STAR}</button>`; }

function fmtDate(ts) {
  if (!ts) return '';
  const d = new Date(ts * 1000), now = Date.now(), diff = (now - d) / 1000;
  if (diff < 3600) return 'az önce';
  if (diff < 86400) return Math.floor(diff / 3600) + ' saat önce';
  if (diff < 86400 * 7) return Math.floor(diff / 86400) + ' gün önce';
  return d.toLocaleDateString('tr-TR');
}

/* ---------------- giris ---------------- */
async function init() {
  const st = await api.get_state();
  S.favs = Object.assign({live: [], vod: [], series: []}, st.favorites || {});
  S.recent = st.recent || [];
  S.fmt = st.format || 'ts';
  $('#fServer').value = st.server || '';
  $('#fUser').value = st.username || '';
  $('#fPass').value = st.password || '';
  $('#fRemember').checked = st.remember !== false;
  if (!st.vlc) setTimeout(() => toast('VLC bulunamadı: oynatmak için VLC gerekli.', true), 800);
  if (st.username && st.password) doLogin(true);
  else if (!IOS) $('#fUser').focus();
}

async function doLogin(auto = false) {
  const btn = $('#loginBtn');
  btn.disabled = true; btn.innerHTML = '<span class="spin"></span>Bağlanıyor';
  $('#loginErr').textContent = '';
  const r = await api.connect($('#fServer').value, $('#fUser').value, $('#fPass').value, $('#fRemember').checked);
  btn.disabled = false; btn.textContent = 'Bağlan';
  if (!r.ok) { $('#loginErr').textContent = r.error; if (auto && !IOS) $('#fPass').focus(); return; }
  const a = r.account;
  $('#acctTitle').textContent = 'Bağlı';
  $('#acctSub').textContent = `Bitiş: ${a.exp} · ${a.active || 0}/${a.max || '?'} bağlantı`;
  S.data = {live: null, vod: null, series: null};
  $('#login').classList.add('hidden');
  $('#app').classList.remove('hidden');
  setFmt(S.fmt, false);
  await setMode('live');
  // film ve dizi listelerini arka planda hazirla
  setTimeout(() => { ensure('vod').catch(() => {}).then(() => ensure('series')).catch(() => {}); }, 800);
}

/* ---------------- veri ---------------- */
const loading = {};
function ensure(mode) {
  if (S.data[mode]) return Promise.resolve(S.data[mode]);
  if (!loading[mode]) loading[mode] = build(mode).finally(() => { delete loading[mode]; });
  return loading[mode];
}
async function build(mode) {
  const d = await api.load(mode);
  const names = {}; d.cats.forEach(([id, n]) => names[id] = n);
  const counts = {}; d.items.forEach(it => counts[it[3]] = (counts[it[3]] || 0) + 1);
  d.byId = new Map(d.items.map(it => [it[0], it]));
  d.counts = counts;
  d.idx = d.items.map(it => norm(it[1]));
  if (mode !== 'live') d.sorted = d.items.map((it, i) => i).sort((a, b) => (d.items[b][5] || 0) - (d.items[a][5] || 0));
  S.catNames[mode] = names;
  S.data[mode] = d;
  return d;
}

/* ---------------- gezinme ---------------- */
async function setMode(mode) {
  S.mode = mode; S.cat = 'all'; S.catFilter = ''; $('#catFilter').value = '';
  $$('#nav a').forEach(a => a.classList.toggle('on', a.dataset.mode === mode));
  $('#search').placeholder = mode === 'fav' ? 'Favorilerde ara' : `${MODE_NAME[mode]} içinde ara`;
  $('.catfilter').classList.toggle('hidden', mode === 'fav');
  $('.sec-row').classList.toggle('hidden', mode === 'fav');
  $('#cats').innerHTML = '';
  if (mode === 'fav') { renderFav(); return; }
  if (!S.data[mode]) {
    skeleton(mode);
    try { await ensure(mode); } catch (e) { toast('Liste alınamadı: ' + e, true); return; }
    if (S.mode !== mode) return;
  }
  renderCats(); render();
}

function renderCats() {
  const d = S.data[S.mode]; if (!d) return;
  const f = norm(S.catFilter);
  const rows = [`<a data-cat="all" class="${S.cat === 'all' ? 'on' : ''}"><span>Tümü</span><span>${d.items.length.toLocaleString('tr-TR')}</span></a>`];
  for (const [id, name] of d.cats) {
    if (f && !norm(name).includes(f)) continue;
    const n = d.counts[id] || 0; if (!n) continue;
    rows.push(`<a data-cat="${esc(id)}" class="${S.cat === id ? 'on' : ''}"><span>${esc(name)}</span><span>${n.toLocaleString('tr-TR')}</span></a>`);
  }
  $('#cats').innerHTML = rows.join('');
}

function filtered() {
  const d = S.data[S.mode];
  const q = norm(S.search.trim());
  const order = d.sorted || d.items.map((_, i) => i);
  const out = [];
  for (const i of order) {
    const it = d.items[i];
    if (S.cat !== 'all' && it[3] !== S.cat) continue;
    if (q && !d.idx[i].includes(q)) continue;
    out.push(it);
  }
  return out;
}

/* ---------------- cizim ---------------- */
const content = () => $('#content');
let io = null;

function skeleton(mode) {
  const poster = mode !== 'live';
  const cell = poster ? '<div><div class="sk" style="aspect-ratio:2/3"></div><div class="sk" style="height:12px;margin-top:10px;width:70%;border-radius:6px"></div></div>'
                      : '<div class="sk" style="height:150px"></div>';
  content().innerHTML = `<div class="rowh"><h3>${MODE_NAME[mode]}</h3><span>yükleniyor…</span></div>
    <div class="${poster ? 'pgrid' : 'grid'}">${cell.repeat(18)}</div>`;
}

function chunked(container, items, make) {
  if (io) io.disconnect();
  let pos = 0;
  const sentinel = document.createElement('div'); sentinel.className = 'sentinel';
  container.after(sentinel);
  const more = () => {
    const slice = items.slice(pos, pos + CHUNK);
    container.insertAdjacentHTML('beforeend', slice.map((it, k) => make(it, k)).join(''));
    pos += slice.length;
    if (pos >= items.length) { io && io.disconnect(); sentinel.remove(); }
  };
  more();
  io = new IntersectionObserver(es => { if (es.some(e => e.isIntersecting)) more(); }, {root: content(), rootMargin: '900px'});
  if (pos < items.length) io.observe(sentinel);
}

function liveCard(it, k = 0) {
  const [id, name, icon, cat] = it;
  const now = S.epg.get(id) ?? (S.catNames.live[cat] || '');
  return `<div class="ch" data-play="live|${esc(id)}" style="animation-delay:${Math.min(k, 24) * 12}ms">
    ${favBtn('live', id)}
    <div class="lg">${imgOrInitials(icon, name)}</div>
    <div class="play-ov"><i></i></div>
    <div class="nm" title="${esc(name)}">${esc(name)}</div>
    <div class="now" data-epg="${esc(id)}">${esc(now)}</div>
  </div>`;
}

function posterCard(mode, it, k = 0) {
  const [id, name, img, cat, rating] = it;
  const year = mode === 'series' ? it[6] : '';
  const r = parseFloat(rating);
  const sub = [year, S.catNames[mode][cat]].filter(Boolean).join(' · ');
  return `<div class="pst" data-open="${mode}|${esc(id)}" style="animation-delay:${Math.min(k, 24) * 12}ms">
    <div class="art">${r > 0 ? `<span class="rt">★ ${r.toFixed(1)}</span>` : ''}${favBtn(mode, id)}${imgOrInitials(img, name)}</div>
    <div class="t" title="${esc(name)}">${esc(name)}</div>
    <div class="s">${esc(sub)}</div>
  </div>`;
}

function heroLive() {
  const r = S.recent.find(x => x.mode === 'live' && S.data.live && S.data.live.byId.has(x.id));
  if (!r) return '';
  return `<div class="hero" data-play="live|${esc(r.id)}">
    ${r.icon ? `<img class="hero-img" src="${esc(r.icon)}" onerror="this.remove()">` : ''}
    <div><span class="badge">CANLI</span><h2>${esc(r.name)}</h2><p>Son izlediğin kanal · ${esc(fmtDate(r.t))}</p></div>
    <button class="btn primary">▶ İzle</button>
  </div>`;
}

function render() {
  const mode = S.mode, d = S.data[mode]; if (!d) return;
  const items = filtered();
  const q = S.search.trim();
  const catName = S.cat === 'all' ? (q ? 'Arama sonuçları' : (mode === 'live' ? 'Tüm kanallar' : mode === 'vod' ? 'Tüm filmler' : 'Tüm diziler')) : S.catNames[mode][S.cat];
  let html = '';
  if (S.cat === 'all' && !q) {
    if (mode === 'live') html += heroLive();
    if (mode === 'vod' && d.sorted.length) {
      const fresh = d.sorted.slice(0, 20).map(i => d.items[i]);
      html += `<div class="block"><div class="rowh"><h3>Yeni eklenenler</h3><span>son eklenen ${fresh.length} film</span></div>
        <div class="hrow">${fresh.map((it, k) => posterCard('vod', it, k)).join('')}</div></div>`;
    }
  }
  const unit = mode === 'live' ? 'kanal' : mode === 'vod' ? 'film' : 'dizi';
  html += `<div class="rowh"><h3>${esc(catName)}</h3><span>${items.length.toLocaleString('tr-TR')} ${unit}</span></div>`;
  if (!items.length) {
    html += `<div class="empty"><b>Sonuç yok</b>${q ? `“${esc(q)}” için ${unit} bulunamadı.` : 'Bu kategori boş.'}</div>`;
    content().innerHTML = html; return;
  }
  html += `<div class="${mode === 'live' ? 'grid' : 'pgrid'}" id="list"></div>`;
  content().innerHTML = html;
  content().scrollTop = 0;
  chunked($('#list'), items, mode === 'live' ? liveCard : (it, k) => posterCard(mode, it, k));
  if (IOS && mode === 'live') visibleEpg();
}

async function renderFav() {
  const q = norm(S.search.trim());
  const need = ['live', 'vod', 'series'].filter(m => S.favs[m].length && !S.data[m]);
  if (need.length) {
    content().innerHTML = '<div class="rowh"><h3>Favoriler</h3><span>yükleniyor…</span></div><div class="grid">' + '<div class="sk" style="height:150px"></div>'.repeat(8) + '</div>';
    for (const m of need) { try { await ensure(m); } catch (e) {} }
    if (S.mode !== 'fav') return;
  }
  let html = '';
  const rec = S.recent.filter(r => !q || norm(r.name).includes(q));
  if (rec.length) {
    html += `<div class="block"><div class="rowh"><h3>Son izlenenler</h3><span>${rec.length}</span></div><div class="rgrid">` +
      rec.map(r => `<div class="rc" data-recent="${r.mode}|${esc(r.id)}">
        <div class="lg">${imgOrInitials(r.icon, r.name)}</div>
        <div><div class="rt1">${esc(r.name)}</div><div class="rt2">${esc(r.sub || MODE_NAME[r.mode])} · ${esc(fmtDate(r.t))}</div></div></div>`).join('') +
      '</div></div>';
  }
  let any = false;
  for (const m of ['live', 'vod', 'series']) {
    const d = S.data[m];
    const list = (S.favs[m] || []).map(id => d && d.byId.get(id)).filter(Boolean).filter(it => !q || norm(it[1]).includes(q));
    if (!list.length) continue;
    any = true;
    html += `<div class="block"><div class="rowh"><h3>${MODE_NAME[m]}</h3><span>${list.length}</span></div>
      <div class="${m === 'live' ? 'grid' : 'pgrid'}">${list.map((it, k) => m === 'live' ? liveCard(it, k) : posterCard(m, it, k)).join('')}</div></div>`;
  }
  if (!any && !rec.length) html = `<div class="empty"><b>Henüz favorin yok</b>${IOS ? 'Bir kanalın ya da filmin yıldızına dokun.' : 'Bir kanalın ya da filmin üzerine gelip yıldıza tıkla.'}</div>`;
  content().innerHTML = html;
}

/* ---------------- oynatma / detay ---------------- */
async function play(mode, id) {
  const it = S.data[mode] && S.data[mode].byId.get(id);
  if (!IOS) toast(`${it ? it[1] : ''} VLC'de açılıyor`);
  const r = await api.play(mode, id, S.fmt);
  if (!r.ok) toast(r.error, true);
  else { S.recent = await api.get_recent(); }
}

function closeSheet() { $('#sheetWrap').classList.add('hidden'); $('#sheet').innerHTML = ''; }

async function openVod(id) {
  const it = S.data.vod.byId.get(id); if (!it) return;
  const [, name, img, cat, rating] = it;
  showSheet(`
    <button class="close-x" data-close>${ICON_X}</button>
    <div class="sheet-hero" id="sh">
      <div class="poster">${imgOrInitials(img, name)}</div>
      <div style="flex:1;min-width:0">
        <span class="badge alt">FİLM</span>
        <h2>${esc(name)}</h2>
        <div class="meta" id="meta">${parseFloat(rating) > 0 ? `<span class="hl">★ ${parseFloat(rating).toFixed(1)}</span>` : ''}<span>${esc(S.catNames.vod[cat] || '')}</span></div>
        <div class="plot" id="plot"><span class="muted">Bilgi yükleniyor…</span></div>
        <div class="cast" id="cast"></div>
        <div class="actions">
          <button class="btn primary" data-play="vod|${esc(id)}">▶ İzle</button>
          <button class="btn soft ${isFav('vod', id) ? 'on' : ''}" data-favbtn="vod|${esc(id)}">${isFav('vod', id) ? '★ Favoride' : '☆ Favoriye ekle'}</button>
        </div>
      </div>
    </div>`);
  const r = await api.vod_info(id);
  if (!r.ok || !$('#plot')) { $('#plot') && ($('#plot').textContent = ''); return; }
  const i = r.info;
  if (i.backdrop) $('#sh').style.backgroundImage = `url("${i.backdrop.replace(/"/g, '%22')}")`;
  $('#meta').insertAdjacentHTML('beforeend', [i.year, i.duration, i.genre].filter(Boolean).map(x => `<span>${esc(x)}</span>`).join(''));
  $('#plot').textContent = i.plot || '';
  $('#cast').textContent = [i.director && 'Yönetmen: ' + i.director, i.cast && 'Oyuncular: ' + i.cast].filter(Boolean).join(' · ');
}

async function openSeries(id) {
  const it = S.data.series.byId.get(id); if (!it) return;
  const [, name, img, cat, rating] = it;
  showSheet(`
    <button class="close-x" data-close>${ICON_X}</button>
    <div class="sheet-hero" id="sh">
      <div class="poster">${imgOrInitials(img, name)}</div>
      <div style="flex:1;min-width:0">
        <span class="badge alt">DİZİ</span>
        <h2>${esc(name)}</h2>
        <div class="meta" id="meta">${parseFloat(rating) > 0 ? `<span class="hl">★ ${parseFloat(rating).toFixed(1)}</span>` : ''}<span>${esc(S.catNames.series[cat] || '')}</span></div>
        <div class="plot" id="plot"><span class="muted">Bölümler yükleniyor…</span></div>
        <div class="cast" id="cast"></div>
        <div class="actions">
          <button class="btn soft ${isFav('series', id) ? 'on' : ''}" data-favbtn="series|${esc(id)}">${isFav('series', id) ? '★ Favoride' : '☆ Favoriye ekle'}</button>
        </div>
      </div>
    </div>
    <div class="sheet-body"><div class="tabs" id="tabs"></div><div class="eps" id="eps"></div></div>`);
  const r = await api.series_info(id);
  if (!$('#eps')) return;
  if (!r.ok) { $('#plot').textContent = 'Bölümler alınamadı.'; return; }
  const i = r.info;
  if (i.backdrop) $('#sh').style.backgroundImage = `url("${i.backdrop.replace(/"/g, '%22')}")`;
  $('#meta').insertAdjacentHTML('beforeend', [i.year, i.genre].filter(Boolean).map(x => `<span>${esc(x)}</span>`).join(''));
  $('#plot').textContent = i.plot || '';
  $('#cast').textContent = i.cast ? 'Oyuncular: ' + i.cast : '';
  if (!r.seasons.length) { $('#eps').innerHTML = '<div class="empty" style="padding:30px">Bölüm bulunamadı.</div>'; return; }
  const showSeason = idx => {
    $$('#tabs button').forEach((b, k) => b.classList.toggle('on', k === idx));
    const s = r.seasons[idx];
    $('#eps').innerHTML = s.episodes.map(ep => {
      const label = `S${s.season} B${ep.num}`;
      return `<div class="ep" data-ep="${esc(ep.id)}|${esc(ep.ext)}|${esc(id)}|${esc(label)}">
        <div class="th">${ep.img ? `<img src="${esc(ep.img)}" loading="lazy" onerror="this.remove()">` : esc(ep.num)}<i></i></div>
        <div style="min-width:0"><div class="et"><span class="en">${esc(ep.num)}</span>${esc(ep.title)}</div>
        <div class="es">${esc([ep.dur, ep.plot].filter(Boolean).join(' · '))}</div></div></div>`;
    }).join('');
  };
  $('#tabs').innerHTML = r.seasons.map(s => `<button>${esc(s.season)}. Sezon</button>`).join('');
  $$('#tabs button').forEach((b, k) => b.onclick = () => showSeason(k));
  showSeason(0);
}

function showSheet(html) { $('#sheet').innerHTML = html; $('#sheetWrap').classList.remove('hidden'); }

async function toggleFav(mode, id, btnEl) {
  const r = await api.toggle_favorite(mode, id);
  S.favs = r.favorites;
  $$(`[data-fav="${mode}|${CSS.escape(id)}"]`).forEach(b => b.classList.toggle('on', r.on));
  $$(`[data-favbtn="${mode}|${CSS.escape(id)}"]`).forEach(b => { b.classList.toggle('on', r.on); b.textContent = r.on ? '★ Favoride' : '☆ Favoriye ekle'; });
  toast(r.on ? 'Favorilere eklendi' : 'Favorilerden çıkarıldı');
  if (S.mode === 'fav' && !r.on && !btnEl.closest('.sheet')) renderFav();
}

/* ---------------- EPG (uzerine gelince) ---------------- */
let epgTimer = null;
function hoverEpg(card) {
  const el = card.querySelector('[data-epg]'); if (!el) return;
  const id = el.dataset.epg; if (S.epg.has(id)) return;
  clearTimeout(epgTimer);
  epgTimer = setTimeout(async () => {
    S.epg.set(id, el.textContent);
    const r = await api.short_epg(id);
    if (r && r.length && r[0].title) {
      const txt = 'Şimdi: ' + r[0].title;
      S.epg.set(id, txt);
      $$(`[data-epg="${CSS.escape(id)}"]`).forEach(x => x.textContent = txt);
    }
  }, 250);
}

/* iPhone'da "uzerine gelme" yok: kaydirma durunca ekrandaki kanallarin yayini sirayla sorulur */
let epgRun = 0;
function visibleEpg() {
  clearTimeout(epgTimer);
  const run = ++epgRun;
  epgTimer = setTimeout(async () => {
    const els = $$('#content [data-epg]').filter(el => { const r = el.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight; });
    for (const el of els) {
      const id = el.dataset.epg;
      if (S.epg.has(id)) continue;
      const r = await api.short_epg(id).catch(() => null);
      S.epg.set(id, r && r.length && r[0].title ? 'Şimdi: ' + r[0].title : el.textContent);
      $$(`[data-epg="${CSS.escape(id)}"]`).forEach(x => x.textContent = S.epg.get(id));
      if (run !== epgRun) return;
    }
  }, 500);
}

/* iPhone: tam ekran kategori listesini kapat */
function closeCats() {
  $('#app').classList.remove('cats-open');
  if (S.catFilter) { S.catFilter = ''; $('#catFilter').value = ''; renderCats(); }
  requestAnimationFrame(() => { const on = $('#cats a.on'); if (on) on.scrollIntoView({inline: 'center', block: 'nearest'}); });
}

/* ---------------- format ---------------- */
function setFmt(f, save = true) {
  S.fmt = f;
  $$('#fmtSeg button').forEach(b => b.classList.toggle('on', b.dataset.f === f));
  if (save) { api.set_format(f); toast(`Canlı yayın biçimi: ${f.toUpperCase()}`); }
}

/* ---------------- olaylar ---------------- */
function bind() {
  $('#loginForm').addEventListener('submit', e => { e.preventDefault(); doLogin(); });
  $('#pwToggle').onclick = () => { const p = $('#fPass'); p.type = p.type === 'password' ? 'text' : 'password'; $('#pwToggle').textContent = p.type === 'password' ? 'Göster' : 'Gizle'; };
  $$('#nav a').forEach(a => a.onclick = () => { S.search = ''; $('#search').value = ''; setMode(a.dataset.mode); });
  $('#cats').addEventListener('click', e => {
    const a = e.target.closest('a[data-cat]'); if (!a) return;
    S.cat = a.dataset.cat;
    if (IOS) closeCats();
    $$('#cats a').forEach(x => x.classList.toggle('on', x.dataset.cat === S.cat));
    render();
  });
  $('#catFilter').addEventListener('input', e => { S.catFilter = e.target.value; renderCats(); });
  let st = null;
  $('#search').addEventListener('input', e => {
    clearTimeout(st);
    st = setTimeout(() => { S.search = e.target.value; S.mode === 'fav' ? renderFav() : render(); }, 140);
  });
  $$('#fmtSeg button').forEach(b => b.onclick = () => setFmt(b.dataset.f));
  $('#logoutBtn').onclick = async () => {
    await api.logout(); $('#fPass').value = '';
    $('#app').classList.add('hidden'); $('#login').classList.remove('hidden'); if (!IOS) $('#fPass').focus();
  };

  document.addEventListener('click', e => {
    const fav = e.target.closest('[data-fav]');
    if (fav) { e.stopPropagation(); const [m, id] = fav.dataset.fav.split('|'); toggleFav(m, id, fav); return; }
    const fb = e.target.closest('[data-favbtn]');
    if (fb) { const [m, id] = fb.dataset.favbtn.split('|'); toggleFav(m, id, fb); return; }
    if (e.target.closest('[data-close]')) { closeSheet(); return; }
    if (e.target === $('#sheetWrap')) { closeSheet(); return; }
    const pl = e.target.closest('[data-play]');
    if (pl) { const [m, id] = pl.dataset.play.split('|'); play(m, id); return; }
    const op = e.target.closest('[data-open]');
    if (op) { const [m, id] = op.dataset.open.split('|'); m === 'vod' ? openVod(id) : openSeries(id); return; }
    const ep = e.target.closest('[data-ep]');
    if (ep) {
      const [eid, ext, sid, label] = ep.dataset.ep.split('|');
      if (!IOS) toast(`${label} VLC'de açılıyor`);
      api.play_episode(eid, ext, sid, label).then(async r => { if (!r.ok) toast(r.error, true); else S.recent = await api.get_recent(); });
      return;
    }
    const rc = e.target.closest('[data-recent]');
    if (rc) {
      const [m, id] = rc.dataset.recent.split('|');
      ensure(m).then(() => m === 'live' ? play(m, id) : m === 'vod' ? openVod(id) : openSeries(id))
               .catch(err => toast('Liste alınamadı: ' + err, true));
    }
  });
  $('#catBtn').onclick = () => { $('#app').classList.add('cats-open'); $('#cats').scrollTop = 0; };
  $('#catClose').onclick = closeCats;
  if (IOS) content().addEventListener('scroll', visibleEpg, {passive: true});
  else document.addEventListener('mouseover', e => { const c = e.target.closest('.ch'); if (c) hoverEpg(c); });
  document.addEventListener('keydown', e => {
    if ((e.metaKey || e.ctrlKey) && (e.key === 'k' || e.key === 'f')) { e.preventDefault(); $('#search').focus(); $('#search').select(); }
    if (e.key === 'Escape') {
      if (!$('#sheetWrap').classList.contains('hidden')) closeSheet();
      else if ($('#search').value) { $('#search').value = ''; S.search = ''; S.mode === 'fav' ? renderFav() : render(); }
    }
  });
}

/* ---------------- baslat ---------------- */
function start() { api = window.pywebview.api; bind(); init(); }
if (window.pywebview && window.pywebview.api && window.pywebview.api.get_state) start();
else {
  window.addEventListener('pywebviewready', start);
  /* Tarayicida onizleme: pywebview yoksa ornek veriyle calis */
  setTimeout(() => { if (!api && location.search.includes('demo')) { window.pywebview = {api: window.__demoApi()}; start(); } }, 300);
}

window.__demoApi = () => {
  const names = ['Ulusal 1','Haber 24','Spor 1','Belgesel HD','Sinema Plus','Müzik','Çocuk','Ulusal 2','Haber 2','Spor 2','Yaşam','Ekonomi','Spor 3','Dizi TV','Nostalji','Bilim'];
  const live = []; for (let i = 0; i < 64; i++) live.push([String(100 + i), names[i % 16] + (i >= 16 ? ' ' + (i / 16 | 0) : ''), '', String(1 + i % 5)]);
  const films = ['Gece Yolu','Son Durak','Mavi Saat','Kayıp Şehir','Fırtına','Sessiz Ev','Ufuk','Kırmızı Hat','Derin Su','Ayna'];
  const vod = []; for (let i = 0; i < 60; i++) vod.push([String(500 + i), films[i % 10] + (i >= 10 ? ' ' + (i / 10 | 0) : ''), '', String(10 + i % 3), (5 + (i % 5)).toFixed(1), 1.7e9 + i * 1e5, 'mp4']);
  const ser = []; for (let i = 0; i < 30; i++) ser.push([String(900 + i), 'Dizi ' + (i + 1), '', '20', '7.2', 1.7e9 + i * 1e5, '2025']);
  let favs = {live: ['101'], vod: ['503'], series: []};
  const ok = v => Promise.resolve(v);
  return {
    get_state: () => ok({server: 'http://nexa4k.space:8080', username: 'demo', password: 'x', remember: true, format: 'ts', vlc: true, favorites: favs,
      recent: [{mode: 'live', id: '100', name: 'Ulusal 1', icon: '', t: Date.now() / 1000 - 5000}]}),
    connect: () => ok({ok: true, account: {exp: '12.06.2027', active: '0', max: '1'}}),
    load: m => ok(m === 'live' ? {cats: [['1','Ulusal'],['2','Haber'],['3','Spor'],['4','Belgesel'],['5','Çocuk']], items: live}
      : m === 'vod' ? {cats: [['10','Aksiyon'],['11','Dram'],['12','Komedi']], items: vod} : {cats: [['20','Yerli Dizi']], items: ser}),
    vod_info: () => ok({ok: true, info: {plot: 'Örnek film açıklaması. Gerçek uygulamada sunucudan gelir.', year: '2026', duration: '01:52:00', genre: 'Dram', cast: 'Oyuncu A, Oyuncu B', director: 'Yönetmen X', backdrop: ''}}),
    series_info: () => ok({ok: true, info: {plot: 'Örnek dizi özeti.', year: '2025', genre: 'Dram', cast: 'Oyuncu A'},
      seasons: [1, 2].map(s => ({season: String(s), episodes: [1, 2, 3, 4].map(e => ({id: s * 100 + e + '', num: String(e), title: 'Bölüm ' + e, ext: 'mp4', img: '', dur: '45 dk', plot: 'Bölüm özeti.'}))}))}),
    short_epg: () => ok([{title: 'Akşam haberleri'}]),
    play: () => ok({ok: true}), play_episode: () => ok({ok: true}), get_recent: () => ok([{mode: 'live', id: '100', name: 'Ulusal 1', icon: '', t: Date.now() / 1000}]),
    toggle_favorite: (m, id) => { const l = favs[m]; const i = l.indexOf(id); i >= 0 ? l.splice(i, 1) : l.unshift(id); return ok({on: i < 0, favorites: favs}); },
    set_format: f => ok(f), logout: () => ok(true),
  };
};
