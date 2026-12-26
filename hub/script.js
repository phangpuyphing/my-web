var STATE = { all: [], catalog: null, type: "all", cat: "all", q: "", sort: "updated", page: 1, loaded: false };
var PAGE_SIZE = 12;
var OVERRIDE_KEY = "ipuyhub_overrides_v1";
var $ = function (id) { return document.getElementById(id); };
var TYPE_LABEL = { script: "Script", ugc: "UGC", event: "Event" };

function esc(v) {
  return String(v == null ? "" : v).replace(/[&<>"]/g, function (c) {
    return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
  });
}

function rupiah(n) {
  var num = Number(n) || 0;
  return "Rp " + num.toLocaleString("id-ID");
}

// Mobile webview sering tidak punya navigator.clipboard; fallback textarea + execCommand.
function legacyCopy(text) {
  return new Promise(function (resolve, reject) {
    try {
      var ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.top = "-1000px";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.focus();
      ta.select();
      if (ta.setSelectionRange) ta.setSelectionRange(0, text.length);
      var ok = document.execCommand("copy");
      document.body.removeChild(ta);
      if (ok) resolve(); else reject(new Error("copy gagal"));
    } catch (e) { reject(e); }
  });
}

function copyText(text) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    return navigator.clipboard.writeText(text).catch(function () { return legacyCopy(text); });
  }
  return legacyCopy(text);
}

function fmtDate(iso) {
  if (!iso) return "—";
  var d = new Date(iso);
  if (isNaN(d.getTime())) return "—";
  return d.toLocaleDateString("id-ID", { day: "numeric", month: "short", year: "numeric" });
}

function resolveUrl(u) {
  if (!u) return "";
  if (/^https?:\/\//i.test(u)) return u;
  return new URL(u, location.href).href;
}

function toast(msg, kind) {
  var t = $("toast");
  if (!t) return;
  t.textContent = msg;
  t.className = "toast" + (kind ? " " + kind : "");
  t.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(function () { t.hidden = true; }, 2800);
}

function readOverrides() {
  try {
    var raw = localStorage.getItem(OVERRIDE_KEY);
    var data = raw ? JSON.parse(raw) : {};
    return data && typeof data === "object" ? data : {};
  } catch (e) { return {}; }
}

function writeOverrides(data) {
  try {
    if (data && Object.keys(data).length) localStorage.setItem(OVERRIDE_KEY, JSON.stringify(data));
    else localStorage.removeItem(OVERRIDE_KEY);
  } catch (e) {}
}

function applyOverrides(list) {
  var local = readOverrides();
  var remote = (STATE.remote && STATE.remote) || {};
  var base = STATE.catalog || list || [];
  // Always rebuild from the catalog snapshot: removing an override must restore defaults.
  return base.map(function (src) {
    var s = Object.assign({}, src);
    var a = local[s.id] || {};
    var b = remote[s.id] || {};
    // Server row first, local browser preview on top.
    if (b.price != null && b.price !== "") s.price = Number(b.price) || 0;
    if (typeof b.hidden === "boolean") s.hidden = b.hidden;
    if (typeof b.paid === "boolean") s.paid = b.paid;
    if (b.free_from) s.freeFrom = b.free_from; else delete s.freeFrom;
    if (b.free_until) s.freeUntil = b.free_until; else delete s.freeUntil;
    if (b.file) s.file = b.file;
    if (a.price != null && a.price !== "") s.price = Number(a.price) || 0;
    if (typeof a.paid === "boolean") s.paid = a.paid;
    if (typeof a.hidden === "boolean") s.hidden = a.hidden;
    if (a.freeFrom) s.freeFrom = a.freeFrom; else if (a.freeFrom === null) delete s.freeFrom;
    if (a.freeUntil) s.freeUntil = a.freeUntil; else if (a.freeUntil === null) delete s.freeUntil;
    return s;
  });
}

function visibleScripts() {
  return STATE.all.filter(function (s) { return !s.hidden; });
}

function loadRemoteOverrides() {
  var api = window.HUB_AUTH;
  if (!api || !api.listOverrides) return Promise.resolve();
  return api.listOverrides().then(function (res) {
    var rows = res && Array.isArray(res.data) ? res.data : [];
    var map = {};
    rows.forEach(function (row) {
      if (!row || !row.script_id) return;
      var paid;
      if (typeof row.paid === "boolean") paid = row.paid;
      else if (row.price != null && row.price !== "") paid = Number(row.price) > 0;
      map[row.script_id] = {
        price: row.price == null ? undefined : row.price,
        paid: paid,
        hidden: !!row.hidden,
        file: row.file || undefined,
        free_from: row.free_from || undefined,
        free_until: row.free_until || undefined
      };
    });
    // Local preview entries are only valid while their server row exists.
    if (res && !res.fallback) {
      var local = readOverrides();
      var pruned = false;
      Object.keys(local).forEach(function (id) {
        if (!map[id]) { delete local[id]; pruned = true; }
      });
      if (pruned) writeOverrides(local);
    }
    STATE.remote = map;
    STATE.all = applyOverrides(STATE.all);
    buildChips();
    updateHeroStats();
    render();
  }).catch(function () {});
}

function normalize(list) {
  return list.map(function (s) {
    var copy = {};
    Object.keys(s).forEach(function (k) { copy[k] = s[k]; });
    copy.type = copy.type || "script";
    copy.tags = Array.isArray(copy.tags) ? copy.tags : [];
    copy.features = Array.isArray(copy.features) ? copy.features : [];
    copy.notes = Array.isArray(copy.notes) ? copy.notes : [];
    copy.ugcItems = Array.isArray(copy.ugcItems) ? copy.ugcItems : [];
    copy.ugcAssets = Array.isArray(copy.ugcAssets) ? copy.ugcAssets : [];
    copy.ugcLabel = copy.ugcLabel || "";
    if (!("ugcCount" in copy)) copy.ugcCount = copy.type === "ugc" ? null : 0;
    copy.ugcCount = copy.ugcCount === null || copy.ugcCount === undefined ? null : Number(copy.ugcCount) || 0;
    copy.map = copy.map || ("assets/maps/" + copy.id + ".svg");
    return copy;
  });
}

function hasAccess(s) {
  if (!s.paid) return true;
  if (window.HUB_AUTH && HUB_AUTH.isAdmin && HUB_AUTH.isAdmin()) return true;
  return !!(window.HUB_AUTH && HUB_AUTH.hasAccess && HUB_AUTH.hasAccess(s));
}

function ugcCountText(s) {
  if (s.ugcCount === null) return "Multi UGC";
  if (s.ugcCount > 0) return s.ugcCount + " UGC";
  return "Alur Fitur";
}

function hasUgcInfo(s) {
  return s.ugcCount === null || s.ugcCount > 0 || s.type === "ugc" || s.type === "event";
}

/* ---------- UGC STOCK ---------- */

var STOCK_TTL = 120000;
var STOCK_CACHE_KEY = "ipuyhub_stock_v1";
var STOCK_INFLIGHT = {};
var DETAIL_UGC_TOKEN = 0;
var DETAIL_ACCESS_SEQ = 0;

function readStockCache() {
  try {
    var raw = sessionStorage.getItem(STOCK_CACHE_KEY);
    var data = raw ? JSON.parse(raw) : {};
    return data && typeof data === "object" ? data : {};
  } catch (e) { return {}; }
}

function writeStockCache(map) {
  try { sessionStorage.setItem(STOCK_CACHE_KEY, JSON.stringify(map)); } catch (e) {}
}

function stockCacheGet(id) {
  var hit = readStockCache()[id];
  if (!hit || !hit.d) return null;
  if (Date.now() - (hit.t || 0) > STOCK_TTL) return null;
  return hit.d;
}

function stockCacheSet(id, data) {
  var map = readStockCache();
  map[id] = { t: Date.now(), d: data };
  var keys = Object.keys(map);
  if (keys.length > 80) {
    keys.sort(function (a, b) { return (map[a].t || 0) - (map[b].t || 0); });
    keys.slice(0, keys.length - 80).forEach(function (k) { delete map[k]; });
  }
  writeStockCache(map);
}

function stockProxyUrl(id) {
  var cfg = window.HUB_CONFIG || {};
  var base = String(cfg.STOCK_ENDPOINT || "").replace(/\/+$/, "");
  if (base) return base + (base.indexOf("?") === -1 ? "?" : "&") + "id=" + encodeURIComponent(id);
  return "https://r.jina.ai/https://catalog.roblox.com/v1/catalog/items/" + encodeURIComponent(id) + "/details?itemType=Asset";
}

function parseStockPayload(text) {
  var raw = String(text || "").trim();
  var at = raw.indexOf("{");
  if (at > 0) raw = raw.slice(at);
  var d = JSON.parse(raw);
  if (d && d.items && d.items[0]) d = d.items[0];
  if (!d || d.id == null || d.errors) throw new Error("bad stock payload");
  return {
    name: d.name || "",
    left: Number(d.unitsAvailableForConsumption) || 0,
    total: Number(d.totalQuantity) || 0,
    price: Number(d.price) || 0,
    purchasable: !!d.isPurchasable,
    restrictions: Array.isArray(d.itemRestrictions) ? d.itemRestrictions : []
  };
}

function fetchStock(id) {
  var cached = stockCacheGet(id);
  if (cached) return Promise.resolve(cached);
  if (STOCK_INFLIGHT[id]) return STOCK_INFLIGHT[id];
  var p = fetch(stockProxyUrl(id), { headers: { Accept: "application/json, text/plain, */*" } })
    .then(function (r) {
      if (!r.ok) throw new Error("http " + r.status);
      return r.text();
    })
    .then(function (txt) {
      var d = parseStockPayload(txt);
      stockCacheSet(id, d);
      delete STOCK_INFLIGHT[id];
      return d;
    })
    .catch(function (e) {
      delete STOCK_INFLIGHT[id];
      throw e;
    });
  STOCK_INFLIGHT[id] = p;
  return p;
}

function stockView(d) {
  if (!d) return { cls: "wait", text: "Cek stok…" };
  var restricted = (d.restrictions || []).some(function (r) { return /collectible|limited/i.test(r); });
  if (d.total > 0 || restricted) {
    if (d.left <= 0) return { cls: "out", text: d.total > 0 ? "HABIS 0 / " + d.total : "HABIS" };
    if (d.left <= Math.max(1, Math.floor(d.total * 0.1))) return { cls: "low", text: "Sisa " + d.left + " / " + d.total };
    return { cls: "ok", text: "Sisa " + d.left + " / " + d.total };
  }
  if (d.purchasable) return { cls: "free", text: "Non-limited · bebas" };
  return { cls: "free", text: "Non-limited · hadiah" };
}

function renderDetailUgc(s) {
  var panel = $("detailUgc");
  if (!panel) return;
  var show = hasUgcInfo(s) && s.type !== "script";
  panel.hidden = !show;
  if (!show) return;
  $("detailUgcCount").textContent = ugcCountText(s);
  $("detailUgcLabel").textContent = s.ugcLabel || "";
  var list = $("detailUgcItems");
  var rows = (s.ugcAssets && s.ugcAssets.length)
    ? s.ugcAssets
    : (s.ugcItems || []).map(function (it) {
        return { name: String(it).split(" — ")[0].trim(), id: null };
      });
  if (!rows.length) rows = [{ name: s.ugcLabel || "UGC", id: null }];
  DETAIL_UGC_TOKEN += 1;
  var token = DETAIL_UGC_TOKEN;
  var pending = [];
  list.innerHTML = rows.map(function (it, idx) {
    var id = it && it.id ? String(it.id) : "";
    var name = (it && it.name) || "";
    var cached = id ? stockCacheGet(id) : null;
    var view = id ? stockView(cached) : { cls: "dynamic", text: "Cek in-game" };
    if (id && !cached) pending.push(idx);
    return '<li class="ugc-row" data-idx="' + idx + '">' +
      '<b class="ugc-row-name">' + esc(name) + '</b>' +
      '<span class="ugc-stock ' + view.cls + '"' + (cached && cached.name ? ' title="' + esc(cached.name) + '"' : '') + '>' + esc(view.text) + "</span>" +
      "</li>";
  }).join("");
  if (!pending.length) return;
  var next = 0;
  function worker() {
    if (token !== DETAIL_UGC_TOKEN) return;
    if (next >= pending.length) return;
    var idx = pending[next++];
    var it = rows[idx];
    var el = list.querySelector('.ugc-row[data-idx="' + idx + '"] .ugc-stock');
    fetchStock(String(it.id)).then(function (d) {
      if (token !== DETAIL_UGC_TOKEN || !el) return;
      var v = stockView(d);
      el.className = "ugc-stock " + v.cls;
      el.textContent = v.text;
      if (d.name) el.title = d.name + " · " + v.text;
    }).catch(function () {
      if (token !== DETAIL_UGC_TOKEN || !el) return;
      el.className = "ugc-stock err";
      el.textContent = "Stok gagal dimuat";
    }).then(worker);
  }
  var parallel = Math.min(4, pending.length);
  for (var i = 0; i < parallel; i++) worker();
}

function isPromoFree(s) {
  if (!s || !s.paid) return false;
  var api = window.HUB_AUTH;
  return !!(api && api.isFreeNow && api.isFreeNow(s));
}

function primaryLabel(s) {
  if (!s.paid || isPromoFree(s)) return "Ambil";
  return hasAccess(s) ? "Buka" : "Beli";
}

/* ---------- LOAD ---------- */

function load(showSkeleton) {
  var grid = $("grid");
  if (showSkeleton && grid && !STATE.loaded) {
    grid.innerHTML = '<div class="skeleton"></div><div class="skeleton"></div><div class="skeleton"></div><div class="skeleton"></div>';
  }
  return fetch("scripts.json?v=" + Date.now(), { cache: "no-store" })
    .then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.json(); })
    .then(function (data) {
      var list = normalize(Array.isArray(data.scripts) ? data.scripts : []);
      STATE.catalog = list;
      STATE.all = applyOverrides(list);
      STATE.generated = data.generated || "";
      if (window.HUB_SCRIPTS) window.HUB_SCRIPTS.generated = STATE.generated;
      STATE.loaded = true;
      buildChips();
      updateHeroStats();
      render();
      loadRemoteOverrides();
      return STATE.all;
    })
    .catch(function (err) {
      if (grid) grid.innerHTML = "";
      var empty = $("empty");
      if (empty) {
        empty.hidden = false;
        empty.innerHTML = "<b>Katalog gagal dimuat.</b><span>" + esc(err.message || "Coba refresh halaman.") + "</span>";
      }
      var rc = $("resultCount");
      if (rc) rc.textContent = "Tidak bisa membaca scripts.json";
      throw err;
    });
}

function updateHeroStats() {
  var all = visibleScripts();
  var ugc = all.filter(function (s) { return s.type === "ugc" || s.type === "event"; }).length;
  var free = all.filter(function (s) { return !s.paid; }).length;
  if ($("statScripts")) $("statScripts").textContent = all.length;
  if ($("statUgc")) $("statUgc").textContent = ugc;
  if ($("statFree")) $("statFree").textContent = free;
}

function buildChips() {
  var box = $("chips");
  if (!box) return;
  var counts = {};
  visibleScripts().forEach(function (s) { counts[s.category] = (counts[s.category] || 0) + 1; });
  var cats = Object.keys(counts).sort();
  var html = '<button type="button" class="chip' + (STATE.cat === "all" ? " active" : "") + '" data-cat="all">Semua kategori</button>';
  cats.forEach(function (c) {
    html += '<button type="button" class="chip' + (STATE.cat === c ? " active" : "") + '" data-cat="' + esc(c) + '">' + esc(c) + " · " + counts[c] + "</button>";
  });
  box.innerHTML = html;
}

/* ---------- FILTER + RENDER ---------- */

function filtered() {
  var q = STATE.q.trim().toLowerCase();
  var list = visibleScripts().filter(function (s) {
    if (STATE.type !== "all" && s.type !== STATE.type) return false;
    if (STATE.cat !== "all" && s.category !== STATE.cat) return false;
    if (q) {
      var hay = [s.name, s.game, s.description, s.category, s.type, (s.tags || []).join(" "), (s.features || []).join(" ")].join(" ").toLowerCase();
      if (hay.indexOf(q) === -1) return false;
    }
    return true;
  });
  var sort = STATE.sort;
  list.sort(function (a, b) {
    if (sort === "name") return String(a.name).localeCompare(String(b.name), "id");
    if (sort === "price-asc") return (a.paid ? Number(a.price) || 0 : 0) - (b.paid ? Number(b.price) || 0 : 0);
    if (sort === "price-desc") return (b.paid ? Number(b.price) || 0 : 0) - (a.paid ? Number(a.price) || 0 : 0);
    return String(b.updated || "").localeCompare(String(a.updated || ""));
  });
  return list;
}

function cardHtml(s) {
  var free = !s.paid;
  var promo = isPromoFree(s);
  var freeDisplay = free || promo;
  var access = hasAccess(s);
  var tags = (s.tags || []).slice(0, 3);
  var tagHtml = tags.map(function (t) { return '<span class="tag">' + esc(t) + "</span>"; }).join("");
  var priceLabel = freeDisplay ? (promo ? "Gratis Promo" : "Gratis") : rupiah(s.price || 5000);
  var primaryClass = free || access ? "btn-primary" : "btn-primary";
  var statusText = free
    ? "Langsung ambil"
    : promo
      ? "Gratis" + (s.freeUntil ? " s/d " + fmtDate(s.freeUntil) : " sementara")
      : access ? "Akses aktif" : "Bayar via admin";
  var typeLabel = TYPE_LABEL[s.type] || "Script";
  return (
    '<article class="card" data-id="' + esc(s.id) + '">' +
      '<div class="card-media">' +
        '<img class="card-map" loading="lazy" src="' + esc(s.map) + '" alt="UGC Map ' + esc(s.game || s.name) + '" />' +
        '<div class="card-top">' +
          '<span class="badge type-' + esc(s.type) + '">' + esc(typeLabel) + "</span>" +
          '<span class="badge price ' + (freeDisplay ? "free" : "paid") + '">' + esc(priceLabel) + "</span>" +
        "</div>" +
        '<span class="card-map-tag">UGC MAP</span>' +
      "</div>" +
      '<div class="card-body">' +
        '<div class="card-title-row">' +
          '<img class="card-thumb" loading="lazy" src="' + esc(resolveUrl(s.image)) + '" alt="" onerror="this.style.visibility=\'hidden\'" />' +
          "<div><h3>" + esc(s.name) + '</h3><span class="card-game">' + esc(s.game || s.category || "") + "</span></div>" +
        "</div>" +
        '<p class="card-desc">' + esc(s.description || "") + "</p>" +
        '<div class="card-tags">' + (tagHtml || '<span class="tag">Roblox</span>') + "</div>" +
        '<div class="card-meta">' +
          "<span>v" + esc(s.version || "1.0.0") + "</span>" +
          "<span>Update " + esc(fmtDate(s.updated)) + "</span>" +
          "<span>" + esc(s.category || "Utility") + "</span>" +
        "</div>" +
        '<div class="card-foot">' +
          '<div class="price-box"><b class="' + (freeDisplay ? "free" : "") + '">' + esc(priceLabel) + "</b><span>" + esc(statusText) + "</span></div>" +
          '<div class="card-actions">' +
            '<button class="btn btn-ghost" type="button" data-act="detail">Detail</button>' +
            '<button class="btn ' + primaryClass + '" type="button" data-act="primary">' + esc(primaryLabel(s)) + "</button>" +
          "</div>" +
        "</div>" +
      "</div>" +
    "</article>"
  );
}

function render() {
  var grid = $("grid");
  if (!grid) return;
  var list = filtered();
  var total = list.length;
  var pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  if (STATE.page > pages) STATE.page = pages;
  if (STATE.page < 1) STATE.page = 1;
  var start = (STATE.page - 1) * PAGE_SIZE;
  var shown = list.slice(start, start + PAGE_SIZE);
  var rc = $("resultCount");
  if (rc) rc.textContent = total ? ("Menampilkan " + (start + 1) + "–" + (start + shown.length) + " dari " + total + " item") : ("Menampilkan 0 dari " + visibleScripts().length + " item");
  var empty = $("empty");
  if (!total) {
    grid.innerHTML = "";
    if (empty) empty.hidden = false;
  } else {
    if (empty) empty.hidden = true;
    grid.innerHTML = shown.map(cardHtml).join("");
  }
  renderPager(pages);
  document.querySelectorAll("#tabs .tab").forEach(function (b) {
    b.classList.toggle("active", b.getAttribute("data-type") === STATE.type);
  });
  document.querySelectorAll(".nav-links a").forEach(function (a) {
    a.classList.toggle("active", a.getAttribute("data-type-link") === STATE.type);
  });
  document.querySelectorAll("#chips .chip").forEach(function (c) {
    c.classList.toggle("active", c.getAttribute("data-cat") === STATE.cat);
  });
}

function renderPager(pages) {
  var nav = $("pager");
  if (!nav) return;
  if (pages <= 1) { nav.hidden = true; nav.innerHTML = ""; return; }
  nav.hidden = false;
  var cur = STATE.page;
  var nums = [];
  var i;
  for (i = 1; i <= pages; i++) {
    if (i === 1 || i === pages || Math.abs(i - cur) <= 1) nums.push(i);
    else if (nums[nums.length - 1] !== "...") nums.push("...");
  }
  var html = '<button type="button" class="pager-btn pager-nav" data-page="' + (cur - 1) + '"' + (cur <= 1 ? " disabled" : "") + ' aria-label="Halaman sebelumnya">‹ Sebelumnya</button>';
  nums.forEach(function (n) {
    if (n === "...") { html += '<span class="pager-dots">…</span>'; return; }
    html += '<button type="button" class="pager-btn' + (n === cur ? " active" : "") + '" data-page="' + n + '"' + (n === cur ? ' aria-current="page"' : "") + ">" + n + "</button>";
  });
  html += '<button type="button" class="pager-btn pager-nav" data-page="' + (cur + 1) + '"' + (cur >= pages ? " disabled" : "") + ' aria-label="Halaman berikutnya">Berikutnya ›</button>';
  nav.innerHTML = html;
}

function goToPage(page) {
  var pages = Math.max(1, Math.ceil(filtered().length / PAGE_SIZE));
  if (page < 1 || page > pages || page === STATE.page) return;
  STATE.page = page;
  render();
  var anchor = $("resultCount") || $("grid");
  if (anchor) {
    var y = anchor.getBoundingClientRect().top + window.pageYOffset - 120;
    window.scrollTo({ top: y, behavior: "smooth" });
  }
}

function findScript(id) {
  for (var i = 0; i < STATE.all.length; i++) if (STATE.all[i].id === id) return STATE.all[i];
  return null;
}

/* ---------- WHATSAPP + CODE ---------- */

function buyLink(s) {
  var cfg = window.HUB_CONFIG || {};
  var num = String(cfg.WHATSAPP || "").replace(/\D/g, "");
  var msg = (cfg.PAYMENT_MESSAGE || "Halo admin, saya mau beli script: ") + s.name + " (" + s.id + ")";
  return "https://wa.me/" + num + "?text=" + encodeURIComponent(msg);
}

function openDetail(id) {
  var s = findScript(id);
  if (!s) return;
  var free = !s.paid;
  var promo = isPromoFree(s);
  var access = hasAccess(s);
  if (s.paid && !access && window.HUB_AUTH && HUB_AUTH.refreshAccess) {
    var ticket = ++DETAIL_ACCESS_SEQ;
    HUB_AUTH.refreshAccess().then(function () {
      if (ticket !== DETAIL_ACCESS_SEQ) return;
      if ($("detailModal").hidden) return;
      if (hasAccess(s)) openDetail(id);
    });
  }
  var mapImg = $("detailMap");
  var thumbSrc = resolveUrl(s.image || "");
  var mapSrc = resolveUrl(s.map || s.image || "");
  mapImg.onerror = function () {
    mapImg.onerror = null;
    if (thumbSrc && mapImg.getAttribute("data-fb") !== "1") {
      mapImg.setAttribute("data-fb", "1");
      mapImg.src = thumbSrc;
    } else {
      mapImg.style.visibility = "hidden";
    }
  };
  mapImg.removeAttribute("data-fb");
  if (mapSrc) {
    mapImg.style.visibility = "visible";
    mapImg.src = mapSrc;
  } else {
    mapImg.removeAttribute("src");
    mapImg.style.visibility = "hidden";
  }
  mapImg.alt = "UGC Map " + (s.game || s.name);
  var thumbImg = $("detailThumb");
  thumbImg.onerror = function () { thumbImg.style.visibility = "hidden"; };
  thumbImg.style.visibility = thumbSrc ? "visible" : "hidden";
  if (thumbSrc) thumbImg.src = thumbSrc;
  $("detailType").textContent = TYPE_LABEL[s.type] || "Script";
  $("detailType").className = "badge type-" + s.type;
  $("detailPrice").textContent = free ? "Gratis" : promo ? "Gratis Promo" : rupiah(s.price || 5000);
  $("detailPrice").className = "badge price " + (free || promo ? "free" : "paid");
  $("detailMeta").textContent = (s.game || s.category || "") + " · v" + (s.version || "1.0.0") + " · Update " + fmtDate(s.updated);
  $("detailTitle").textContent = s.name;
  $("detailDesc").textContent = s.description || "";
  renderDetailUgc(s);
  var feats = (s.features || []).slice(0, 12);
  $("detailFeatures").innerHTML = feats.length
    ? feats.map(function (f) { return "<li>" + esc(f) + "</li>"; }).join("")
    : "<li>Belum ada daftar fitur.</li>";
  var notes = s.notes && s.notes.length ? s.notes : ["Ikuti panduan pakai di Discord bila ada kendala.", "Simpan script di folder yang aman."];
  $("detailNotes").innerHTML = notes.slice(0, 8).map(function (n) { return "<li>" + esc(n) + "</li>"; }).join("");
  var acts = "";
  if (free || promo || access) {
    acts += '<button class="btn btn-primary btn-lg" type="button" data-detail-act="open">' + (promo && !free ? "Ambil Script" : "Buka Script") + '</button>';
  } else {
    acts += '<a class="btn btn-primary btn-lg" href="' + esc(buyLink(s)) + '" target="_blank" rel="noopener" data-detail-act="buy">Beli via WhatsApp</a>';
  }
  if (s.gameUrl) {
    acts += '<a class="btn btn-outline btn-lg" href="' + esc(s.gameUrl) + '" target="_blank" rel="noopener">Game di Roblox</a>';
  }
  acts += '<button class="btn btn-ghost btn-lg" type="button" data-detail-act="copyid">Salin ID</button>';
  $("detailActions").innerHTML = acts;
  $("detailModal").hidden = false;
  document.body.style.overflow = "hidden";
}

function closeModal(id) {
  var m = $(id);
  if (m) m.hidden = true;
  if (!document.querySelector(".modal:not([hidden])")) document.body.style.overflow = "";
}

function openCode(s) {
  $("codeTitle").textContent = s.name;
  $("codeSub").textContent = s.id + " · v" + (s.version || "1.0.0");
  $("codeModal")._script = s;
  $("codeModal").hidden = false;
  document.body.style.overflow = "hidden";
}

var adTimerHandle = null;

function openScriptNow(s) {
  if (!s || !s.paid) { if (s) startAdGate(s); return; }
  toast("Menyiapkan loader " + s.name + "…");
  var load = window.HUB_AUTH && HUB_AUTH.loaderForAsync
    ? HUB_AUTH.loaderForAsync(s)
    : Promise.resolve(window.HUB_AUTH ? HUB_AUTH.loaderFor(s) : "");
  load.then(function (line) {
    if (!line || !line.trim()) throw new Error("Loader tidak tersedia.");
    closeModal("detailModal");
    openCode(s);
  }).catch(function (err) {
    toast(err.message || "Loader tidak bisa dibuat.", "err");
  });
}

function startAdGate(s) {
  var m = $("adModal");
  if (!m) { toast("Modal sponsor tidak ditemukan.", "err"); return; }
  closeModal("detailModal");
  var cfg = window.HUB_CONFIG || {};
  var links = cfg.AD_LINKS || {};
  var gateLink = String(links[s.id] || "").trim();
  var endpoint = String(cfg.FREE_GATE_ENDPOINT || "").trim();
  var btn = $("adContinue");
  var count = $("adCount");
  var textEl = document.querySelector("#adModal .ad-body p");
  var countWrap = count ? count.parentNode : null;
  var scriptEl = $("adScript");
  var currentLink = "";

  // Popup harus dibuka sinkron di dalam klik; fetch link baru jalan setelahnya.
  var pendingWin = null;
  try { pendingWin = window.open("about:blank", "_blank"); } catch (e) { pendingWin = null; }
  if (pendingWin) {
    try { pendingWin.opener = null; pendingWin.document.title = "Menyiapkan sponsor..."; } catch (e) {}
  }

  if (scriptEl) scriptEl.textContent = s.name + " · v" + (s.version || "1.0.0");
  if (countWrap) countWrap.hidden = true;
  m.hidden = false;
  document.body.style.overflow = "hidden";
  clearInterval(adTimerHandle);
  adTimerHandle = null;

  function closePending() {
    if (pendingWin && !pendingWin.closed) { try { pendingWin.close(); } catch (e) {} }
    pendingWin = null;
  }

  function openGate(url, reuseWin) {
    if (!url) return;
    if (reuseWin && reuseWin && !reuseWin.closed) {
      try { reuseWin.location.href = url; return; } catch (e) {}
    }
    var win = window.open(url, "_blank");
    if (win) { try { win.opener = null; } catch (e) {} }
  }

  function showGate(url) {
    currentLink = url || "";
    var ready = !!currentLink;
    if (textEl) textEl.textContent = ready
      ? "Selesaikan halaman sponsor di tab baru. Setelah selesai, kamu otomatis diarahkan ke halaman loader script ini. Link berlaku 30 menit dan berubah tiap klik."
      : "Link sponsor gagal dibuat. Cek koneksi lalu klik Coba Lagi.";
    btn.disabled = false;
    btn.textContent = ready ? "Buka Sponsor" : "Coba Lagi";
    btn.onclick = function () {
      if (ready && currentLink) { openGate(currentLink, null); return; }
      requestGate();
    };
  }

  function requestGate() {
    btn.disabled = true;
    btn.textContent = "Menyiapkan link sponsor...";
    if (textEl) textEl.textContent = "Membuat link sponsor baru untuk script ini...";
    var fallback = gateLink || "";
    var req = endpoint
      ? fetch(endpoint, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ id: s.id })
        }).then(function (r) {
          if (!r.ok) throw new Error("gate " + r.status);
          return r.json();
        }).then(function (j) {
          if (!j || !j.url) throw new Error("gate empty");
          return String(j.url);
        })
      : Promise.reject(new Error("no endpoint"));
    req.catch(function () { return fallback; }).then(function (url) {
      if (!url) { closePending(); showGate(""); toast("Link sponsor belum tersedia.", "err"); return; }
      var w = pendingWin;
      pendingWin = null;
      showGate(url);
      openGate(url, w);
    });
  }

  requestGate();
}

function openBuy(s) {
  if (!s) return;
  var w = null;
  try { w = window.open(buyLink(s), "_blank", "noopener"); } catch (e) { w = null; }
  if (!w) { try { location.href = buyLink(s); } catch (e) {} }
}

function openScript(id) {
  var s = findScript(id);
  if (!s) return;
  if (!s.paid) { startAdGate(s); return; }
  if (hasAccess(s)) { openScriptNow(s); return; }
  if (window.HUB_AUTH && HUB_AUTH.ensureAccess) {
    toast("Memeriksa akses akun…");
    HUB_AUTH.ensureAccess(s).then(function (ok) {
      if (ok) openScriptNow(s);
      else {
        toast("Akses belum aktif untuk akun ini. Buka detail script untuk cek status.", "err");
        openBuy(s);
      }
    }).catch(function () { openBuy(s); });
    return;
  }
  openBuy(s);
}

/* ---------- EVENTS ---------- */

function bindEvents() {
  var nav = $("nav");
  window.addEventListener("scroll", function () {
    if (nav) nav.classList.toggle("scrolled", window.scrollY > 6);
  }, { passive: true });

  var tabs = $("tabs");
  if (tabs) tabs.addEventListener("click", function (e) {
    var btn = e.target.closest(".tab");
    if (!btn) return;
    STATE.type = btn.getAttribute("data-type") || "all";
    STATE.page = 1;
    render();
  });

  document.querySelectorAll("[data-type-link]").forEach(function (a) {
    a.addEventListener("click", function () {
      STATE.type = a.getAttribute("data-type-link") || "all";
      STATE.page = 1;
      render();
    });
  });

  var chips = $("chips");
  if (chips) chips.addEventListener("click", function (e) {
    var c = e.target.closest(".chip");
    if (!c) return;
    STATE.cat = c.getAttribute("data-cat") || "all";
    STATE.page = 1;
    render();
  });

  var pager = $("pager");
  if (pager) pager.addEventListener("click", function (e) {
    var b = e.target.closest("[data-page]");
    if (!b || b.disabled) return;
    goToPage(parseInt(b.getAttribute("data-page"), 10) || 1);
  });

  var search = $("search");
  if (search) {
    var t;
    search.addEventListener("input", function () {
      clearTimeout(t);
      t = setTimeout(function () { STATE.q = search.value; STATE.page = 1; render(); }, 140);
    });
  }

  var sort = $("sort");
  if (sort) sort.addEventListener("change", function () { STATE.sort = sort.value; STATE.page = 1; render(); });

  var grid = $("grid");
  if (grid) grid.addEventListener("click", function (e) {
    var card = e.target.closest(".card");
    if (!card) return;
    var id = card.getAttribute("data-id");
    var btn = e.target.closest("[data-act]");
    if (!btn) { openDetail(id); return; }
    var act = btn.getAttribute("data-act");
    if (act === "detail") return openDetail(id);
    if (act === "primary") {
      var s = findScript(id);
      if (!s) return;
      openScript(id);
    }
  });

  var detail = $("detailModal");
  if (detail) detail.addEventListener("click", function (e) {
    if (e.target === detail || e.target.hasAttribute("data-close")) return closeModal("detailModal");
    var btn = e.target.closest("[data-detail-act]");
    if (!btn) return;
    var id = detail.getAttribute("data-script") || "";
    var act = btn.getAttribute("data-detail-act");
    var s = detail._script || findScript(id);
    if (!s) return;
    if (act === "open") openScript(s.id);
    if (act === "buy") {
      // Jangan langsung buka WhatsApp: cek ulang VIP/akses dulu supaya akun yang
      // baru diberi role VIP tidak disuruh bayar gara-gara state lama di browser.
      e.preventDefault();
      openScript(s.id);
    }
    if (act === "copyid") {
      copyText(s.id).then(function () { toast("ID disalin: " + s.id, "ok"); })
        .catch(function () { try { window.prompt("Salin ID manual:", s.id); } catch (e) {} });
    }
  });

  var detailScript = null;
  var _openDetail = openDetail;
  openDetail = function (id) {
    _openDetail(id);
    var m = $("detailModal");
    if (m) m._script = findScript(id);
  };

  ["detailClose", "authClose", "adminClose", "codeClose"].forEach(function (id) {
    var b = $(id);
    if (b) b.addEventListener("click", function () {
      var map = { detailClose: "detailModal", authClose: "authModal", adminClose: "adminModal", codeClose: "codeModal" };
      closeModal(map[id]);
    });
  });

  document.querySelectorAll(".modal-backdrop[data-close], [data-close]").forEach(function (el) {
    el.addEventListener("click", function () { closeModal(el.getAttribute("data-close")); });
  });

  var codeLoader = $("codeLoader");
  if (codeLoader) codeLoader.addEventListener("click", function () {
    var modal = $("codeModal");
    var s = modal && modal._script;
    if (!s || !window.HUB_AUTH || !HUB_AUTH.loaderForAsync) return;
    codeLoader.disabled = true;
    HUB_AUTH.loaderForAsync(s).then(function (line) {
      if (!line) throw new Error("Loader tidak tersedia.");
      modal._loader = line;
      return copyText(line).then(function () {
        toast("Loader disalin. Tempel di executor.", "ok");
      }).catch(function () {
        // Clipboard diblokir browser mobile: tampilkan popup salin manual.
        try { window.prompt("Browser blokir clipboard. Salin manual loader ini:", line); } catch (e) {}
        toast("Clipboard diblokir - salin manual dari popup.", "err");
      });
    }).catch(function (err) {
      toast(err.message || "Loader gagal dibuat.", "err");
      if (modal._loader) {
        try { window.prompt("Salin manual loader ini:", modal._loader); } catch (e) {}
      }
    }).then(function () { codeLoader.disabled = false; });
  });

  document.addEventListener("keydown", function (e) {
    if (e.key !== "Escape") return;
    ["detailModal", "authModal", "adminModal", "codeModal"].forEach(function (id) {
      var m = $(id);
      if (m && !m.hidden) closeModal(id);
    });
  });
}

/* ---------- ADMIN BRIDGE ---------- */

window.HUB_SCRIPTS = function () { return STATE.all; };
window.HUB_RELOAD = function () { return load(false); };
window.HUB_TOAST = toast;
window.HUB_OVERRIDES = {
  get: readOverrides,
  set: function (id, patch) {
    var ov = readOverrides();
    ov[id] = Object.assign({}, ov[id] || {}, patch);
    writeOverrides(ov);
    STATE.all = applyOverrides(STATE.all);
    updateHeroStats();
    render();
    return STATE.all;
  },
  clear: function () {
    writeOverrides({});
    return load(false);
  },
  exportJson: function () {
    var out = { generated: STATE.generated || "", scripts: STATE.all.map(function (s) {
      var copy = Object.assign({}, s);
      return copy;
    }) };
    return JSON.stringify(out, null, 4) + "\n";
  }
};

/* ---------- BOOT ---------- */

function boot() {
  if ($("year")) $("year").textContent = String(new Date().getFullYear());
  bindEvents();
  var params = new URLSearchParams(location.search);
  var t = params.get("type");
  if (t && ["script", "ugc", "event"].indexOf(t) !== -1) STATE.type = t;
  load(true).then(function () {
    var openId = params.get("id");
    var openScript = openId ? findScript(openId) : null;
    if (openScript && !openScript.hidden) openDetail(openId);
  }).catch(function () {});
  if (window.HUB_AUTH && HUB_AUTH.onChange) {
    HUB_AUTH.onChange(function () { if (STATE.loaded) render(); });
  }
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
else boot();
