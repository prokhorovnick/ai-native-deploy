# Задачи подготовки среды

Проект `platform.env`, тег `+env`, `feature:spec/platform/<ГГГГ-ММ-ДД>-sreda`. UUID созданной задачи печатает `task add`.

```bash
F=spec/platform/$(date +%F)-sreda
S0=$(task add project:platform.env +env role:pm gate:S0 feature:$F "Заявка на среду" | grep -oE '[0-9a-f]{8}-[0-9a-f-]+' | head -1)
S1=$(task add project:platform.env +env role:ops gate:S1 feature:$F depends:$S0 "Доступ к серверу <адрес>" | grep -oE '[0-9a-f]{8}-[0-9a-f-]+' | head -1)
S2=$(task add project:platform.env +env role:ops gate:S2 feature:$F depends:$S1 "Инфраструктура на сервере <имя>, домен <домен>" | grep -oE '[0-9a-f]{8}-[0-9a-f-]+' | head -1)
S3=$(task add project:platform.env +env role:ops gate:S3 feature:$F depends:$S2 "Подключение офиса к инфраструктуре" | grep -oE '[0-9a-f]{8}-[0-9a-f-]+' | head -1)
task add project:platform.env +env role:ops gate:S4 feature:$F depends:$S3 "Проверка среды из офиса"
```

В S1 — аннотация с адресом, пользователем и путём к файлу пароля от формы (не значением):
`task <S1> annotate "сервер infra: root@<адрес>; пароль — файл <путь> (форма заказчика)"`.
