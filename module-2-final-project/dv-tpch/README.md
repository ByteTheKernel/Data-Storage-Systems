# Data Vault в Trino: DDS-слой на TPC-H

Итоговое задание модуля 2 «Системы хранения данных». Автор: Орешко Владислав.

DDS-слой по методологии Data Vault 2.0, построенный в Trino поверх PostgreSQL. Источник данных: `tpch.tiny` (TPC-H). Все скрипты выполнены в Docker (Trino + PostgreSQL) через DBeaver и psql, результаты приведены ниже.

## Быстрый старт

```bash
make all                        # DDL + копия tpch.tiny в stg + полная загрузка + проверки
make daily DAY=1992-01-02       # загрузка за один день
make checks                     # проверки качества
make constraints                # необязательно: PK/FK в PostgreSQL
```

Makefile и `scripts/` запускают из командной строки те же SQL-файлы, которые выполнялись в DBeaver. Порядок запуска вручную: `01` → `02` → `03` → `05`, затем при необходимости `04` и `06`.

Для запуска в DBeaver: подключение `Trino@localhost` (localhost:8080, пользователь `guest`, без пароля), файл открыть через Ctrl+O, привязать подключение через Ctrl+9, выполнить скрипт через Alt+X. Для `04_load_daily.sql` первой строкой задаётся день: `@set load_date = 1992-01-02`.

## Структура

| Путь | Назначение |
|---|---|
| `docker-compose.yml`, `postgres/`, `trino/` | окружение курса: Trino и PostgreSQL (без изменений) |
| `sql/01_ddl_vault.sql` | схема `dds` и 22 таблицы: 7 хабов, 7 линков, 8 сателлитов |
| `sql/02_staging.sql` | схема `stg`: копия `tpch.tiny` в PostgreSQL |
| `sql/03_load_full.sql` | полная загрузка `stg` → `dds` |
| `sql/04_load_daily.sql` | загрузка за день, параметр `${load_date}` |
| `sql/05_checks.sql` | 6 проверок качества |
| `sql/06_postgres_constraints.sql` | необязательно: PK/FK/UNIQUE в PostgreSQL |
| `dds_all_in_one.sql` | все шаги в одном файле |
| `docs/model.md` | схема модели (Mermaid) и принятые решения |

## Модель

Слои: `tpch.tiny` → `postgresql.stg` (копия) → `postgresql.dds` (Data Vault).

- **Хабы (7):** region, nation, supplier, part, customer, order, lineitem (бизнес-ключ lineitem составной: `orderkey`, `linenumber`).
- **Линки (7):** nation–region, supplier–nation, customer–nation, part–supplier, order–customer, order–lineitem, lineitem–part–supplier.
- **Сателлиты (8):** region, nation, supplier, part, customer, part_supplier (линк-сателлит), order, lineitem.
- **Ключи:** `md5` от бизнес-ключа в hex (`*_hk`), для сателлитов `hashdiff` от атрибутов.
- **Технические поля:** `load_dts`, `record_source`.

Подробности и диаграммы: [docs/model.md](docs/model.md).

## Результаты запусков

| Что проверялось | Результат |
|---|---|
| Таблиц в `dds` | 22 |
| Полная загрузка | 310 585 строк (хабы 78 805, линки 144 975, сателлиты 86 805) |
| Количество в хабах и линках | равно количеству в `stg` (например, hub_order 15 000, hub_lineitem 60 175) |
| Дубликаты ключей, «осиротевшие» ссылки | нет |
| Суммы `totalprice` и `extendedprice` | в `dds` и `stg` совпадают |
| Загрузка за 1992-01-02 | 5 заказов, 21 строка |
| Загрузка за 1992-01-03 | 8 заказов, 27 строк (всего 13 и 48) |
| Повторный запуск того же дня или полной загрузки | 0 новых строк |
| Дозагрузка полной после дневных | 285 469 строк, суммарно снова 310 585 |
| Изменение `acctbal` клиента в источнике | новая версия в `sat_customer` (1501 строка), `hub_customer` остался 1500 |
| Ограничения в PostgreSQL | 22 PK, 23 FK, 7 UNIQUE |

## Ограничения

- Trino не создаёт PRIMARY/FOREIGN KEY для коннектора PostgreSQL, поэтому ключи в DDL Trino не объявлены; необязательные ограничения добавляются отдельно скриптом `06` через psql.
- «День» в загрузке за день означает заказы с `orderdate`, равной параметру, и все их строки `lineitem`. Справочники без даты (region, nation, supplier, part, partsupp, customer) догружаются целиком: добавляются только новые ключи и изменившиеся версии.
- `tpch.tiny` хранит денежные поля как `double`; в `stg` они приводятся к `DECIMAL(15,2)`.
- Параллельный запуск нескольких загрузок одновременно не проверялся.
