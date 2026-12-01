# Архитектура стека AI-native приложений.
# Проект dg: dg.hcl рядом; открыть — «dg: Open Diagram» в VS Code (расширение dg Diagrams).

node "customer" {
  kind  = "person"
  label = "Бизнес-заказчик"
}

node "openchamber-desktop" {
  kind  = "external"
  label = "OpenChamber Desktop"
}

node "agents" {
  kind  = "group"
  label = "Среда агентов (сервер)"
}

node "openchamber-server" {
  kind   = "service"
  parent = node.agents
  label  = "OpenChamber Server"
}

node "opencode" {
  kind   = "service"
  parent = node.agents
  label  = "OpenCode: агенты-сотрудники"
}

node "platform" {
  kind  = "group"
  label = "Платформенные сервисы"
}

node "authelia" {
  kind   = "service"
  parent = node.platform
  label  = "Authelia: сотрудники и аутентификация"
}

node "vault" {
  kind   = "service"
  parent = node.platform
  label  = "HashiCorp Vault: секреты"
}

node "taskwarrior" {
  kind   = "service"
  parent = node.platform
  label  = "Taskwarrior: таск-трекер"
}

node "k3s" {
  kind   = "service"
  parent = node.platform
  label  = "k3s: оркестратор подов"
}

node "kafka" {
  kind   = "queue"
  parent = node.platform
  label  = "Kafka: брокер сообщений"
}

node "logs" {
  kind   = "storage"
  parent = node.platform
  label  = "VictoriaLogs и VictoriaMetrics: логи и метрики"
}

node "istio" {
  kind   = "service"
  parent = node.platform
  label  = "Istio ambient: mTLS и вход"
}

node "registry" {
  kind   = "service"
  parent = node.platform
  label  = "Реестр образов и BuildKit"
}

node "git" {
  kind   = "group"
  parent = node.platform
  label  = "Git (контейнер с git CLI)"
}

node "repo-knowledge" {
  kind   = "repo"
  parent = node.git
  label  = "knowledge: общие положения и отделы"
}

node "repo-arch" {
  kind   = "repo"
  parent = node.git
  label  = "arch: Solution C1-C3 и Ops-архитектура"
}

node "repo-specs" {
  kind   = "repo"
  parent = node.git
  label  = "spec: заказы, карточки продуктов и фич, ADR"
}

node "repo-platform" {
  kind   = "repo"
  parent = node.git
  label  = "platform: манифесты и скрипты платформы"
}

node "repo-products" {
  kind   = "repo"
  parent = node.git
  label  = "products/*: код продуктов"
}

node "repo-skills" {
  kind   = "repo"
  parent = node.git
  label  = "skills: скиллы и правила агентов"
}

edge "customer-desktop" {
  from = node.customer
  to   = node.openchamber-desktop
}

edge "desktop-server" {
  from  = node.openchamber-desktop
  to    = node.openchamber-server
  label = "Add server: адрес и пароль"
}

edge "server-opencode" {
  from = node.openchamber-server
  to   = node.opencode
}

edge "agents-platform" {
  from  = node.agents
  to    = node.platform
  label = "используют"
}

node "products" {
  kind  = "group"
  label = "Продукты: namespaces <продукт>-stage и -prod"
}

edge "opencode-git" {
  from  = node.opencode
  to    = node.git
  label = "коммиты и пуши от роли"
}

edge "opencode-products" {
  from  = node.opencode
  to    = node.products
  label = "сборка и выкатка"
}
