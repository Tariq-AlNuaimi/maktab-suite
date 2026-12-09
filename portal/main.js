(function () {
  "use strict";

  var T = {
    ar: {
      skip: "تخطَّ إلى التطبيقات",
      signin: "تسجيل الدخول",
      openApps: "افتح تطبيقاتي",
      browse: "تصفّح التطبيقات",
      sApps: "تطبيق على خادمك",
      sLogin: "حساب لكل التطبيقات",
      sFees: "رسوم تراخيص",
      allApps: "كل التطبيقات",
      search: "بحث",
      searchPh: "ابحث عن تطبيق…",
      noResults: "لا توجد تطبيقات مطابقة.",
      builtOn:
        "مبني على مشاريع مفتوحة المصدر — الأسماء والعلامات التجارية تعود لأصحابها.",
      source: "الشيفرة المصدرية والتراخيص",
      open: "فتح",
      download: "تنزيل",
      poweredBy: "يعمل بـ",
      apps: function (n) {
        return n + " تطبيق";
      },
      other: "English",
    },
    en: {
      skip: "Skip to apps",
      signin: "Sign in",
      openApps: "Open my apps",
      browse: "Browse apps",
      sApps: "apps on your server",
      sLogin: "account for every app",
      sFees: "licence fees",
      allApps: "All apps",
      search: "Search",
      searchPh: "Search apps…",
      noResults: "No apps match your search.",
      builtOn:
        "Built on open-source projects — names and trademarks belong to their owners.",
      source: "Source code & licences",
      open: "Open",
      download: "Download",
      poweredBy: "Powered by",
      apps: function (n) {
        return n === 1 ? "1 app" : n + " apps";
      },
      other: "العربية",
    },
  };

  // Portal lives on DOMAIN (or www.DOMAIN); apps live on <sub>.DOMAIN.
  var host = location.hostname.replace(/^www\./, "");
  var base = location.protocol + "//";
  function appUrl(a) {
    return a.href || base + a.sub + "." + host + (a.path || "/");
  }
  var authUrl = base + "auth." + host + "/";

  var saved = null;
  try {
    saved = localStorage.getItem("lang");
  } catch (e) {
    saved = null;
  }
  var state = { lang: saved || "ar", cat: "all", q: "" };
  var grid = document.getElementById("grid");
  var tabs = document.getElementById("tabs");
  var empty = document.getElementById("empty");
  var count = document.getElementById("count");
  var q = document.getElementById("q");

  var signin = document.getElementById("signin");
  signin.href = authUrl;
  // Signed in already? Show the person's name (it opens their account) instead.
  if (window.fetch && location.protocol === "https:") {
    fetch(authUrl + "api/v3/core/users/me/", { credentials: "include" })
      .then(function (r) {
        return r.ok ? r.json() : null;
      })
      .then(function (me) {
        if (!me || !me.user || !me.user.username) return;
        signin.removeAttribute("data-i18n");
        signin.textContent = me.user.name || me.user.username;
        signin.href = authUrl + "if/user/?settings#/settings";
        signin.classList.add("signed-in");
      })
      .catch(function () {
        /* not signed in, or sign-in service unreachable: keep the button */
      });
  }
  if (window.BRAND.sourceUrl)
    document.getElementById("source-link").href = window.BRAND.sourceUrl;
  document.getElementById("open-library").href = "#apps";
  // apps that run on your server (desktop downloads and web games are links)
  document.getElementById("stat-apps").textContent = String(
    window.APPS.filter(function (a) {
      return !a.href;
    }).length,
  );

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  function renderTabs() {
    tabs.textContent = "";
    window.CATEGORIES.forEach(function (c) {
      var b = el("button", "tab", c[state.lang]);
      b.type = "button";
      b.setAttribute("role", "tab");
      b.setAttribute("aria-selected", String(c.id === state.cat));
      b.addEventListener("click", function () {
        state.cat = c.id;
        renderTabs();
        renderGrid();
      });
      tabs.appendChild(b);
    });
  }

  function matches(a) {
    if (state.cat !== "all" && a.cat !== state.cat) return false;
    if (!state.q) return true;
    var hay = (
      a.ar.join(" ") +
      " " +
      a.en.join(" ") +
      " " +
      a.engine
    ).toLowerCase();
    return hay.indexOf(state.q) !== -1;
  }

  function renderGrid() {
    var t = T[state.lang];
    grid.textContent = "";
    var shown = window.APPS.filter(matches);
    shown.forEach(function (a) {
      var li = el("li");
      var card = el("a", "card");
      card.href = appUrl(a);
      card.target = "_blank";
      card.rel = "noopener";
      var icon = el(
        "span",
        "icon",
        a[state.lang][0].replace(/^ال/, "").charAt(0),
      );
      icon.setAttribute("data-cat", a.cat);
      icon.setAttribute("aria-hidden", "true");
      var body = el("span", "card-body");
      body.appendChild(el("span", "card-title", a[state.lang][0]));
      body.appendChild(el("span", "card-desc", a[state.lang][1]));
      var meta = el("span", "card-meta");
      meta.appendChild(el("span", "", t.poweredBy + " " + a.engine));
      meta.appendChild(el("span", "lic", a.license));
      body.appendChild(meta);
      card.appendChild(icon);
      card.appendChild(body);
      card.appendChild(
        el("span", "card-cta", a.href && !a.web ? t.download : t.open),
      );
      li.appendChild(card);
      grid.appendChild(li);
    });
    empty.hidden = shown.length !== 0;
    count.textContent = t.apps(shown.length);
  }

  function applyLang() {
    var t = T[state.lang];
    document.documentElement.lang = state.lang;
    document.documentElement.dir = state.lang === "ar" ? "rtl" : "ltr";
    document.querySelectorAll("[data-i18n]").forEach(function (n) {
      var v = t[n.getAttribute("data-i18n")];
      if (typeof v === "string") n.textContent = v;
    });
    document.querySelectorAll("[data-i18n-placeholder]").forEach(function (n) {
      n.placeholder = t[n.getAttribute("data-i18n-placeholder")];
    });
    document.querySelectorAll("[data-brand]").forEach(function (n) {
      n.textContent = window.BRAND[n.getAttribute("data-brand")][state.lang];
    });
    document.title = window.BRAND.name[state.lang];
    document.getElementById("lang-toggle").textContent = t.other;
    // Shared with every app, so the Maktab bar speaks the same language there.
    document.cookie =
      "maktab_lang=" +
      state.lang +
      "; Domain=" +
      host +
      "; Path=/; Max-Age=31536000; SameSite=Lax" +
      (location.protocol === "https:" ? "; Secure" : "");
    renderTabs();
    renderGrid();
  }

  document.getElementById("lang-toggle").addEventListener("click", function () {
    state.lang = state.lang === "ar" ? "en" : "ar";
    try {
      localStorage.setItem("lang", state.lang);
    } catch (e) {
      /* storage unavailable: language just is not remembered */
    }
    applyLang();
  });
  q.addEventListener("input", function () {
    state.q = q.value.trim().toLowerCase();
    renderGrid();
  });

  applyLang();
})();
