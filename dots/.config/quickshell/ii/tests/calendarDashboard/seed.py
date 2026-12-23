"""Seed a Dashboard sandbox profile: config, palette (design tokens), todo.json,
study.json and khal events for today. Usage: seed.py <light|dark> <profile> <demo|empty>"""
import json
import subprocess
import sys
from datetime import datetime, timedelta
from pathlib import Path

variant, profile, seed = sys.argv[1:]
profile = Path(profile)
config = profile / "config"
state = profile / "state"
repo = Path(__file__).resolve().parents[2]
dark = variant == "dark"
theme = "blue-dark" if dark else "blue-light"

tokens = json.loads(Path("/home/pedro/Downloads/calendar-dashboard-handoff/source/ds-tokens.json").read_text()) \
    if Path("/home/pedro/Downloads/calendar-dashboard-handoff/source/ds-tokens.json").exists() else None
tok = {t["name"]: t["value"][theme] for t in tokens["color"]["tokens"]} if tokens else {}

def t(name, fallback):
    return tok.get(name, fallback)

palette = {
    "darkmode": dark,
    "background": t("bg", "#f3f9fe"), "surface": t("bg", "#f3f9fe"),
    "surface_container_lowest": t("bg", "#f3f9fe"),
    "surface_container_low": t("l1", "#ebf4fc"), "surface_container": t("l2", "#e1eefa"),
    "surface_container_high": t("hi", "#dceaf6"), "surface_container_highest": t("hst", "#d5e4f1"),
    "on_background": t("tx", "#121a21"), "on_surface": t("tx", "#121a21"),
    "on_surface_variant": t("sub", "#42505c"), "outline": t("sub", "#42505c"), "outline_variant": t("ol", "#b3c8db"),
    "primary": t("p", "#2f628c"), "on_primary": t("onp", "#ffffff"),
    "primary_container": t("pc", "#cde5ff"), "on_primary_container": t("onpc", "#001d32"),
    "secondary_container": t("sc", "#d3e4f6"), "on_secondary_container": t("onsc", "#0c1d2a"),
    "tertiary": t("t", "#6a5778"), "on_tertiary": t("ont", "#ffffff"),
    "tertiary_container": t("tc", "#f2daff"), "on_tertiary_container": t("ontc", "#251431"),
    "error": t("er", "#ba1a1a"), "error_container": t("erc", "#ffdad6"),
}

fonts = dict.fromkeys(["main", "numbers", "title", "iconNerd", "monospace", "reading", "expressive"], "Google Sans Flex")
options = {
    "appearance": {"roundingValue": 24, "sharpMode": False, "animationMultiplier": 0.1, "fonts": fonts,
                   "transparency": {"enable": False}},
    "calendar": {"locale": "pt-BR", "holidays": {"enable": False, "showInMonthView": False},
                 "timetable": {"defaultCalendar": "sandbox", "imports": {"enable": False,
                     "gmailIcs": {"enable": False}, "outlook": {"enable": False, "icsAttachments": {"enable": False}}}}},
    "time": {"format": "hh:mm", "firstDayOfWeek": 0},
    "todo": {"provider": "local"},
    "bar": {"sizes": {"height": 40, "width": 40}, "tooltips": {"enableTooltips": False}},
    "dock": {"height": 48},
    "interactions": {"scrolling": {}},
    "search": {"appearance": {"accentPanels": False}},
    "language": {"ui": "pt_BR"},
    "clockApp": {"bedtime": {"enable": True, "time": "23:30", "windDownMinutes": 30, "days": [True] * 5 + [False, True]}},
}
(config / "illogical-impulse").mkdir(parents=True, exist_ok=True)
(config / "illogical-impulse/config.json").write_text(json.dumps(options))
(state / "quickshell/user/generated").mkdir(parents=True, exist_ok=True)
(state / "quickshell/user/generated/colors.json").write_text(json.dumps(palette))
(state / "quickshell/user/apps").mkdir(parents=True, exist_ok=True)
(state / "quickshell/user/apps/calendar.json").write_text(json.dumps({"view": "week", "section": "dashboard"}))

now = datetime.now()
today = now.date()
def day(offset):
    return (today + timedelta(days=offset)).isoformat()

if seed == "empty":
    (state / "quickshell/user/todo.json").write_text("[]")
    sys.exit(0)

tasks = [
    ("t_cap3", "Escrever capítulo 3 do TCC", day(0), False),
    ("t_lista4", "Lista 4 de Cálculo II", day(-1), False),
    ("t_artigos", "Revisar referências do artigo", day(0), False),
    ("t_dados", "Coletar dados do experimento", day(2), False),
    ("t_slides", "Preparar slides da defesa", day(5), False),
    ("t_quimica", "Relatório de Física III", day(1), False),
    ("t_email", "Responder orientador", day(0), True),
    ("t_banca", "Confirmar banca", day(9), False),
    ("t_leitura", "Ler capítulo 7 do Stewart", None, False),
    ("t_lista2", "Lista 2 — Limites", day(-10), True),
    ("t_lista3", "Lista 3 — Derivadas", day(-6), True),
    ("t_lista5", "Lista 5 — Integrais por partes", day(0), False),
    ("t_series", "Revisão de Séries", day(4), False),
]
todo = []
for tid, content, due, done in tasks:
    todo.append({"id": tid, "content": content, "done": done, "hasDate": due is not None,
                 "date": due or "", "dueDate": due or "", "notes": "", "priority": 0, "tags": []})
(state / "quickshell/user/todo.json").write_text(json.dumps(todo, ensure_ascii=False))

def iso(dt):
    return dt.isoformat(timespec="seconds")

log = {}
for i in range(1, 40):
    d = (today - timedelta(days=i)).isoformat()
    if i % 5 != 3:
        log[d] = "done"
log2 = {(today - timedelta(days=i)).isoformat(): "done" for i in range(0, 20) if i % 3 != 1}
created = iso(now - timedelta(days=60))
study = {
    "version": 1,
    "ui": {"tasksView": "board", "boardId": "b_tcc"},
    "boards": [
        {"id": "b_tcc", "name": "TCC", "spaceId": "s_tcc", "createdAt": created,
         "columns": [{"id": "todo", "name": ""}, {"id": "doing", "name": ""}, {"id": "review", "name": ""}, {"id": "done", "name": ""}],
         "order": {"todo": ["t_slides", "t_banca"], "doing": ["t_cap3", "t_dados"], "review": ["t_artigos"], "done": ["t_email"]}},
        {"id": "b_calc", "name": "Cálculo II", "spaceId": "s_calc", "createdAt": created,
         "columns": [{"id": "todo", "name": ""}, {"id": "doing", "name": ""}, {"id": "review", "name": ""}, {"id": "done", "name": ""}],
         "order": {"todo": ["t_lista4"], "doing": [], "review": [], "done": []}},
    ],
    "taskMeta": {
        "t_cap3": {"status": "doing", "boardId": "b_tcc", "spaceId": "s_tcc", "label": "Escrita",
                   "subtasks": [{"id": "st1", "text": "Introdução", "done": True}, {"id": "st2", "text": "Método", "done": True}, {"id": "st3", "text": "Resultados", "done": False}]},
        "t_dados": {"status": "doing", "boardId": "b_tcc", "spaceId": "s_tcc", "label": "Pesquisa"},
        "t_artigos": {"status": "review", "boardId": "b_tcc", "spaceId": "s_tcc", "label": "Leitura"},
        "t_slides": {"status": "todo", "boardId": "b_tcc", "spaceId": "s_tcc", "label": "Defesa"},
        "t_banca": {"status": "todo", "boardId": "b_tcc", "spaceId": "s_tcc"},
        "t_email": {"status": "done", "boardId": "b_tcc", "spaceId": "s_tcc"},
        "t_lista4": {"status": "todo", "boardId": "b_calc", "spaceId": "s_calc", "label": "Lista"},
    },
    "spaces": [
        {"id": "s_tcc", "name": "TCC", "icon": "school", "shape": "Sunny", "createdAt": created,
         "description": "Trabalho de conclusão de curso", "milestone": {"title": "Entrega do TCC", "at": iso(now + timedelta(days=7)), "kind": "deadline"},
         "steps": [{"id": "p1", "title": "Responder orientador", "taskId": "t_email"}, {"id": "p2", "title": "Revisão", "taskId": "t_artigos"},
                   {"id": "p3", "title": "Capítulo 3", "taskId": "t_cap3"}, {"id": "p4", "title": "Defesa", "taskId": "t_slides"}],
         "folder": "", "archived": False},
        {"id": "s_calc", "name": "Cálculo II", "icon": "functions", "shape": "Cookie7Sided", "createdAt": created,
         "description": "", "milestone": {"title": "Prova 2", "at": iso(now.replace(hour=8, minute=0, second=0, microsecond=0) + timedelta(days=7)), "kind": "exam", "location": "Sala A3", "durationMin": 120},
         "steps": [{"id": "c1", "title": "Limites", "taskId": "t_lista2"}, {"id": "c2", "title": "Derivadas", "taskId": "t_lista3"},
                   {"id": "c3", "title": "Integrais", "taskId": "t_lista5"}, {"id": "c4", "title": "Séries", "taskId": "t_series", "eventKey": "uid:ii-dash-series"},
                   {"id": "c5", "title": "Simulado", "due": day(6)}],
         "folder": str(profile / "Faculdade/Cálculo II"), "pinnedFiles": [str(profile / "Faculdade/Cálculo II/Listas/Lista5.pdf")],
         "hoursGoal": 15, "archived": False},
        {"id": "s_fis", "name": "Física III", "icon": "science", "shape": "Clover4Leaf", "createdAt": created,
         "description": "", "milestone": {"title": "Seminário", "at": iso(now + timedelta(days=20)), "kind": "seminar"},
"folder": "", "archived": False},
    ],
    "habits": [
        {"id": "h_estudo", "name": "Estudar 2h", "icon": "menu_book", "shape": "Cookie7Sided", "createdAt": created,
         "schedule": {"byDay": ["MO", "TU", "WE", "TH", "FR", "SA", "SU"], "time": "08:00"}, "automations": {"calendar": True, "pomodoro": True}, "log": log, "archived": False},
        {"id": "h_corrida", "name": "Correr", "icon": "directions_run", "shape": "Clover4Leaf", "createdAt": created,
         "schedule": {"byDay": ["MO", "WE", "FR"], "time": "06:30"}, "automations": {"calendar": True, "reminderMin": 10}, "log": log2, "archived": False},
        {"id": "h_leitura", "name": "Ler 20 páginas", "icon": "auto_stories", "shape": "Burst", "createdAt": created,
         "schedule": {"byDay": ["MO", "TU", "WE", "TH", "FR", "SA", "SU"], "time": "", "durationMin": 50}, "automations": {"pomodoro": True}, "log": log2, "archived": False},
        {"id": "h_agua", "name": "Beber água", "icon": "water_drop", "shape": "Circle", "createdAt": created,
         "schedule": {"byDay": ["MO", "TU", "WE", "TH", "FR", "SA", "SU"], "time": ""}, "automations": {}, "log": log, "archived": False},
    ],
    "labels": {"email:me@x|m1": "Prof. Andrade — Conteúdo da P2 e horário"},
    "links": [
        {"a": {"type": "task", "id": "t_cap3"}, "b": {"type": "space", "id": "s_tcc"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-aula"}, "b": {"type": "space", "id": "s_calc"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-aula-old"}, "b": {"type": "space", "id": "s_calc"}, "createdAt": created},
        {"a": {"type": "email", "id": "me@x|m1"}, "b": {"type": "space", "id": "s_calc"}, "createdAt": created},
        {"a": {"type": "file", "id": str(profile / "Faculdade/Cálculo II/Listas/Lista5.pdf")}, "b": {"type": "task", "id": "t_lista5"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-orient"}, "b": {"type": "space", "id": "s_tcc"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-orient"}, "b": {"type": "task", "id": "t_cap3"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-orient"}, "b": {"type": "note", "id": "notes/tcc.md"}, "createdAt": created},
        {"a": {"type": "event", "id": "uid:ii-dash-orient"}, "b": {"type": "file", "id": "/tmp/capitulo3.pdf"}, "createdAt": created},
    ],
    "focusSessions": [{"at": iso(now - timedelta(days=d)), "minutes": 25, "label": "Cálculo II", "link": {"type": "space", "id": "s_calc"}} for d in range(1, 12)],
}
(state / "quickshell/user/study.json").write_text(json.dumps(study, ensure_ascii=False, indent=1))

# Events: one ~90 min from now and two later today.
store = profile / "store"
store.mkdir(exist_ok=True)
def ics(uid, summary, start, minutes, location=""):
    fmt = "%Y%m%dT%H%M%S"
    end = start + timedelta(minutes=minutes)
    body = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//ii//sandbox//EN", "BEGIN:VEVENT", f"UID:{uid}",
            f"DTSTAMP:{now.strftime(fmt)}", f"DTSTART:{start.strftime(fmt)}", f"DTEND:{end.strftime(fmt)}",
            f"SUMMARY:{summary}"] + ([f"LOCATION:{location}"] if location else []) + ["END:VEVENT", "END:VCALENDAR", ""]
    (store / f"{uid}.ics").write_text("\r\n".join(body))
base = now.replace(second=0, microsecond=0)
if seed != "free":
    ics("ii-dash-orient", "Reunião com orientador", base + timedelta(minutes=96), 60, "Sala 204")
    ics("ii-dash-seminar", "Seminário de Física III", base + timedelta(minutes=240), 90, "Auditório")
    ics("ii-dash-gym", "Academia", base + timedelta(minutes=330), 60)
    ics("ii-dash-aula", "Aula", (base + timedelta(days=1)).replace(hour=14, minute=0), 100, "Sala B12")
    ics("ii-dash-aula-old", "Aula de exercícios", (base - timedelta(days=3)).replace(hour=14, minute=0), 120, "Sala B12")
    ics("ii-dash-series", "Revisão de Séries", (base + timedelta(days=4)).replace(hour=18, minute=0), 50)
folder = profile / "Faculdade/Cálculo II"
for sub, names in {"Listas": ["Lista4.pdf", "Lista5.pdf", "gabarito.pdf"], "Slides": ["aula1.pdf", "aula2.pdf"]}.items():
    (folder / sub).mkdir(parents=True, exist_ok=True)
    for name in names:
        (folder / sub / name).write_bytes(b"%PDF-1.4\n")


# People & dates, the phone's contacts and a stand-in for the shell's IPC.
def in_days(offset, year=None):
    date = today + timedelta(days=offset)
    return f"{date.year if year is None else year}-{date.month:02d}-{date.day:02d}"


people = ["Ana Ribeiro", "Bruno Costa", "Clara Nunes", "Davi Martins", "Elisa Prado", "Fábio Lima", "Gabi Souza", "Heitor Alves"]
contacts = [{"id": str(i + 1), "displayName": name, "birthday": None, "phones": [{"value": f"+55 11 90000-000{i}"}],
             "emails": [], "photo": ""} for i, name in enumerate(people)]
soon = today + timedelta(days=12)
contacts[2]["birthday"] = {"year": 1998, "month": soon.month, "day": soon.day}
dates = [
    {"id": "d1", "kind": "birthday", "title": "Ana Ribeiro", "date": in_days(4, 1996), "yearly": True, "contactId": "1", "remind": [0, 7], "notes": "Gosta de plantas"},
    {"id": "d2", "kind": "anniversary", "title": "Namoro", "date": in_days(23, 2021), "yearly": True, "contactId": "", "remind": [0, 1], "notes": ""},
    {"id": "d3", "kind": "countdown", "title": "Viagem para o Chile", "date": in_days(58), "yearly": False, "contactId": "", "remind": [0], "notes": ""},
    {"id": "d4", "kind": "celebration", "title": "Formatura da Elisa", "date": in_days(0), "yearly": False, "contactId": "5", "remind": [0], "notes": ""},
    {"id": "d5", "kind": "countdown", "title": "Show no parque", "date": in_days(-9), "yearly": False, "contactId": "", "remind": [0], "notes": ""},
]
(state / "quickshell/user/special-dates.json").write_text(json.dumps({"version": 1, "dates": dates}, ensure_ascii=False))
(state / "quickshell/user/iilink").mkdir(parents=True, exist_ok=True)
(state / "quickshell/user/iilink/contacts.json").write_text(json.dumps({"hash": "x", "list": contacts}, ensure_ascii=False))
late = [-20, 12, None, -5, 48, 95, -31, 5, -12, 22, -8, -2, 64, None]
snapshot = {
    "screen": {"enabled": True, "hours": [900, 0, 0, 0, 0, 0, 0, 600, 2100, 3200, 3500, 2900, 1300, 700] + [0] * 10, "average": 18300,
               "apps": [{"name": "Zen Browser", "icon": "firefox", "seconds": 6900}, {"name": "kitty", "icon": "kitty", "seconds": 4300}, {"name": "Obsidian", "icon": "", "seconds": 1500}],
               "limits": [{"name": "YouTube", "used": 2900, "budget": 3600, "state": "warn"}]},
    "pause": {"minutes": 34, "interval": 50}, "water": {"glasses": 5, "goal": 8},
    "nights": [{"night": day(i - 14), "lastActive": 0 if m is None else 1000 * int((datetime.combine(today, datetime.min.time()) + timedelta(days=i - 14, hours=23, minutes=30 + m)).timestamp()),
                "lateMinutes": m or 0, "estimated": i == 3, "onTime": m is not None and m <= 5, "applies": m is not None} for i, m in enumerate(late)],
    "vitals": {"steps": 6412, "stepGoal": 8000, "sleepMinutes": 412},
}
fake = profile / "bin/qs"
fake.parent.mkdir(exist_ok=True)
fake.write_text("#!/bin/sh\ncase \"$*\" in *'wellbeing snapshot') cat <<'EOF'\n" + json.dumps(snapshot) + "\nEOF\n;; esac\n")
fake.chmod(0o755)
