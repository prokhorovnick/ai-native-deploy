# Задачи дискавери (после интервью)

Описание задачи — одна строка, глагол впереди, до 80 символов. `F` — путь фичи, `P` — project. Для `depends:` нужны полные UUID.

```
F=spec/search/2026-01-02-genre-filter; P=search.genre-filter
new() { task rc.verbose=new-uuid add "$@" | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1; }

D0=$(new project:$P +feature +discovery role:pm gate:D0 feature:$F "Подтвердить заказ с заказчиком")
D1B=$(new project:$P +feature +discovery role:business-analyst gate:D1 feature:$F "Составить карточку фичи")
D1D=$(new project:$P +feature +discovery role:data-analyst gate:D1 feature:$F "Проверить гипотезы данными")
D2=$(new project:$P +feature +discovery role:architect gate:D2 feature:$F depends:$D1B,$D1D "Решить, нужен ли ADR")
D3=$(new project:$P +feature +discovery role:system-analyst gate:D3 feature:$F depends:$D2 "Написать спецификацию")
D4=$(new project:$P +feature +discovery role:pm gate:D4 feature:$F depends:$D3 "Собрать бэклог")
echo "D0 ${D0:0:8}  D1 ${D1B:0:8} ${D1D:0:8}  D2 ${D2:0:8}  D3 ${D3:0:8}  D4 ${D4:0:8}"
```
`D0` не блокирует D1 (работа по допущениям). Допущения — `task ${D0:0:8} annotate "ASSUMPTION: …"`.

Необязательно: консультация финансиста по ТЭО — `new project:$P +discovery +approval role:finance gate:D1 feature:$F "Посмотреть ТЭО"`
(создай, когда BA вернёт карточку; не блокирует).

Новый продукт: в задаче BA — `task ${D1B:0:8} annotate "Создать карточку продукта spec/<продукт>/product.md"`; задачу `ops`
`product-create` заводит `backlog` на D4.

Проверка: `task project:$P export | jq -r '.[]|[.uuid[0:8],.role,.gate,.description]|@tsv'` — шесть строк.
