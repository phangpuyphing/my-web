var STATE = { all: [], cat: "all", q: "", sig: "", lastSync: null };

var el = function (id) { return document.getElementById(id); };
var grid = el("grid"), chips = el("chips"), search = el("search");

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
  return 'loadstring(game:HttpGet("' + resolveUrl(s.raw) + '"))()';
}

function card(s) {
  var initial = (s.name || "?").trim().charAt(0).toUpperCase();
  var tags = (s.tags || []).map(function (t) { return '<span class="tag">' + t + '</span>'; }).join("");
  var media = s.image
    ? '<div class="thumb"><img src="' + resolveUrl(s.image) + '" alt="' + (s.game || "") + '" loading="lazy" /></div>'
    : "";
  var gameEl = s.gameUrl
    ? '<a class="game" href="' + s.gameUrl + '" target="_blank" rel="noopener">' + (s.game || "—") + ' ↗</a>'
    : '<div class="game">' + (s.game || "—") + '</div>';

  var a = document.createElement("article");
  a.className = "card";
  a.innerHTML =
    media +
    '<div class="card-top"><div class="icon">' + initial + '</div>' +
      '<div><h3>' + s.name + '</h3>' + gameEl + '</div></div>' +
    '<p>' + (s.description || "") + '</p>' +
    '<div class="tags">' + tags + '</div>' +
    '<div class="card-foot"><span class="ver">v' + (s.version || "1.0") + ' · ' + timeAgo(s.updated) + '</span>' +
      '<button class="btn primary">Salin</button></div>';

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
    copyText(loaderFor(s)).then(function () { toast("Loadstring disalin"); });
  });
  a.addEventListener("click", function () { openModal(s); });
  return a;
}

function visible() {
  var q = STATE.q.toLowerCase();
  return STATE.all.filter(function (s) {
    var okCat = STATE.cat === "all" || (s.category || "").toLowerCase() === STATE.cat;
    if (!okCat) return false;
    if (!q) return true;
    var hay = [s.name, s.game, s.description, (s.tags || []).join(" "), s.category].join(" ").toLowerCase();
    return hay.indexOf(q) !== -1;
  });
}

function render() {
  var list = visible();
  grid.innerHTML = "";
  list.forEach(function (s) { grid.appendChild(card(s)); });
  el("empty").hidden = list.length > 0;
  el("count").textContent = STATE.all.length;

  var cats = {};
  STATE.all.forEach(function (s) { if (s.category) cats[s.category] = 1; });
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
}

function openModal(s) {
  el("mTitle").textContent = s.name;
  el("mMeta").textContent = (s.game || "—") + " · v" + (s.version || "1.0") + " · diperbarui " + timeAgo(s.updated);
  el("mGame").href = s.gameUrl || "#";
  el("mCode").textContent = "memuat…";
  el("modal").hidden = false;
  el("mCopy").onclick = function () {
    copyText(loaderFor(s)).then(function () { toast("Loadstring disalin"); });
  };
  fetch(resolveUrl(s.raw), { cache: "no-store" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.text(); })
    .then(function (t) { el("mCode").textContent = t; })
    .catch(function () { el("mCode").textContent = "-- gagal memuat script dari " + resolveUrl(s.raw); });
}

function closeModal() { el("modal").hidden = true; }

el("modalClose").addEventListener("click", closeModal);
el("modal").addEventListener("click", function (e) { if (e.target === el("modal")) closeModal(); });
document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeModal(); });

search.addEventListener("input", function () { STATE.q = search.value; render(); });

function load(initial) {
  return fetch("scripts.json?t=" + Date.now(), { cache: "no-store" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(function (data) {
      var scripts = data.scripts || [];
      var sig = JSON.stringify(scripts);
      var changed = sig !== STATE.sig;
      STATE.sig = sig;
      STATE.all = scripts;
      STATE.lastSync = new Date();
      el("synced").textContent = "baru saja";
      el("status").textContent = scripts.length + " script";
      if (changed || initial) render();
      if (!initial && changed) toast("Daftar script diperbarui");
    })
    .catch(function () {
      el("status").textContent = "gagal memuat";
      if (initial) {
        grid.innerHTML = "";
        el("empty").hidden = false;
      }
    });
}

load(true);
setInterval(function () { load(false); }, 45000);

var nav = document.querySelector(".nav");
window.addEventListener("scroll", function () {
  nav.classList.toggle("scrolled", window.scrollY > 6);
}, { passive: true });
