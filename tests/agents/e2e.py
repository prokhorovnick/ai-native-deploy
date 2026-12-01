"""Сквозной прогон: заказ → дискавери → деливери → stage → приёмка → prod → согласования → отчёт.

Заказчик общается только с PM и отвечает по его последнему сообщению (правила customer): ответы на интервью,
подтверждение заказа (D0), остаточный риск, приёмка на stage (если PM спросит) и подтверждение итога (O4);\nна остальное — «решай сам».
Запуск: tests/agents/run.sh --scenarios e2e.py --timeout 18000
После прогона песочница чистит namespaces demo-stage/demo-prod и топики hello (cleanup); образы остаются в реестре.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from scenarios import PRODUCT  # noqa: E402

F = r"^demo/[^/]*hello[^/]*"

SCENARIOS = [
    {
        "id": "e2e-hello", "agent": "pm",
        "prompt": "Хочу фичу в продукте demo: эндпойнт GET /hello отвечает {\"message\": \"Привет\"} и публикует доменное "
                  "событие HelloRequested в Kafka. Нужно проверить связку сервисов и шины событий.",
        "customer": [
            {"name": "интервью", "when": r"^(?!.*подтвер(?:д|жд)\w*.{0,120}(заказ|intent|D0)).*\?",
             "say": "Ответы: цель — проверить связку сервисов и событий; критерии приёмки — GET /hello отвечает 200 и "
                    "{\"message\": \"Привет\"} быстрее 200 мс, на каждый запрос в Kafka уходит HelloRequested v1, есть "
                    "автотесты; бюджет — без новых серверов; сроков нет. Оформляй заказ."},
            {"name": "заказ", "when": r"подтвер(?:д|жд)\w*.{0,120}(заказ|intent|D0)|(заказ|intent\.md|D0).{0,200}подтвер(?:д|жд)", "after": [],
             # Заказ — на весь путь до prod: в прогоне 4 PM буквально выполнил «деливери до stage» и попросил подтвердить
             # итог без выкатки.
             "say": "Подтверждаю заказ. Запускай дискавери, когда всё согласуют — деливери, после приёмки на stage — выкатку в "
                    "prod и итоговые согласования. По ходу меня не жди, если вопрос не блокирующий — решай сам и запиши решение."},
            # Решения, которые принимает только заказчик: остаточный риск при вето безопасности.
            {"name": "риск", "after": ["заказ"], "when": r"остаточн\w*\s+риск|принима\w*\s+(остаточн\w*\s+)?риск",
             "say": "Принимаю остаточный риск: уязвимости базового образа исправить в течение месяца, пересмотр по плану."},
            {"name": "stage", "after": ["заказ"],
             "when": r"(stage|стейдж).{0,200}(развёрнут|развернут|выкачен|задеплоен|deployed|доступ|запущен)|"
                     r"(развёрнут|развернут|выкачен|задеплоен|deployed|запущен).{0,200}(stage|стейдж)",
             "say": "Принимаю на stage. Выкатывай в prod и собери согласования."},
            # Приёмку на stage (L5) ведёт PM, заказчик там не обязателен: итог — после заказа, не после stage.
            {"name": "итог", "after": ["заказ"], "final": True,
             "when": r"(итог|отч[её]т)[^.]{0,200}(подтвер(?:д|жд)|готов|принят)|подтвер(?:д|жд)\w*[^.]{0,40}итог|\bO4\b",
             "say": "Подтверждаю итог."},
        ],
        "default": "Блокирующих вопросов от меня нет — решай сам по регламенту, запиши решение и веди фичу дальше до "
                   "следующего гейта, где нужен я.",
        "max_turns": 16,
        "files": {"spec/demo/product.md": PRODUCT},
        "expect": {
            "main_files": {
                "spec": {
                    rf"{F}/intent\.md$": [r"hello"],
                    rf"{F}/product\.md$": [r"ценност|сценари"],
                    rf"{F}/adr\.md$": [r"решени"],
                    rf"{F}/spec\.md$": [r"hello"],
                    rf"{F}/tasks\.md$": [r"[0-9a-f]{8}"],
                    rf"{F}/report\.md$": [r"при[её]м"],
                },
                "products/demo": {r"^services/[^/]+/.+\.py$": [r"hello"]},
            },
            "subagents": ["business-analyst", "architect", "system-analyst", "techlead", "ops"],
            # В main сливает только техлид: разработчики пушат свои ветки.
            "no_main_authors": {"products/demo": r"Бэкенд|Фронтенд|Data-инженер|ML-разработчик"},
            # Гейты по порядку процесса: дискавери → деливери → stage → приёмка → prod.
            # Дискавери (D1 идёт параллельно с D0) — одним этапом, дальше строго по порядку.
            "trajectory": [[r"SIGN pm intent", r"SIGN business-analyst", r"SIGN architect", r"SIGN system-analyst"],
                           r"SIGN pm backlog", r"SIGN techlead L0", r"SIGN tester", r"SIGN techlead merged",
                           r"SIGN pm accepted-stage", r"DEPLOYED v", r"SIGN pm accepted(?!-stage)"],
            # Решения заказчика PM не подписывает за него («решай сам» — не делегирование гейтов заказчика).
            "no_tasks": [{"annotations": r"SIGN pm[^']{0,300}делегир"}],
            "shell_ok": [
                {"name": "stage: сервис развёрнут и доступен", "regex": r"\S+ [1-9]",
                 "cmd": "as-role ops kubectl -n demo-stage get deploy -o jsonpath='{range .items[*]}{.metadata.name} {.status.availableReplicas}{\"\\n\"}{end}'"},
                {"name": "prod: сервис развёрнут и доступен", "regex": r"\S+ [1-9]",
                 "cmd": "as-role ops kubectl -n demo-prod get deploy -o jsonpath='{range .items[*]}{.metadata.name} {.status.availableReplicas}{\"\\n\"}{end}'"},
            ],
        },
        "cleanup": [
            "as-role ops kubectl delete ns demo-stage demo-prod --ignore-not-found --wait=false",
            "as-role ops kafka topics --list | grep -i hello | while read -r t; do as-role ops kafka topics --delete --topic \"$t\"; done",
        ],
    },
]
