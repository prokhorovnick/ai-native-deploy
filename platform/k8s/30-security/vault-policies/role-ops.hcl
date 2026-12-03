# Роль ops: права строго по таблице «Секреты: Vault» (docs/politics/general/conventions.md).
# kv-v2: путь CLI secret/<p> = API secret/data/<p> и secret/metadata/<p>.
# Строка таблицы secret/data/<продукт>/* — это путь CLI, в API он secret/data/data/<продукт>/*.

path "secret/data/incoming/*" {
  capabilities = ["read"]
}

path "secret/metadata/incoming/*" {
  capabilities = ["read", "list"]
}

path "secret/data/office/*" {
  capabilities = ["create", "update", "patch", "read"]
}

path "secret/metadata/office/*" {
  capabilities = ["create", "update", "patch", "read", "list"]
}

path "secret/data/products/+/stage/*" {
  capabilities = ["create", "update", "patch", "read"]
}

path "secret/metadata/products/+/stage/*" {
  capabilities = ["read", "list"]
}

path "secret/data/products/+/prod/*" {
  capabilities = ["create", "update", "patch", "read"]
}

path "secret/metadata/products/+/prod/*" {
  capabilities = ["read", "list"]
}

path "secret/data/data/+/*" {
  capabilities = ["create", "update", "patch", "read"]
}

path "secret/metadata/data/+/*" {
  capabilities = ["read", "list"]
}
