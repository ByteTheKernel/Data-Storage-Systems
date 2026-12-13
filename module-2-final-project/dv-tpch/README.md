# Data Vault для TPC-H в Trino + PostgreSQL (Docker)

Итоговое ДЗ, модуль 2: слой DDS по методологии Data Vault. Источник — каталог `tpch`, схема `tiny` в Trino; хранилище — PostgreSQL, куда Trino обращается через коннектор `postgresql`. Загрузка выполняется SQL-скриптами через Trino, есть вариант загрузки за выбранный день.

## Быстрый старт
1. Установите Docker (Docker Desktop или WSL).
2. Выполните:
   ```bash
   make all                      # поднимет контейнеры, создаст dds, скопирует tpch.tiny в stg, загрузит данные, прогонит проверки
   make daily DAY=1992-01-02     # загрузка заказов за день
   make checks                   # проверки качества
   ```
   Или вручную: `docker compose up -d`, затем `./scripts/run_all.sh` и `./scripts/run_daily.sh 1992-01-02`.
3. Подключение DBeaver к Trino: хост `localhost`, порт `8080`, пользователь `guest`, пароль пустой, драйвер Trino. Каталог PostgreSQL в Trino называется `postgresql`.
4. Прямое подключение к PostgreSQL: `localhost:5432`, база `tpch`, пользователь `postgres`, пароль `password` (из `docker-compose.yml`).
5. Остановить с сохранением данных: `make stop`. `make down` удаляет контейнеры, данные PostgreSQL пропадут.

## Структура
| Путь | Назначение |
|---|---|
| `docker-compose.yml`, `postgres/`, `trino/` | окружение из материалов курса: Trino + PostgreSQL, каталоги `tpch` и `postgresql` |
| `sql/01_ddl_vault.sql` | схема `dds`, DDL 7 хабов, 7 линков, 8 сателлитов |
| `sql/02_staging.sql` | перегрузка `tpch.tiny` в PostgreSQL (схема `stg`), типы по спецификации TPC-H |
| `sql/03_load_full.sql` | идемпотентная полная загрузка `stg` → `dds` |
| `sql/04_load_daily.sql` | загрузка за день, параметр `${load_date}` |
| `sql/05_checks.sql` | проверки: счётчики, дубликаты ключей, «осиротевшие» ссылки, суммы |
| `sql/06_postgres_constraints.sql` | необязательно: PK/FK/UNIQUE в PostgreSQL (`make constraints`) |
| `dds_all_in_one.sql` | всё в одном файле (для сдачи), собрано из тех же скриптов |
| `scripts/` | `run_all.sh`, `run_daily.sh` |
| `docs/model.md` | диаграмма (Mermaid) и обоснование модели |

## Модель
7 хабов (region, nation, supplier, part, customer, order, lineitem), 7 линков (по одному на каждую связь из спецификации; `partsupp` — линк part–supplier), 8 сателлитов (с `hashdiff` и историей версий). Подробности и диаграмма — в [docs/model.md](docs/model.md).

## Загрузка за день
`make daily DAY=1992-01-02` берёт заказы с `orderdate` равной этой дате и все их строки (`lineitem`). Справочники без даты (region, nation, supplier, part, partsupp, customer) догружаются целиком, но в `dds` попадают только новые ключи и изменившиеся версии. Повторный запуск за тот же день ничего не дублирует. В DBeaver параметр задаётся переменной `${load_date}` в `sql/04_load_daily.sql`.

## Ограничения
- Trino не умеет создавать PRIMARY KEY/FOREIGN KEY для PostgreSQL-коннектора: целостность обеспечивают хеш-ключи и `NOT EXISTS`; физические ограничения можно добавить в самом PostgreSQL (`sql/06_postgres_constraints.sql`).
- Хабы наполняются из «своих» таблиц-справочников; для `tpch.tiny` этого достаточно, так как данные ссылочно целостны.
- Проверка скриптов: синтаксис разобран под диалект Trino; логика загрузки (счётчики, идемпотентность, версионность сателлитов, загрузка за день, PK/FK) прогнана на PostgreSQL 16 с синтетическими данными в формате `tpch.tiny`.
