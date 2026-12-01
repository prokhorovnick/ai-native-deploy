# Роль pm: права строго по таблице «Секреты: Vault» (docs/politics/general/conventions.md).
# kv-v2: путь CLI secret/<p> = API secret/data/<p> и secret/metadata/<p>.

path "secret/data/incoming/*" {
  capabilities = ["create", "update", "patch"]
}
