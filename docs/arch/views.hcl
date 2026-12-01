# Виды архитектуры. Имена: <продукт>-c1, <продукт>-c2, <продукт>-c3-<сервис>, ops-<тема>.
# solution-виды добавляет architect, ops-виды — ops; правки делаются отдельными блоками.

view "main" {
  title   = "Вся модель"
  include = [all]
}

# --- ops ---

view "ops-platform" {
  title   = "Платформа: сервер, namespaces, компоненты"
  include = [node.ops-host, descendants.ops-host]
  collapse = [
    node.ops-ns-istio-system,
    node.ops-ns-security,
    node.ops-ns-infra,
    node.ops-ns-observability,
  ]
  direction = "right"
}

view "ops-platform-flows" {
  title = "Платформа: потоки между компонентами"
  include = [
    node.ops-customer, node.ops-desktop, node.ops-llm, node.ops-acme,
    node.ops-host, descendants.ops-host,
  ]
  exclude   = [kind.volume]
  direction = "right"
}

view "ops-platform-storage" {
  title   = "Платформа: тома и данные"
  include = [node.ops-host, descendants.ops-host]
  exclude = [kind.gateway, node.ops-istio, node.ops-meta, node.ops-fluent-bit, node.ops-buildkit]
}
