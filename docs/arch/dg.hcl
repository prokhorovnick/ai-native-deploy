# Проект dg репозитория arch: вся актуальная архитектура одной моделью.
# Модель — solution/<продукт>/*.hcl (architect) и ops/*.hcl (ops); виды — views.hcl; раскладки — views/.
# Проверка: dg -C arch check · картинка: dg -C arch export --view <вид> --format png --out /tmp/<вид>.png
project "arch" {
  models     = ["ops/*.hcl", "solution/*/*.hcl"]
  views      = "views.hcl"
  layout_dir = "views"
}
