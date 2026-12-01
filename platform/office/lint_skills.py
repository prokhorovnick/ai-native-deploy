#!/usr/bin/env python3
"""Проверка репозитория skills перед доставкой: агенты, скиллы, общие правила.

  lint_skills.py <каталог skills>            ошибки → код 1
Проверяет: у агента есть description и mode, нет закреплённой модели (модели назначаются в
OpenChamber), правила разрешений — список {action, resource, effect}; у скилла есть name и
description, имя уникально; есть rules/common.md.
"""
import os
import re
import sys

MODES = {"primary", "subagent", "all"}
EFFECTS = {"allow", "deny", "ask"}


def frontmatter(path):
    text = open(path, encoding="utf-8").read()
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    return (m.group(1) if m else None), text


def scalar(fm, key):
    m = re.search(rf"^{key}:\s*(.+)$", fm, re.M)
    return m.group(1).strip().strip("\"'") if m else None


def plain_scalar_errors(fm, where, errors):
    """Строгий YAML не примет «ключ: значение: …» без кавычек — OpenCode такой файл не загрузит."""
    for m in re.finditer(r"^(description|name):[ \t]+(.+)$", fm, re.M):
        val = m.group(2).strip()
        if val and val[0] not in "\"'|>" and (": " in val or " #" in val):
            errors.append(f"{where}: {m.group(1)} без кавычек содержит «: » или « #» — возьмите в кавычки")


def check_permissions(fm, where, errors):
    block = re.search(r"^permissions:\s*\n((?:[ \t]+.*\n?)*)", fm, re.M)
    if not block:
        return
    items = re.split(r"\n\s*-\s+", "\n" + block.group(1))
    for item in items[1:]:
        fields = dict(re.findall(r"(action|resource|effect):\s*(\"[^\"]*\"|'[^']*'|\S+)", item))
        missing = {"action", "resource", "effect"} - set(fields)
        if missing:
            errors.append(f"{where}: правило без {', '.join(sorted(missing))}: {item.strip()[:60]}")
        elif fields["effect"].strip("\"'") not in EFFECTS:
            errors.append(f"{where}: effect {fields['effect']} — нужно allow, deny или ask")


def main(root):
    errors = []
    agents_dir = os.path.join(root, "agents")
    skills_dir = os.path.join(root, "skills")
    if not os.path.isfile(os.path.join(root, "rules", "common.md")):
        errors.append("нет rules/common.md")
    agents = sorted(f for f in os.listdir(agents_dir) if f.endswith(".md")) if os.path.isdir(agents_dir) else []
    if not agents:
        errors.append("нет агентов в agents/")
    for name in agents:
        where = f"agents/{name}"
        fm, _ = frontmatter(os.path.join(agents_dir, name))
        if fm is None:
            errors.append(f"{where}: нет frontmatter")
            continue
        plain_scalar_errors(fm, where, errors)
        if not scalar(fm, "description"):
            errors.append(f"{where}: нет description")
        mode = scalar(fm, "mode")
        if mode not in MODES:
            errors.append(f"{where}: mode {mode!r} — нужно primary, subagent или all")
        if re.search(r"^model:", fm, re.M):
            errors.append(f"{where}: закреплена model — модели назначаются в OpenChamber")
        check_permissions(fm, where, errors)
    seen = {}
    for dirpath, _, files in os.walk(skills_dir):
        if "SKILL.md" not in files:
            continue
        where = os.path.relpath(os.path.join(dirpath, "SKILL.md"), root)
        fm, _ = frontmatter(os.path.join(dirpath, "SKILL.md"))
        if fm is None:
            errors.append(f"{where}: нет frontmatter")
            continue
        plain_scalar_errors(fm, where, errors)
        name, desc = scalar(fm, "name"), scalar(fm, "description")
        if not name or not desc:
            errors.append(f"{where}: нужны name и description")
        elif name in seen:
            errors.append(f"{where}: имя {name} уже у {seen[name]}")
        else:
            seen[name] = where
    for e in errors:
        print(f"✗ {e}")
    print(f"агентов: {len(agents)}, скиллов: {len(seen)}, ошибок: {len(errors)}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "."))
