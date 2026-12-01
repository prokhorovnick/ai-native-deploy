# Роль techlead: права строго по таблице «Секреты: Vault» (docs/politics/general/conventions.md).
# kv-v2: путь CLI secret/<p> = API secret/data/<p> и secret/metadata/<p>.

path "secret/data/products/+/stage/*" {
  capabilities = ["read"]
}

path "secret/metadata/products/+/stage/*" {
  capabilities = ["read", "list"]
}
