# Манифест модели и каталог версии

```
ml/ranker/
  config.yaml          гиперпараметры, seed, max_minutes, ссылка на версию данных
  MODEL_CARD.md        назначение, данные, метрики, ограничения, как использовать
  src/ranker/{data.py, features.py, train.py, evaluate.py, package.py, predict.py}
  tests/fixtures/      синтетические данные до 1 МБ
  models/1.2.0/
    model.onnx
    manifest.json
```

## `manifest.json`
```json
{
  "name": "ranker",
  "version": "1.2.0",
  "created_at": "2026-12-02T10:15:00Z",
  "code_ref": "base 5d4c3b2a, ветка feature/ranker-1a2b3c4d",
  "data_version": "tracks-2026-11-30",
  "seed": [11, 22, 33],
  "params": {"model": "gradient_boosting", "n_estimators": 200, "max_depth": 6},
  "baseline": {"name": "popularity", "ndcg_at_10": 0.41},
  "metrics": {"ndcg_at_10": {"mean": 0.57, "std": 0.006}, "split": "holdout-2026-11"},
  "threshold": {"ndcg_at_10": 0.50},
  "artifact": {"file": "model.onnx", "format": "onnx", "sha256": "<64 hex>", "size_bytes": 4821990},
  "input_schema": {"features": ["f1", "f2", "…"], "dtype": "float32", "shape": [null, 32]},
  "output_schema": {"score": "float32"},
  "runtime": {"python": "3.12", "onnxruntime": "<версия из uv.lock>"}
}
```
`sha256` считается `sha256sum models/1.2.0/model.onnx` и проверяется `predict.py` при загрузке и тестом.

## Проверка загрузки (`predict.py`)
```python
def load(version_dir: Path):
    m = json.loads((version_dir / "manifest.json").read_text())
    path = version_dir / m["artifact"]["file"]
    if hashlib.sha256(path.read_bytes()).hexdigest() != m["artifact"]["sha256"]:
        raise ValueError("sha256 артефакта не совпадает с манифестом")
    return onnxruntime.InferenceSession(str(path)), m
```

## `Makefile`
```make
.PHONY: train evaluate package test lint build
CONFIG ?= tests/config.fixture.yaml
train:    ; uv run python -m ranker.train --config $(CONFIG)
evaluate: ; uv run python -m ranker.evaluate --config $(CONFIG)
package:  ; uv run python -m ranker.package --config $(CONFIG)
test:     ; uv run pytest --cov=src --cov-report=xml
lint:     ; uv run ruff format --check . && uv run ruff check . && uv run mypy src
build:    ; uv build --wheel
```
`make train` без аргументов обучается на `tests/fixtures` по `tests/config.fixture.yaml` (секунды); полный прогон — `make train CONFIG=config.yaml`.

## Размер и хранение
Артефакт ≤ 25 МБ; хранятся две последние версии, остальные — в истории git. Больше лимита — блокер `HANDOFF ml-engineer -> techlead`: решение архитектора и Ops (например, образ-артефакт в реестре).
