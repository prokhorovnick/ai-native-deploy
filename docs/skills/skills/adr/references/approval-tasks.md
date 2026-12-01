# Задачи согласования ADR

```
F=spec/search/2026-01-02-genre-filter; P=search.genre-filter; SHA=$(git rev-parse --short=8 HEAD)
for r in techlead ops security finance; do
  U=$(task rc.verbose=new-uuid add project:$P +discovery +approval role:$r gate:D2 feature:$F \
        "Согласовать ADR $P" | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)
  task ${U:0:8} annotate "Предмет: $F/adr.md@$SHA; чек-лист роли; вердикт письменно (APPROVE / APPROVE-WITH-CONDITIONS / REJECT)"
done
```
| Роль | Предмет ревью | Вето |
|---|---|---|
| `techlead` | реализуемость, стек, конвенции, декомпозиция | нет |
| `ops` | деплой, ресурсы, k3s/Istio, логи и мониторинг, порты, хранилища | нет |
| `security` | данные и ПДн, границы доверия, идентичности, секреты, сеть, Kafka, угрозы | да |
| `finance` | раздел 9 «Стоимость»: OPEX/CAPEX, requests, токены | да |

Возврат автору: `REJECT <роль>: 1. …; 2. …; 3. …` на задаче согласующего, `rework:+1`, `role:architect`. Ты исправляешь `adr.md`,
коммитишь и возвращаешь:
```
task <uuid8> annotate "HANDOFF architect -> finance: раздел стоимости добавлен, adr.md@<sha8>"
task <uuid8> modify role:finance
```
Роли будит PM; ты никого не вызываешь. Молчание не согласие: нет вердикта — PM вызовет повторно, затем эскалирует заказчику.
Лист согласований в `adr.md` (раздел 2) дублирует вердикты и ссылки на задачи (`uuid8`).
