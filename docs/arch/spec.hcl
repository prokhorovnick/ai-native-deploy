# Словарь архитектуры: виды узлов и связей, общий для всей модели. Новый вид добавляет architect (solution) или ops (ops),
# предварительно проверив `dg vocabulary -C arch`; оформление — в style.hcl.

# --- solution (C1–C3) ---

# Продукт или внешняя система как система (C1); внутри — сервисы, хранилища, топики.
kind "system" {
  extends = "group"
}

# Сервис, адаптер, ETL-процесс, клиентское приложение (C2); внутри — компоненты (C3).
kind "app" {
  extends   = "service"
  container = true
}

# Компонент внутри сервиса (C3).
kind "component" {}

# Топик Kafka: имя <агрегат>.events, один на агрегат.
kind "topic" {
  extends = "queue"
}

# Связь через события Kafka; тип события — в подписи.
edge_kind "kafka" {}

# --- ops ---

# Сервер или локальный стенд.
kind "host" {
  extends = "group"
}

# Кластер k3s на сервере.
kind "cluster" {
  extends = "group"
}

# Namespace Kubernetes.
kind "namespace" {
  extends = "group"
}

# Рабочая нагрузка: Deployment, StatefulSet, DaemonSet, Job.
kind "workload" {
  extends = "service"

  property "ports" {
    type    = string
    default = ""
  }
  property "image_var" {
    type    = string
    default = ""
  }
}

# Том или хранилище данных.
kind "volume" {
  extends = "storage"
}

# Единый вход (Gateway API).
kind "gateway" {
  extends = "service"
}
