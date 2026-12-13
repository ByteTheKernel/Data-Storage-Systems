#!/usr/bin/env bash
# Применяет SQL по порядку внутри контейнера Trino: DDL -> stg -> полная загрузка -> проверки.
set -euo pipefail
cd "$(dirname "$0")/.."

TR="docker compose exec -T trino trino --output-format ALIGNED"
for f in sql/01_ddl_vault.sql sql/02_staging.sql sql/03_load_full.sql sql/05_checks.sql; do
  echo ">>> $f"
  $TR < "$f"
done
echo "Готово. Загрузка за день: ./scripts/run_daily.sh 1992-01-02"
