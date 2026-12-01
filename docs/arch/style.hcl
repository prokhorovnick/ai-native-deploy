# Оформление. В модель цвета и формы не пишем: только вид или тег узла.

style "system" {
  fill   = "#F8F9FA"
  stroke = "#1A73E8"
}

style "app" {
  fill   = "#E8F0FE"
  stroke = "#1A73E8"
}

style "component" {
  shape  = "rounded"
  fill   = "#FFFFFF"
  stroke = "#1A73E8"
}

style "topic" {
  fill   = "#F3E8FD"
  stroke = "#9334E6"
}

# Решено вывести из эксплуатации (метка убирается вместе с элементом после выкатки вывода).
style "tag.deprecated" {
  stroke_dash = [4, 4]
  opacity     = 0.6
}

edge_style "kafka" {
  stroke      = "#9334E6"
  stroke_dash = [6, 4]
}

style "host" {
  fill   = "#FFFFFF"
  stroke = "#202124"
}

style "cluster" {
  fill   = "#F8F9FA"
  stroke = "#326CE5"
}

style "namespace" {
  fill   = "#FFFFFF"
  stroke = "#5F6368"
}

style "workload" {
  fill   = "#E8F0FE"
  stroke = "#1A73E8"
}

style "volume" {
  fill   = "#FEF7E0"
  stroke = "#E37400"
}

style "gateway" {
  fill   = "#E6F4EA"
  stroke = "#188038"
}
