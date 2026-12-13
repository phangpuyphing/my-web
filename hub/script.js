var STATE = { all: [], type: "all", cat: "all", q: "", sig: "" };

var el = function (id) { return document.getElementById(id); };
var grid = el("grid"), chips = el("chips"), search = el("search"), tabs = el("tabs");

var TYPE_LABEL = { script: "Script", ugc: "UGC" };

function timeAgo(iso) {
  if (!iso) return "—";
  var d = new Date(iso);
  if (isNaN(d.getTime())) return "—";
  var s = Math.max(1, Math.floor((Date.now() - d.getTime()) / 1000));
  if (s < 60) return "baru saja";
  var m = Math.floor(s / 60);
  if (m < 60) return m + " menit lalu";
  var h = Math.floor(m / 60);
  if (h < 24) return h + " jam lalu";
  var day = Math.floor(h / 24);
  if (day < 30) return day + " hari lalu";
  return d.toLocaleDateString("id-ID", { day: "numeric", month: "short", year: "numeric" });
}

function resolveUrl(u) {
  if (!u) return "";
  if (/^https?:\/\//i.test(u)) return u;
  return new URL(u, location.href).href;
}

function toast(msg) {
  var t = el("toast");
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(function () { t.hidden = true; }, 1900);
}

function copyText(text) {
  if (navigator.clipboard && window.isSecureContext) return navigator.clipboard.writeText(text);
  var ta = document.createElement("textarea");
  ta.value = text; ta.style.position = "fixed"; ta.style.opacity = "0";
  document.body.appendChild(ta); ta.select();
  document.execCommand("copy"); document.body.removeChild(ta);
  return Promise.resolve();
}

function loaderFor(s) {
  if (window.HUB_AUTH) return HUB_AUTH.loaderFor(s);
  return 'loadstring(game:HttpGet("' + resolveUrl(s.raw) + '"))()';
}

function copyLoader(s) {
  if (!canUse(s)) { openPayment(s); return; }
  var p = (window.HUB_AUTH && HUB_AUTH.loaderForAsync)
    ? HUB_AUTH.loaderForAsync(s)
    : Promise.resolve(loaderFor(s));
  p.then(function (code) {
    return copyText(code);
  }).then(function () {
    toast("Script disalin");
  }).catch(function (err) {
    toast("Gagal: " + (err && err.message ? err.message : err));
  });
}

function isFreeNow(s) {
  if (!s) return false;
  var now = Date.now();
  var from = s.freeFrom ? Date.parse(s.freeFrom) : NaN;
  var until = s.freeUntil ? Date.parse(s.freeUntil) : NaN;
  if (!isNaN(from) && now < from) return false;
  if (!isNaN(until) && now <= until) return true;
  return false;
}

function canUse(s) {
  if (!s.paid) return true;
  if (isFreeNow(s)) return true;
  if (window.HUB_AUTH) return HUB_AUTH.hasAccess(s);
  return false;
}

function pad2(n) { return String(n).padStart(2, "0"); }

function formatRemaining(ms) {
  var s = Math.max(0, Math.floor(ms / 1000));
  var d = Math.floor(s / 86400); s %= 86400;
  var h = Math.floor(s / 3600); s %= 3600;
  var m = Math.floor(s / 60);
  var sec = s % 60;
  return (d > 0 ? d + "h " : "") + pad2(h) + ":" + pad2(m) + ":" + pad2(sec);
}

function updateFreeCountdowns() {
  var expired = false;
  document.querySelectorAll(".free-countdown").forEach(function (el) {
    var until = Date.parse(el.getAttribute("data-until"));
    if (isNaN(until)) return;
    var ms = until - Date.now();
    var card = el.closest(".card");
    var sid = card ? card.getAttribute("data-sid") : null;
    var script = sid ? STATE.all.filter(function (x) { return x.id === sid; })[0] : null;
    if (ms <= 0) {
      expired = true;
      var btn = card ? card.querySelector(".btn") : null;
      if (script && canUse(script)) {
        el.textContent = "";
        el.style.display = "none";
        if (btn) {
          btn.textContent = script.chapters && script.chapters.length ? "Pilih Chapter" : "Salin";
          btn.className = "btn primary";
        }
      } else {
        el.textContent = "GRATIS BERAKHIR";
        if (btn) {
          btn.textContent = "Payment";
          btn.className = "btn pay";
        }
      }
    } else {
      el.textContent = "GRATIS " + formatRemaining(ms) + " LAGI";
    }
  });
  if (expired && !window.__freeExpiredReload) {
    window.__freeExpiredReload = true;
    setTimeout(function () { window.__freeExpiredReload = false; }, 5000);
    load(false);
  }
}

function fmtPrice(s) {
  if (s.price == null || s.price === "") return "";
  var n = Number(s.price);
  if (isNaN(n)) return String(s.price);
  return "Rp " + n.toLocaleString("id-ID");
}

function paymentUrl(s) {
  var cfg = window.HUB_CONFIG || {};
  var num = cfg.WHATSAPP || "6285640935762";
  var price = fmtPrice(s);
  var msg = (cfg.PAYMENT_MESSAGE || "Halo admin, saya mau beli script: ") + (s.name || s.id) + (price ? " (" + price + ")" : "");
  return "https://wa.me/" + num + "?text=" + encodeURIComponent(msg);
}

function openPayment(s) {
  window.open(paymentUrl(s), "_blank", "noopener");
}

function typeOf(s) {
  return (s.type || "script").toLowerCase() === "ugc" ? "ugc" : "script";
}

function card(s) {
  var initial = (s.name || "?").trim().charAt(0).toUpperCase();
  var type = typeOf(s);
  var tags = (s.tags || []).map(function (t) { return '<span class="tag">' + t + '</span>'; }).join("");
  var media = s.image
    ? '<div class="thumb"><img src="' + resolveUrl(s.image) + '" alt="' + (s.game || "") + '" loading="lazy" /></div>'
    : "";
  var gameEl = s.gameUrl
    ? '<a class="game" href="' + s.gameUrl + '" target="_blank" rel="noopener">' + (s.game || "—") + ' ↗</a>'
    : '<div class="game">' + (s.game || "—") + '</div>';

  var hasChap = Array.isArray(s.chapters) && s.chapters.length > 0;
  var locked = !canUse(s);
  var btnLabel = locked ? "Payment" : (hasChap ? "Pilih Chapter" : "Salin");
  var btnClass = locked ? "btn pay" : "btn primary";
  var freeNow = isFreeNow(s);
  var freeBadge = (freeNow && s.freeUntil)
    ? '<span class="tag free-countdown" data-until="' + s.freeUntil + '"></span>'
    : "";
  var priceLabel = s.paid ? (freeNow ? "GRATIS" : fmtPrice(s)) : "";
  var a = document.createElement("article");
  a.className = "card";
  a.setAttribute("data-sid", s.id);
  a.innerHTML =
    media +
    '<div class="card-top"><div class="icon">' + initial + '</div>' +
      '<div><h3>' + s.name + '</h3>' + gameEl + '</div></div>' +
    '<div class="tags"><span class="type-badge ' + type + '">' + TYPE_LABEL[type] + '</span>' + (s.paid ? (freeNow ? '<span class="tag free">FREE</span>' : '<span class="tag paid">PAID</span>') : '') + (s.hidden && window.HUB_AUTH && HUB_AUTH.isAdmin && HUB_AUTH.isAdmin() ? '<span class="tag" style="background:#7a4a00;color:#ffd28a">HIDDEN</span>' : '') + freeBadge + tags + '</div>' +
    '<p>' + (s.description || "") + '</p>' +
    '<div class="card-foot"><span class="ver">v' + (s.version || "1.0") + ' · ' + timeAgo(s.updated) + '</span>' +
      (priceLabel ? '<span class="price">' + priceLabel + '</span>' : '') +
      '<button class="' + btnClass + '">' + btnLabel + '</button></div>';

  var img = a.querySelector(".thumb img");
  if (img) {
    img.addEventListener("error", function () {
      var t = a.querySelector(".thumb");
      if (t) t.classList.add("missing");
    });
  }
  var gl = a.querySelector("a.game");
  if (gl) gl.addEventListener("click", function (e) { e.stopPropagation(); });

  a.querySelector(".btn").addEventListener("click", function (e) {
    e.stopPropagation();
    if (!canUse(s)) { openPayment(s); return; }
    copyLoader(s);
  });
  a.addEventListener("click", function () { openModal(s); });
  return a;
}

function inType(s) {
  return STATE.type === "all" || typeOf(s) === STATE.type;
}

function visible() {
  var q = STATE.q.toLowerCase();
  return STATE.all.filter(function (s) {
    if (!inType(s)) return false;
    if (STATE.cat !== "all" && (s.category || "").toLowerCase() !== STATE.cat) return false;
    if (!q) return true;
    var hay = [s.name, s.game, s.description, (s.tags || []).join(" "), s.category].join(" ").toLowerCase();
    return hay.indexOf(q) !== -1;
  });
}

function renderTabs() {
  var counts = { all: STATE.all.length, script: 0, ugc: 0 };
  STATE.all.forEach(function (s) { counts[typeOf(s)]++; });
  tabs.querySelectorAll(".tab").forEach(function (b) {
    var t = b.getAttribute("data-type");
    b.classList.toggle("active", t === STATE.type);
    var c = b.querySelector("[data-count]");
    if (c) c.textContent = counts[t];
  });
}

function render() {
  var list = visible();
  grid.innerHTML = "";
  list.forEach(function (s) { grid.appendChild(card(s)); });

  var empty = el("empty");
  empty.hidden = list.length > 0;
  if (list.length === 0) {
    empty.querySelector("p").textContent = STATE.type === "ugc" ? "Belum ada entri UGC." : "Tidak ada hasil.";
    empty.querySelector("span").textContent = STATE.type === "ugc"
      ? "Tambahkan entri dengan \"type\": \"ugc\" di scripts.json."
      : "Coba kata kunci lain atau pilih kategori “Semua”.";
  }

  el("count").textContent = STATE.all.length;

  var pool = STATE.all.filter(inType);
  var cats = {};
  pool.forEach(function (s) { if (s.category) cats[s.category] = 1; });
  el("cats").textContent = Object.keys(cats).length;

  chips.innerHTML = "";
  var all = document.createElement("button");
  all.className = "chip" + (STATE.cat === "all" ? " active" : "");
  all.textContent = "Semua";
  all.addEventListener("click", function () { STATE.cat = "all"; render(); });
  chips.appendChild(all);
  Object.keys(cats).sort().forEach(function (c) {
    var b = document.createElement("button");
    b.className = "chip" + (STATE.cat === c.toLowerCase() ? " active" : "");
    b.textContent = c;
    b.addEventListener("click", function () { STATE.cat = c.toLowerCase(); render(); });
    chips.appendChild(b);
  });

  renderTabs();
}

function escHtml(t) {
  return String(t == null ? "" : t).replace(/[&<>"]/g, function (c) {
    return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
  });
}

function openModal(s) {
  el("mTitle").textContent = s.name;
  el("mMeta").textContent = (s.game || "—") + " · " + TYPE_LABEL[typeOf(s)] + " · v" + (s.version || "1.0") + " · diperbarui " + timeAgo(s.updated);

  var game = el("mGame");
  if (s.gameUrl) {
    game.href = s.gameUrl;
    game.hidden = false;
  } else {
    game.href = "#";
    game.hidden = true;
  }

  var parts = [];
  if (s.description) {
    parts.push('<p class="m-desc">' + escHtml(s.description) + '</p>');
  }
  var feats = s.features || [];
  if (feats.length) {
    parts.push('<h4>Fitur</h4><ul>' + feats.map(function (f) {
      return '<li>' + escHtml(f) + '</li>';
    }).join('') + '</ul>');
  }
  var notes = s.notes || [];
  if (notes.length) {
    parts.push('<h4>Catatan</h4><ul class="notes">' + notes.map(function (n) {
      return '<li>' + escHtml(n) + '</li>';
    }).join('') + '</ul>');
  }
  var locked = !canUse(s);
  if (locked) {
    parts.unshift('<p class="lock-note">🔒 Script ini berbayar' + (fmtPrice(s) ? ' — <b>' + fmtPrice(s) + '</b>' : '') + '. Klik Payment untuk membeli via WhatsApp, lalu admin akan memberi akses ke akunmu.</p>');
  }
  if (s.paid) {
    parts.push('<p class="share-warn">⚠️ Script ini berbayar dan hanya untuk akun yang sudah membeli. Dilarang membagikan link/script ke orang lain — mohon hargai admin.</p>');
  }
  var chapters = Array.isArray(s.chapters) ? s.chapters : [];
  if (chapters.length) {
    parts.push('<h4>Pilih Chapter</h4><div class="chap-list">' + chapters.map(function (ch, i) {
      return '<button class="chap-btn" data-i="' + i + '">' + escHtml(ch.name || ("Chapter " + (i + 1))) + '</button>';
    }).join('') + '</div>');
  }
  el("mInfo").innerHTML = parts.join('');
  el("mInfo").querySelectorAll(".chap-btn").forEach(function (b) {
    b.addEventListener("click", function () {
      if (!canUse(s)) { openPayment(s); return; }
      var ch = chapters[parseInt(b.getAttribute("data-i"), 10)];
      if (!ch) return;
      copyText('loadstring(game:HttpGet("' + resolveUrl(ch.raw) + '"))()').then(function () {
        toast("Script " + (ch.name || "chapter") + " disalin");
      });
    });
  });

  el("modal").hidden = false;
  el("mCopy").textContent = locked ? "Payment" : "Salin script";
  el("mCopy").className = locked ? "btn pay" : "btn primary";
  el("mCopy").onclick = function () {
    if (!canUse(s)) { openPayment(s); return; }
    copyLoader(s);
  };
}

function closeModal() { el("modal").hidden = true; }

el("modalClose").addEventListener("click", closeModal);
el("modal").addEventListener("click", function (e) { if (e.target === el("modal")) closeModal(); });
document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeModal(); });

search.addEventListener("input", function () { STATE.q = search.value; render(); });

tabs.addEventListener("click", function (e) {
  var b = e.target.closest(".tab");
  if (!b) return;
  STATE.type = b.getAttribute("data-type");
  STATE.cat = "all";
  try {
    var u = new URL(location.href);
    if (STATE.type === "all") u.searchParams.delete("type");
    else u.searchParams.set("type", STATE.type);
    history.replaceState(null, "", u);
  } catch (err) {}
  render();
});

var params = new URLSearchParams(location.search);
var startType = params.get("type");
STATE.type = startType === "script" || startType === "ugc" ? startType : "all";

function applyOverrides(scripts, overrides) {
  var map = {};
  (overrides || []).forEach(function (o) { map[o.script_id] = o; });
  return scripts.map(function (s) {
    s.hidden = !!s.hidden;
    var o = map[s.id];
    if (o) {
      if (o.price != null) s.price = o.price;
      if (o.free_from !== undefined) s.freeFrom = o.free_from;
      if (o.free_until !== undefined) s.freeUntil = o.free_until;
      if (o.hidden === true) s.hidden = true;
    }
    return s;
  });
}

function load(initial) {
  return fetch("scripts.json?t=" + Date.now(), { cache: "no-store" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(function (data) {
      var scripts = data.scripts || [];
      var p = (window.HUB_AUTH && HUB_AUTH.listOverrides)
        ? HUB_AUTH.listOverrides().catch(function () { return { data: [] }; })
        : Promise.resolve({ data: [] });
      return p.then(function (or) {
        var overrides = (or && or.data) || [];
        scripts = applyOverrides(scripts, overrides);
        window.HUB_SCRIPTS_ALL = scripts;
        var isAdmin = !!(window.HUB_AUTH && HUB_AUTH.isAdmin && HUB_AUTH.isAdmin());
        var visible = scripts.filter(function (s) { return !s.hidden || isAdmin; });
        var sig = JSON.stringify(visible);
        var changed = sig !== STATE.sig;
        STATE.sig = sig;
        STATE.all = visible;
        el("synced").textContent = "baru saja";
        el("status").textContent = visible.length + " script";
        if (changed || initial) render();
        if (!initial && changed) toast("Daftar script diperbarui");
      });
    })
    .catch(function () {
      el("status").textContent = "gagal memuat";
      if (initial) {
        grid.innerHTML = "";
        el("empty").hidden = false;
      }
    });
}

el("refresh").addEventListener("click", function () { load(true); });

load(true);
setInterval(function () { load(false); }, 45000);
setInterval(updateFreeCountdowns, 1000);
updateFreeCountdowns();

var nav = document.querySelector(".nav");
window.addEventListener("scroll", function () {
  nav.classList.toggle("scrolled", window.scrollY > 6);
}, { passive: true });


window.HUB_SCRIPTS = function () { return window.HUB_SCRIPTS_ALL || STATE.all; };
window.HUB_RELOAD = function () { load(false); };
window.HUB_TOAST = toast;
if (window.HUB_AUTH) {
  HUB_AUTH.onChange(function () {
    load(false);
  });
}
