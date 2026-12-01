# Ops-архитектура платформы: сервер, k3s, namespaces, компоненты, тома, потоки. Ведёт ops.
# Основание: spec/platform/2026-11-29-razvertyvanie-sredy/adr.md. Версии образов — platform/versions.env (props.image_var).
# Состояние на 2026-11-29: компоненты вне k3s, Istio и Gateway — план; пометки снимаются после выкатки.
# Текстовые пояснения, порты и пороги — arch/ops/platform.md; при изменении состава правится сначала эта модель.

# --- снаружи ---

node "ops-customer" {
  kind  = "person"
  label = "Заказчик"
}

node "ops-desktop" {
  kind  = "external"
  label = "OpenChamber Desktop"
}

node "ops-llm" {
  kind  = "external"
  label = "Провайдер моделей\nLLM_*, только text"
}

node "ops-acme" {
  kind  = "external"
  label = "Let's Encrypt\nтолько сервер с доменом"
}

# --- сервер ---

node "ops-host" {
  kind  = "host"
  label = "Сервер: Debian 13 minimal\n8 ГБ ОЗУ, 4 vCPU, 60 ГБ"
}

node "ops-meta" {
  kind   = "service"
  parent = node.ops-host
  label  = "Пользователь meta (sudo)\nSSH-ключ в поде, команда host"
}

node "ops-k3s" {
  kind   = "cluster"
  parent = node.ops-host
  label  = "k3s\nTraefik выключен, helm-controller"
}

# --- istio-ingress, istio-system ---

node "ops-ns-istio-ingress" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "istio-ingress"
}

node "ops-gateway" {
  kind   = "gateway"
  parent = node.ops-ns-istio-ingress
  label  = "Gateway public\n:80 HTTP, :443 HTTPS"
}

node "ops-ns-istio-system" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "istio-system"
}

node "ops-istio" {
  kind   = "workload"
  parent = node.ops-ns-istio-system
  label  = "Istio ambient\nmTLS без сайдкаров"
  props  = { image_var = "ISTIO_VERSION" }
}

# --- office ---

node "ops-ns-office" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "office"
}

node "ops-openchamber" {
  kind   = "workload"
  parent = node.ops-ns-office
  label  = "OpenChamber + OpenCode\nAPI-only, 17 агентов, расписания"
  props  = { ports = "3000 (по умолчанию образа)", image_var = "OPENCHAMBER_IMAGE" }
}

node "ops-vol-openchamber" {
  kind   = "volume"
  parent = node.ops-ns-office
  label  = "Тома OpenChamber\n~/.config, ~/.local, ~/.ssh, ~/workspaces"
}

node "ops-git" {
  kind   = "workload"
  parent = node.ops-ns-office
  label  = "git: gitolite\nключ на роль"
  props  = { ports = "22 (SSH)", image_var = "OFFICE_GIT_IMAGE" }
}

node "ops-vol-git" {
  kind   = "volume"
  parent = node.ops-ns-office
  label  = "Том репозиториев"
}

node "ops-taskwarrior" {
  kind   = "workload"
  parent = node.ops-ns-office
  label  = "Taskwarrior 3.5"
  props  = { image_var = "OFFICE_TASKWARRIOR_IMAGE" }
}

node "ops-vol-taskwarrior" {
  kind   = "volume"
  parent = node.ops-ns-office
  label  = "Том задач"
}

# --- security ---

node "ops-ns-security" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "security"
}

node "ops-authelia" {
  kind   = "workload"
  parent = node.ops-ns-security
  label  = "Authelia\next_authz"
  props  = { ports = "9091 (по умолчанию образа)", image_var = "AUTHELIA_IMAGE" }
}

node "ops-vault" {
  kind   = "workload"
  parent = node.ops-ns-security
  label  = "Vault\nraft, автоанзил в сайдкаре"
  props  = { ports = "8200 (по умолчанию образа)", image_var = "VAULT_IMAGE" }
}

node "ops-vol-vault" {
  kind   = "volume"
  parent = node.ops-ns-security
  label  = "Тома Authelia и Vault"
}

# --- infra ---

node "ops-ns-infra" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "infra"
}

node "ops-kafka" {
  kind   = "workload"
  parent = node.ops-ns-infra
  label  = "Kafka\nKRaft, один брокер"
  props  = { ports = "9092, 9093 (по умолчанию образа)", image_var = "KAFKA_IMAGE" }
}

node "ops-registry" {
  kind   = "workload"
  parent = node.ops-ns-infra
  label  = "registry\nузел тянет localhost:30500"
  props  = { ports = "5000", image_var = "REGISTRY_IMAGE" }
}

node "ops-buildkit" {
  kind   = "workload"
  parent = node.ops-ns-infra
  label  = "BuildKit rootless"
  props  = { ports = "1234", image_var = "BUILDKIT_IMAGE" }
}

node "ops-vol-infra" {
  kind   = "volume"
  parent = node.ops-ns-infra
  label  = "Тома Kafka и registry"
}

# --- observability ---

node "ops-ns-observability" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "observability"
}

node "ops-fluent-bit" {
  kind   = "workload"
  parent = node.ops-ns-observability
  label  = "Fluent Bit\nDaemonSet"
  props  = { image_var = "FLUENT_BIT_IMAGE" }
}

node "ops-victoria-logs" {
  kind   = "workload"
  parent = node.ops-ns-observability
  label  = "VictoriaLogs\n14 дней"
  props  = { ports = "9428", image_var = "VICTORIA_LOGS_IMAGE" }
}

node "ops-victoria-metrics" {
  kind   = "workload"
  parent = node.ops-ns-observability
  label  = "VictoriaMetrics\n14 дней"
  props  = { ports = "8428", image_var = "VICTORIA_METRICS_IMAGE" }
}

node "ops-vol-observability" {
  kind   = "volume"
  parent = node.ops-ns-observability
  label  = "Тома логов и метрик"
}

# --- продукты ---

node "ops-products" {
  kind   = "namespace"
  parent = node.ops-k3s
  label  = "<продукт>-stage и <продукт>-prod\nсоздаёт product-create"
}

# --- потоки ---

edge "ops-customer-desktop" {
  from = node.ops-customer
  to   = node.ops-desktop
}

edge "ops-desktop-gateway" {
  from  = node.ops-desktop
  to    = node.ops-gateway
  label = "Add server: адрес и пароль, HTTP(S)"
}

edge "ops-customer-gateway" {
  from  = node.ops-customer
  to    = node.ops-gateway
  label = "vmui, Vault UI, stage: HTTPS"
}

edge "ops-gateway-openchamber" {
  from  = node.ops-gateway
  to    = node.ops-openchamber
  label = "API OpenChamber"
}

edge "ops-gateway-authelia" {
  from  = node.ops-gateway
  to    = node.ops-authelia
  label = "ext_authz"
}

edge "ops-gateway-acme" {
  from  = node.ops-gateway
  to    = node.ops-acme
  label = "сертификаты, ACME"
}

edge "ops-openchamber-llm" {
  from  = node.ops-openchamber
  to    = node.ops-llm
  label = "запросы моделей, HTTPS"
}

edge "ops-openchamber-git" {
  from  = node.ops-openchamber
  to    = node.ops-git
  label = "clone, pull, push: SSH 22"
}

edge "ops-openchamber-taskwarrior" {
  from  = node.ops-openchamber
  to    = node.ops-taskwarrior
  label = "task: kubectl exec"
}

edge "ops-openchamber-vault" {
  from  = node.ops-openchamber
  to    = node.ops-vault
  label = "vault: kubectl exec"
}

edge "ops-openchamber-kafka" {
  from  = node.ops-openchamber
  to    = node.ops-kafka
  label = "kafka: kubectl exec"
}

edge "ops-openchamber-buildkit" {
  from  = node.ops-openchamber
  to    = node.ops-buildkit
  label = "buildctl: TCP 1234"
}

edge "ops-buildkit-registry" {
  from  = node.ops-buildkit
  to    = node.ops-registry
  label = "push образа: TCP 5000"
}

edge "ops-openchamber-products" {
  from  = node.ops-openchamber
  to    = node.ops-products
  label = "kubectl apply -k"
}

edge "ops-products-kafka" {
  from  = node.ops-products
  to    = node.ops-kafka
  kind  = "kafka"
  label = "события продуктов"
}

edge "ops-fluent-bit-logs" {
  from  = node.ops-fluent-bit
  to    = node.ops-victoria-logs
  label = "логи подов: HTTP 9428"
}

edge "ops-openchamber-logs" {
  from  = node.ops-openchamber
  to    = node.ops-victoria-logs
  label = "LogsQL: HTTP 9428"
}

edge "ops-openchamber-metrics" {
  from  = node.ops-openchamber
  to    = node.ops-victoria-metrics
  label = "PromQL: HTTP 8428"
}

edge "ops-openchamber-vol" {
  from = node.ops-openchamber
  to   = node.ops-vol-openchamber
  kind = "dependency"
}

edge "ops-git-vol" {
  from = node.ops-git
  to   = node.ops-vol-git
  kind = "dependency"
}

edge "ops-taskwarrior-vol" {
  from = node.ops-taskwarrior
  to   = node.ops-vol-taskwarrior
  kind = "dependency"
}

edge "ops-vault-vol" {
  from = node.ops-vault
  to   = node.ops-vol-vault
  kind = "dependency"
}

edge "ops-kafka-vol" {
  from = node.ops-kafka
  to   = node.ops-vol-infra
  kind = "dependency"
}

edge "ops-registry-vol" {
  from = node.ops-registry
  to   = node.ops-vol-infra
  kind = "dependency"
}

edge "ops-logs-vol" {
  from = node.ops-victoria-logs
  to   = node.ops-vol-observability
  kind = "dependency"
}

edge "ops-metrics-vol" {
  from = node.ops-victoria-metrics
  to   = node.ops-vol-observability
  kind = "dependency"
}
