#!/usr/bin/env python3
"""Generate the Maktab bar: config/traefik/bar.html and portal/_maktab/bar-apps.css.

The gateway plugin (plugins-local/.../maktabbar) adds bar.html to every app page.
Edit the APPS list below, then run:  python3 config/traefik/make-bar.py
Icons are from Lucide (ISC licence), simplified.
"""
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent

ICONS = {
    "folder": '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>',
    "doc": '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4M16 13H8M16 17H8M10 9H8"/>',
    "cal": '<rect width="18" height="18" x="3" y="4" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>',
    "users": '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
    "mail": '<rect width="20" height="16" x="2" y="4" rx="2"/><path d="m22 7-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"/>',
    "video": '<path d="m16 13 5.2 3.5a.5.5 0 0 0 .8-.4V7.9a.5.5 0 0 0-.8-.4L16 10.5"/><rect x="2" y="6" width="14" height="12" rx="2"/>',
    "chat": '<path d="M7.9 20A9 9 0 1 0 4 16.1L2 22Z"/>',
    "sign": '<path d="M12 20h9"/><path d="M16.4 3.6a1 1 0 0 1 3 3L7.4 18.6a2 2 0 0 1-.9.5l-2.9.8a.5.5 0 0 1-.6-.6l.8-2.9a2 2 0 0 1 .5-.9z"/>',
    "tasks": '<path d="m9 11 3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/>',
    "book": '<path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2zM22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/>',
    "survey": '<rect width="8" height="4" x="8" y="2" rx="1"/><path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2M12 11h4M12 16h4M8 11h.01M8 16h.01"/>',
    "table": '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M3 9h18M3 15h18M9 3v18"/>',
    "pdf": '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4M9 15h6"/>',
    "flow": '<rect width="8" height="8" x="3" y="3" rx="2"/><path d="M7 11v4a2 2 0 0 0 2 2h4"/><rect width="8" height="8" x="13" y="13" rx="2"/>',
    "board": '<path d="M2 3h20M21 3v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V3M7 21l5-5 5 5"/>',
    "erp": '<rect width="20" height="14" x="2" y="7" rx="2"/><path d="M16 21V5a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16"/>',
    "help": '<path d="M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a9 9 0 0 1 18 0v7a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3"/>',
    "design": '<path d="M12 22a10 10 0 1 1 10-10c0 3-2.5 4-5 4h-2a2 2 0 0 0-1 3.7c.4.4.4 1.3-.2 1.9-.5.3-1.1.4-1.8.4z"/><circle cx="7.5" cy="11" r="1"/><circle cx="11" cy="7" r="1"/><circle cx="16" cy="9" r="1"/>',
    "ai": '<path d="M12 3l1.9 5.8 5.8 1.9-5.8 1.9L12 18.4l-1.9-5.8-5.8-1.9 5.8-1.9zM19 16l.8 2.2L22 19l-2.2.8L19 22l-.8-2.2L16 19l2.2-.8z"/>',
    "code": '<path d="m16 18 6-6-6-6M8 6l-6 6 6 6"/>',
    "user": '<circle cx="12" cy="8" r="5"/><path d="M20 21a8 8 0 0 0-16 0"/>',
}

# id, bundle, sub-domain, path, icon, colour, Arabic name, English name
APPS = [
    ("drive", "office", "cloud", "/apps/files/", "folder", "#2457c5", "الملفات", "Drive"),
    ("calendar", "office", "cloud", "/apps/calendar/", "cal", "#c8102e", "التقويم", "Calendar"),
    ("contacts", "office", "cloud", "/apps/contacts/", "users", "#0b7a4b", "جهات الاتصال", "Contacts"),
    ("mail", "comms", "mail", "/", "mail", "#d9480f", "البريد", "Mail"),
    ("meet", "comms", "meet", "/", "video", "#0b5d3b", "الاجتماعات", "Meet"),
    ("chat", "comms", "chat", "/", "chat", "#6b3fa0", "المحادثة", "Chat"),
    ("sign", "comms", "sign", "/", "sign", "#7a4a21", "التوقيع", "Sign"),
    ("tasks", "productivity", "tasks", "/", "tasks", "#1971c2", "المهام", "Tasks"),
    ("wiki", "productivity", "wiki", "/", "book", "#2b8a3e", "الويكي", "Wiki"),
    ("survey", "productivity", "survey", "/admin/", "survey", "#e8590c", "الاستبيانات", "Surveys"),
    ("records", "office", "records", "/", "table", "#0c8599", "السجلات", "Records"),
    ("pdf", "office", "pdf", "/", "pdf", "#c92a2a", "أدوات PDF", "PDF tools"),
    ("diagrams", "office", "diagrams", "/", "flow", "#f08c00", "المخططات", "Diagrams"),
    ("whiteboard", "office", "whiteboard", "/", "board", "#5f3dc4", "السبورة", "Whiteboard"),
    ("erp", "business", "erp", "/odoo", "erp", "#714b67", "الأعمال", "Business"),
    ("helpdesk", "business", "helpdesk", "/", "help", "#1c7ed6", "الدعم الفني", "Help desk"),
    ("design", "creative", "design", "/", "design", "#343a40", "التصميم", "Design"),
    ("ai", "ai", "ai", "/", "ai", "#087f5b", "المساعد", "Assistant"),
    ("git", "dev", "git", "/", "code", "#495057", "البرمجة", "Code"),
]

GRID = (
    '<svg class="mk-i" viewBox="0 0 24 24" aria-hidden="true"><g class="mk-dots">'
    + "".join(f'<circle cx="{x}" cy="{y}" r="2"/>' for y in (5, 12, 19) for x in (5, 12, 19))
    + "</g></svg>"
)


def icon(name: str) -> str:
    return f'<svg class="mk-i" viewBox="0 0 24 24" aria-hidden="true">{ICONS[name]}</svg>'


def label(ar: str, en: str) -> str:
    return f'<span class="mk-ar">{ar}</span><span class="mk-en" lang="en">{en}</span>'


def main() -> None:
    mark = (ROOT / "portal/_maktab/mark.svg").read_text().strip()
    mark = mark.replace("<svg ", '<svg class="mk-mark" aria-hidden="true" ', 1)
    tiles = "\n".join(
        f'<!--bundle:{bundle}--><a class="mk-tile" data-id="{i}" href="https://{sub}.{{{{DOMAIN}}}}{path}">'
        f'<span class="mk-ic">{icon(ic)}</span>{label(ar, en)}</a><!--/bundle-->'
        for (i, bundle, sub, path, ic, _c, ar, en) in APPS
    )
    html = f"""<!-- Maktab bar: added to every app page by the gateway (config/traefik/plugins-local).
     Generated by config/traefik/make-bar.py: edit that file and re-run it. -->
<link rel="stylesheet" href="/_maktab/bar.css">
<link rel="stylesheet" href="/_maktab/bar-apps.css">
<div id="maktab-bar" lang="ar" dir="rtl" data-app="{{{{APP}}}}" role="navigation" aria-label="Maktab">
<a class="mk-home" href="https://{{{{DOMAIN}}}}/">{mark}<span class="mk-name">{label("مكتب", "Maktab")}</span></a>
<span class="mk-fill"></span>
<details class="mk-menu mk-apps"><summary title="التطبيقات · Apps">{GRID}<span class="mk-sr">{label("التطبيقات", "Apps")}</span></summary>
<div class="mk-panel"><div class="mk-grid">
{tiles}
</div><a class="mk-all" href="https://{{{{DOMAIN}}}}/#apps">{label("كل التطبيقات", "All apps")}</a></div></details>
<details class="mk-menu mk-user"><summary title="حسابي · My account">{icon("user")}<span class="mk-sr">{label("حسابي", "My account")}</span></summary>
<div class="mk-panel mk-list">
<a href="https://auth.{{{{DOMAIN}}}}/if/user/?settings#/settings">{label("الحساب وكلمة المرور", "Account and password")}</a>
<a href="https://{{{{DOMAIN}}}}/">{label("الصفحة الرئيسية", "Home")}</a>
<a href="https://auth.{{{{DOMAIN}}}}/if/flow/default-invalidation-flow/">{label("تسجيل الخروج", "Sign out")}</a>
</div></details>
</div>
<script src="/_maktab/bar.js" defer></script>
"""
    (HERE / "bar.html").write_text(html)

    css = ["/* Generated by config/traefik/make-bar.py. App colours and the current-app mark. */"]
    for (i, *_rest) in APPS:
        colour = _rest[4]
        css.append(f'#maktab-bar .mk-tile[data-id="{i}"] .mk-ic {{ background: {colour}; }}')
    seen = []
    for (i, _b, sub, *_r) in APPS:
        if sub not in seen:
            seen.append(sub)
            first = next(a[0] for a in APPS if a[2] == sub)
            css.append(f'#maktab-bar[data-app="{sub}"] .mk-tile[data-id="{first}"] {{ background: var(--mk-current); }}')
    (ROOT / "portal/_maktab/bar-apps.css").write_text("\n".join(css) + "\n")


if __name__ == "__main__":
    main()
