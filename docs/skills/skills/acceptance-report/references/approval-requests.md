# Задачи L6, L7, O1, O2

```
F=spec/search/2026-01-02-genre-filter; P=search.genre-filter
new() { task rc.verbose=new-uuid add "$@" | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1; }

# после SIGN pm accepted-stage
L6=$(new project:$P +feature +ops role:ops gate:L6 feature:$F "Выкатить фичу в prod по паспорту")
task ${L6:0:8} annotate "Паспорт: см. задачу релиза <uuid8 релиза>, PASSPORT; особых условий нет"

# после DEPLOYED
L7=$(new project:$P +feature +ops role:monitoring gate:L7 feature:$F "Проверить prod после выкатки")
O1A=$(new project:$P +feature +ops role:architect gate:O1 feature:$F "Перенести ADR в модель dg C1–C3")
O1O=$(new project:$P +feature +ops role:ops gate:O1 feature:$F "Обновить ops-архитектуру и runbook")

# после L7 и O1: пять согласований
for r in architect security ops monitoring finance; do
  U=$(new project:$P +feature +ops +approval role:$r gate:O2 feature:$F "Согласовать итоги фичи (report.md)")
  task ${U:0:8} annotate "Предмет: report.md §1–§6 в $F; чек-лист роли; вердикт письменно"
done

# итог
O3=$(new project:$P +feature +ops role:pm gate:O3 feature:$F "Принять фичу и отчитаться заказчику")
```
Согласующим скажи (в вызове): «Вердикт: `APPROVE`, `APPROVE-WITH-CONDITIONS` или `REJECT` (мотивированный, с серьёзностью:
блокирующий или нет)».

Для баг-релиза и хотфикса: без `report.md`; O1 — только если менялась архитектура; O2 — `security`, `monitoring`, `finance` (при росте ресурсов).

Проверка: `task project:$P +approval status:pending export | jq -r '.[]|[.role,.uuid[0:8],.gate]|@tsv'`.
