#!/usr/bin/env bash
# Загрузка за день: ./scripts/run_daily.sh YYYY-MM-DD
set -euo pipefail
cd "$(dirname "$0")/.."

DAY="${1:?Укажите дату: ./scripts/run_daily.sh YYYY-MM-DD}"
if ! [[ "$DAY" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "Дата должна быть в формате YYYY-MM-DD" >&2
  exit 1
fi

sed "s/\${load_date}/${DAY}/g" sql/04_load_daily.sql \
  | docker compose exec -T trino trino --output-format ALIGNED
echo "Загружен день ${DAY}."
