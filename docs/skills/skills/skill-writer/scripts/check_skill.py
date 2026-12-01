#!/usr/bin/env python3
"""Механическая проверка одного скилла: check_skill.py <каталог скилла> [...].
Проверяет: name = каталог, kebab-case и длина; description ≤ 1024 и «Используй, когда»; обязательные разделы;
общие заголовки; размер; ссылки на references/ существуют. Код выхода 1 при ошибках."""
import os
import re
import sys

REQUIRED = ["Использовать для", "Никогда не использовать для", "Порядок действий", "Проверь"]
FORBIDDEN = {"Rules", "Workflow", "Output", "Overview", "Usage"}
MAX_LINES, MAX_WORDS = 500, 1000


def check(path):
    errors, warns = [], []
    skill_md = os.path.join(path, "SKILL.md")
    if not os.path.isfile(skill_md):
        return [f"{path}: нет SKILL.md"], warns
    text = open(skill_md, encoding="utf-8").read()
    m = re.match(r"^---\n(.*?)\n---\n(.*)$", text, re.S)
    if not m:
        return [f"{skill_md}: нет frontmatter"], warns
    fm, body = m.group(1), m.group(2)

    def field(key):
        r = re.search(rf"^{key}:\s*(.+)$", fm, re.M)
        return r.group(1).strip().strip("\"'") if r else None

    name, desc = field("name"), field("description")
    dirname = os.path.basename(os.path.abspath(path))
    if name != dirname:
        errors.append(f"name «{name}» не равно каталогу «{dirname}»")
    if not name or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) or len(name) > 64:
        errors.append("name: kebab-case a-z0-9-, до 64 знаков")
    if not desc:
        errors.append("нет description")
    else:
        if len(desc) > 1024:
            errors.append(f"description {len(desc)} знаков, максимум 1024")
        if "Используй, когда" not in desc:
            errors.append("description без «Используй, когда»")
    if re.search(r"^model:", fm, re.M):
        errors.append("в скилле нет места для model")
    headings = re.findall(r"^##\s+(.+?)\s*$", body, re.M)
    for r in REQUIRED:
        if not any(h.startswith(r) for h in headings):
            errors.append(f"нет раздела «## {r}»")
    for h in headings:
        if h in FORBIDDEN:
            errors.append(f"общий заголовок «## {h}»")
    lines = text.count("\n") + 1
    words = len(body.split())
    if lines > MAX_LINES:
        errors.append(f"{lines} строк, максимум {MAX_LINES}")
    if words > MAX_WORDS:
        warns.append(f"{words} слов в теле, ориентир {MAX_WORDS}: вынеси длинное в references/")
    for ref in set(re.findall(r"references/[\w.\-/]+\.md", body)):
        if not os.path.isfile(os.path.join(path, ref)):
            errors.append(f"нет файла {ref}")
    for tag in re.findall(r"password\s*[:=]\s*\S{6,}|token\s*[:=]\s*\S{12,}", body, re.I):
        warns.append(f"похоже на секрет: {tag[:30]}")
    return errors, warns


def main(paths):
    bad = 0
    for p in paths:
        errors, warns = check(p)
        for e in errors:
            print(f"✗ {p}: {e}")
        for w in warns:
            print(f"! {p}: {w}")
        if not errors:
            print(f"✓ {p}")
        bad += bool(errors)
    return 1 if bad else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1:]))
