// The Maktab bar: lifts the bar out of <body> (see bar.css) and makes its menus behave.
(() => {
  const bar = document.getElementById("maktab-bar");
  if (!bar) return;
  if (window.top !== window.self) {
    bar.remove();
    return;
  }
  document.documentElement.appendChild(bar);

  // The language chosen on the Maktab home page (a cookie shared by all the apps).
  if (/(?:^|;\s*)maktab_lang=en(?:;|$)/.test(document.cookie)) {
    bar.lang = "en";
    bar.dir = "ltr";
  }

  const menus = [...bar.querySelectorAll("details.mk-menu")];
  const closeAll = (except) =>
    menus.forEach((m) => m !== except && m.removeAttribute("open"));
  menus.forEach((m) =>
    m.addEventListener("toggle", () => m.open && closeAll(m)),
  );
  document.addEventListener("click", (e) => {
    if (!bar.contains(e.target)) closeAll();
  });
  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    const open = menus.find((m) => m.open);
    if (open) {
      open.removeAttribute("open");
      open.querySelector("summary").focus();
    }
  });
})();
