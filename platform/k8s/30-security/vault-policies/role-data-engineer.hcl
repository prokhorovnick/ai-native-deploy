# Роль data-engineer: права строго по таблице «Секреты: Vault» (docs/politics/general/conventions.md).
# kv-v2: путь CLI secret/<p> = API secret/data/<p> и secret/metadata/<p>.
# Строка таблицы secret/data/<продукт>/* — это путь CLI, в API он secret/data/data/<продукт>/*.

path "secret/data/data/+/*" {
  capabilities = ["read"]
}

path "secret/metadata/data/+/*" {
  capabilities = ["read", "list"]
}
