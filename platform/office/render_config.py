#!/usr/bin/env python3
"""Первичная настройка OpenCode и OpenChamber в поде. Пишет только то, чего ещё нет:
  ~/.config/opencode/opencode.jsonc — агент по умолчанию pm, скиллы офиса, базовые разрешения,
                                      провайдер моделей из LLM_* (если задан);
  ~/.config/openchamber/settings.json — проект office в списке проектов (один раз);
  ~/.agents/loops/*.md — расписания мониторинга и финансиста (один раз).
Заказчик дальше меняет всё это в OpenChamber, и повторный запуск пода его правки не трогает.
"""
import base64
import json
import os
import time
from urllib.parse import urlparse

HOME = os.path.expanduser("~")
OFFICE = f"{HOME}/workspaces/office"
OC_CFG = f"{HOME}/.config/opencode/opencode.jsonc"
CHAMBER_DIR = os.environ.get("OPENCHAMBER_DATA_DIR", f"{HOME}/.config/openchamber")
LOOPS = f"{HOME}/.agents/loops"

# Разрешения для всех агентов. Последнее совпадение побеждает, правила агента идут после этих.
# PM (сессия заказчика) → техлид (субагент) → разработчики и тестировщик (субагенты техлида): глубина 2.
# По умолчанию OpenCode допускает 1 — субагент не может вызвать своих субагентов.
SUBAGENT_DEPTH = 2

BASELINE = [
    {"action": "*", "resource": "*", "effect": "allow"},
    {"action": "shell", "resource": "git push*", "effect": "deny"},
    {"action": "shell", "resource": "*/var/run/office*", "effect": "deny"},
    {"action": "read", "resource": "/var/run/office/*", "effect": "deny"},
    {"action": "shell", "resource": "as-role *", "effect": "deny"},
    {"action": "shell", "resource": "host *", "effect": "deny"},
    {"action": "shell", "resource": "ssh *", "effect": "deny"},
    {"action": "shell", "resource": "sudo *", "effect": "deny"},
    {"action": "shell", "resource": "office-deliver*", "effect": "deny"},
    {"action": "shell", "resource": "product-create *", "effect": "deny"},
    {"action": "shell", "resource": "stack-deploy*", "effect": "deny"},
    {"action": "shell", "resource": "pixi *", "effect": "deny"},
    {"action": "subagent", "resource": "*", "effect": "deny"},
    {"action": "edit", "resource": f"{HOME}/.config/*", "effect": "deny"},
    {"action": "edit", "resource": f"{HOME}/.agents/*", "effect": "deny"},
]


def models():
    raw = os.environ.get("LLM_MODELS", "")
    out = []
    for mid in (m.strip() for m in raw.split(",")):
        if mid:
            alias = mid.split("/")[-1].lstrip("~")
            out.append((alias, mid))
    return out


def provider_id():
    host = urlparse(os.environ.get("LLM_BASE_URL", "")).hostname or "llm"
    return host.split(".")[0]


def wanted_providers():
    """Провайдеры из окружения пода: OpenAI-совместимый (LLM_*) и OpenCode Go (ключ из Secret)."""
    out = {}
    if os.environ.get("LLM_BASE_URL") and os.environ.get("LLM_API_KEY") and models():
        out[provider_id()] = {
            "name": provider_id(),
            "env": ["LLM_API_KEY"],
            "package": "@opencode/ai/providers/openai-compatible",
            "settings": {"baseURL": "{env:LLM_BASE_URL}"},
            "models": {
                alias: {
                    "modelID": mid,
                    "name": alias,
                    "capabilities": {"tools": True, "input": ["text"], "output": ["text"]},
                }
                for alias, mid in models()
            },
        }
    if os.environ.get("OPENCODE_GO_API_KEY"):
        out["opencode-go"] = {"settings": {"apiKey": "{env:OPENCODE_GO_API_KEY}"}}
    return out


def default_model():
    if os.environ.get("LLM_DEFAULT_MODEL"):
        return os.environ["LLM_DEFAULT_MODEL"]
    ms = models()
    return f"{provider_id()}/{ms[0][0]}" if ms and os.environ.get("LLM_API_KEY") else None


def configured_model():
    """Модель по умолчанию: из окружения или уже выбранная заказчиком в OpenChamber (opencode.jsonc)."""
    if default_model():
        return default_model()
    try:
        return json.load(open(OC_CFG, encoding="utf-8")).get("model")
    except (OSError, ValueError):
        return None


def merge_baseline(perms):
    """Новые правила платформы — в существующий конфиг, сразу за последним уже имеющимся правилом платформы:
    правила, которые заказчик добавил после них, продолжают действовать (последнее подходящее правило выигрывает)."""
    added, pos = [], -1
    for rule in BASELINE:
        if rule in perms:
            pos = perms.index(rule)
            continue
        pos = pos + 1 if pos >= 0 else len(perms)
        perms.insert(pos, rule)
        added.append(rule)
    return added


def write_opencode_config():
    """Создаёт конфиг, а в существующий только добавляет недостающее: провайдеров и модель по умолчанию.
    Чужие значения (то, что заказчик поменял в OpenChamber) не трогаются."""
    if os.path.exists(OC_CFG):
        try:
            conf = json.load(open(OC_CFG, encoding="utf-8"))
        except ValueError:
            print("opencode.jsonc не JSON (правился вручную) — не трогаю")
            return
        changed = False
        providers = conf.setdefault("providers", {})
        for pid, entry in wanted_providers().items():
            if pid not in providers:
                providers[pid] = entry
                changed = True
                print(f"добавлен провайдер {pid}")
        if "model" not in conf and default_model():
            conf["model"] = default_model()
            changed = True
            print(f"модель по умолчанию: {conf['model']}")
        added = merge_baseline(conf.setdefault("permissions", []))
        if added:
            changed = True
            print("добавлены правила платформы: " + ", ".join(r["resource"] for r in added))
        exp = conf.setdefault("experimental", {})
        if "subagent_depth" not in exp:
            exp["subagent_depth"] = SUBAGENT_DEPTH
            changed = True
            print(f"глубина субагентов: {SUBAGENT_DEPTH}")
        elif exp["subagent_depth"] < SUBAGENT_DEPTH:
            print(f"внимание: experimental.subagent_depth = {exp['subagent_depth']} — техлид не сможет вызвать разработчиков (нужно {SUBAGENT_DEPTH})")
        if not changed:
            print("opencode.jsonc уже настроен — не трогаю")
            return
    else:
        conf = {
            "$schema": "https://opencode.ai/config.json",
            "default_agent": "pm",
            "experimental": {"subagent_depth": SUBAGENT_DEPTH},
            "skills": ["~/.config/opencode/office-skills/skills"],
            "permissions": BASELINE,
        }
        if default_model():
            conf["model"] = default_model()
        if wanted_providers():
            conf["providers"] = wanted_providers()
    os.makedirs(os.path.dirname(OC_CFG), exist_ok=True)
    tmp = OC_CFG + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(conf, f, ensure_ascii=False, indent=2)
    os.replace(tmp, OC_CFG)
    print("записан opencode.jsonc")


def seed_project():
    marker = os.path.join(CHAMBER_DIR, ".office-project-seeded")
    if os.path.exists(marker):
        return
    os.makedirs(CHAMBER_DIR, exist_ok=True)
    path = os.path.join(CHAMBER_DIR, "settings.json")
    settings = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
    pid = "path_" + base64.urlsafe_b64encode(OFFICE.encode()).decode().rstrip("=")
    now = int(time.time() * 1000)
    projects = [p for p in settings.get("projects", []) if isinstance(p, dict)]
    if OFFICE not in [p.get("path") for p in projects]:
        projects.append({"id": pid, "path": OFFICE, "addedAt": now, "lastOpenedAt": now})
    settings["projects"] = projects
    settings.setdefault("activeProjectId", pid)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(settings, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)
    open(marker, "w").close()
    print("проект office добавлен в OpenChamber")


LOOP_DEFS = {
    "monitoring-check.md": ("monitoring-check", "0 */3 * * *", "monitoring",
        "Плановый обход раз в 3 часа. Выполни скилл health-check: узел, поды, ошибки в логах, "
        "задания по расписанию. Нашёл проблему — заведи инцидент по регламенту и передай PM. Итог — коротко."),
    "finance-audit.md": ("finance-weekly-audit", "0 3 * * 1", "finance",
        "Еженедельный аудит расходов. Выполни скилл weekly-audit: ресурсы узла против запросов подов, "
        "простаивающие ресурсы, расход токенов. Отчёт — в knowledge/finance/audits/, итог — PM."),
}


def loop_text(name, cron, agent, prompt, model):
    return (f"---\nname: {name}\nschedule: \"{cron}\"\nenabled: true\nmodel: {model}\n"
            f"agent: {agent}\ntimezone: Europe/Moscow\n---\n{prompt}\n")


def write_loops():
    # Обход мониторинга и аудит финансиста смотрят инфраструктуру: до её подготовки им нечего проверять.
    if (open("/var/run/office/mode").read().strip() if os.path.exists("/var/run/office/mode") else "local") == "local":
        print("расписания включатся после подключения офиса к инфраструктуре")
        return
    model = configured_model()
    if not model:
        print("моделей нет — расписания не созданы, их включают в OpenChamber после выбора модели")
        return
    os.makedirs(LOOPS, exist_ok=True)
    stale = [f"{provider_id()}/{alias}" for alias, _ in models()]
    for fname, (name, cron, agent, prompt) in LOOP_DEFS.items():
        path = os.path.join(LOOPS, fname)
        if os.path.exists(path):
            # Файл, который мы сами создали для прежней модели и никто не правил, переводим на текущую.
            current = open(path, encoding="utf-8").read()
            if any(current == loop_text(name, cron, agent, prompt, m) for m in stale if m != model):
                with open(path, "w", encoding="utf-8") as f:
                    f.write(loop_text(name, cron, agent, prompt, model))
                print(f"расписание {name}: модель {model}")
            continue
        with open(path, "w", encoding="utf-8") as f:
            f.write(loop_text(name, cron, agent, prompt, model))
        print(f"расписание {name}: {cron}")


if __name__ == "__main__":
    write_opencode_config()
    seed_project()
    write_loops()
