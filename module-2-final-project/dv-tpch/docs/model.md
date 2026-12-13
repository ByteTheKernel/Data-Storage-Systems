# Модель Data Vault — TPC-H (tiny)

## Исходные данные
Бенчмарк TPC-H (спецификация 3.0.1, раздел 1 «Logical database design»): 8 таблиц — region, nation, supplier, part, partsupp, customer, orders, lineitem. Данные — каталог `tpch`, схема `tiny` в Trino: region 5, nation 25, supplier 100, part 2000, partsupp 8000, customer 1500, orders 15000, lineitem 60175 строк.
Трёхслойная схема: `tpch.tiny` (источник) → `postgresql.stg` (копия в PostgreSQL) → `postgresql.dds` (Data Vault).

## Диаграмма

Бизнес-ключи (BK) помечены в комментариях к колонкам. Технические поля `load_dts` и `record_source` есть во всех хабах и линках, на диаграмме они опущены для читаемости.


### Общая схема (все 22 таблицы)
Общий вид получается широким и мелким: его можно увеличить кнопками масштаба. Ниже та же модель по частям.

```mermaid
erDiagram
    HUB_NATION ||--o{ LNK_NATION_REGION : nation_hk
    HUB_REGION ||--o{ LNK_NATION_REGION : region_hk
    HUB_SUPPLIER ||--o{ LNK_SUPPLIER_NATION : supplier_hk
    HUB_NATION ||--o{ LNK_SUPPLIER_NATION : nation_hk
    HUB_CUSTOMER ||--o{ LNK_CUSTOMER_NATION : customer_hk
    HUB_NATION ||--o{ LNK_CUSTOMER_NATION : nation_hk
    HUB_PART ||--o{ LNK_PART_SUPPLIER : part_hk
    HUB_SUPPLIER ||--o{ LNK_PART_SUPPLIER : supplier_hk
    HUB_ORDER ||--o{ LNK_ORDER_CUSTOMER : order_hk
    HUB_CUSTOMER ||--o{ LNK_ORDER_CUSTOMER : customer_hk
    HUB_ORDER ||--o{ LNK_ORDER_LINEITEM : order_hk
    HUB_LINEITEM ||--o{ LNK_ORDER_LINEITEM : lineitem_hk
    HUB_LINEITEM ||--o{ LNK_LINEITEM_PART_SUPPLIER : lineitem_hk
    HUB_PART ||--o{ LNK_LINEITEM_PART_SUPPLIER : part_hk
    HUB_SUPPLIER ||--o{ LNK_LINEITEM_PART_SUPPLIER : supplier_hk
    HUB_REGION ||--o{ SAT_REGION : region_hk
    HUB_NATION ||--o{ SAT_NATION : nation_hk
    HUB_SUPPLIER ||--o{ SAT_SUPPLIER : supplier_hk
    HUB_PART ||--o{ SAT_PART : part_hk
    HUB_CUSTOMER ||--o{ SAT_CUSTOMER : customer_hk
    LNK_PART_SUPPLIER ||--o{ SAT_PART_SUPPLIER : part_supplier_hk
    HUB_ORDER ||--o{ SAT_ORDER : order_hk
    HUB_LINEITEM ||--o{ SAT_LINEITEM : lineitem_hk

    HUB_REGION {
        string region_hk PK
        bigint regionkey "BK"
    }

    HUB_NATION {
        string nation_hk PK
        bigint nationkey "BK"
    }

    HUB_SUPPLIER {
        string supplier_hk PK
        bigint suppkey "BK"
    }

    HUB_PART {
        string part_hk PK
        bigint partkey "BK"
    }

    HUB_CUSTOMER {
        string customer_hk PK
        bigint custkey "BK"
    }

    HUB_ORDER {
        string order_hk PK
        bigint orderkey "BK"
    }

    HUB_LINEITEM {
        string lineitem_hk PK
        bigint orderkey "BK"
        int linenumber "BK"
    }

    LNK_NATION_REGION {
        string nation_region_hk PK
        string nation_hk FK
        string region_hk FK
    }

    LNK_SUPPLIER_NATION {
        string supplier_nation_hk PK
        string supplier_hk FK
        string nation_hk FK
    }

    LNK_CUSTOMER_NATION {
        string customer_nation_hk PK
        string customer_hk FK
        string nation_hk FK
    }

    LNK_PART_SUPPLIER {
        string part_supplier_hk PK
        string part_hk FK
        string supplier_hk FK
    }

    LNK_ORDER_CUSTOMER {
        string order_customer_hk PK
        string order_hk FK
        string customer_hk FK
    }

    LNK_ORDER_LINEITEM {
        string order_lineitem_hk PK
        string order_hk FK
        string lineitem_hk FK
    }

    LNK_LINEITEM_PART_SUPPLIER {
        string lineitem_part_supplier_hk PK
        string lineitem_hk FK
        string part_hk FK
        string supplier_hk FK
    }

    SAT_REGION {
        string region_hk FK
        datetime load_dts
        string hashdiff
        string name
        string comment
    }

    SAT_NATION {
        string nation_hk FK
        datetime load_dts
        string hashdiff
        string name
        string comment
    }

    SAT_SUPPLIER {
        string supplier_hk FK
        datetime load_dts
        string hashdiff
        string name
        string address
        string phone
        decimal acctbal
        string comment
    }

    SAT_PART {
        string part_hk FK
        datetime load_dts
        string hashdiff
        string name
        string mfgr
        string brand
        string type
        int size
        string container
        decimal retailprice
        string comment
    }

    SAT_CUSTOMER {
        string customer_hk FK
        datetime load_dts
        string hashdiff
        string name
        string address
        string phone
        decimal acctbal
        string mktsegment
        string comment
    }

    SAT_PART_SUPPLIER {
        string part_supplier_hk FK
        datetime load_dts
        string hashdiff
        int availqty
        decimal supplycost
        string comment
    }

    SAT_ORDER {
        string order_hk FK
        datetime load_dts
        string hashdiff
        string orderstatus
        decimal totalprice
        date orderdate
        string orderpriority
        string clerk
        int shippriority
        string comment
    }

    SAT_LINEITEM {
        string lineitem_hk FK
        datetime load_dts
        string hashdiff
        decimal quantity
        decimal extendedprice
        decimal discount
        decimal tax
        string returnflag
        string linestatus
        date shipdate
        date commitdate
        date receiptdate
        string shipinstruct
        string shipmode
        string comment
    }
```

### Справочники: регионы, страны, клиенты, поставщики
Страна ссылается на регион, а поставщик и клиент — на страну. Атрибуты поставщика и клиента показаны в третьей части.

```mermaid
erDiagram
    HUB_NATION ||--o{ LNK_NATION_REGION : nation_hk
    HUB_REGION ||--o{ LNK_NATION_REGION : region_hk
    HUB_SUPPLIER ||--o{ LNK_SUPPLIER_NATION : supplier_hk
    HUB_NATION ||--o{ LNK_SUPPLIER_NATION : nation_hk
    HUB_CUSTOMER ||--o{ LNK_CUSTOMER_NATION : customer_hk
    HUB_NATION ||--o{ LNK_CUSTOMER_NATION : nation_hk
    HUB_REGION ||--o{ SAT_REGION : region_hk
    HUB_NATION ||--o{ SAT_NATION : nation_hk

    HUB_REGION {
        string region_hk PK
        bigint regionkey "BK"
    }

    HUB_NATION {
        string nation_hk PK
        bigint nationkey "BK"
    }

    HUB_SUPPLIER {
        string supplier_hk PK
        bigint suppkey "BK"
    }

    HUB_CUSTOMER {
        string customer_hk PK
        bigint custkey "BK"
    }

    LNK_NATION_REGION {
        string nation_region_hk PK
        string nation_hk FK
        string region_hk FK
    }

    LNK_SUPPLIER_NATION {
        string supplier_nation_hk PK
        string supplier_hk FK
        string nation_hk FK
    }

    LNK_CUSTOMER_NATION {
        string customer_nation_hk PK
        string customer_hk FK
        string nation_hk FK
    }

    SAT_REGION {
        string region_hk FK
        datetime load_dts
        string hashdiff
        string name
        string comment
    }

    SAT_NATION {
        string nation_hk FK
        datetime load_dts
        string hashdiff
        string name
        string comment
    }
```

### Детали и поставки
`partsupp` в TPC-H — это пара «деталь + поставщик». В модели это линк `lnk_part_supplier`, а `availqty`, `supplycost` и `comment` лежат в сателлите линка.

```mermaid
erDiagram
    HUB_PART ||--o{ LNK_PART_SUPPLIER : part_hk
    HUB_SUPPLIER ||--o{ LNK_PART_SUPPLIER : supplier_hk
    HUB_SUPPLIER ||--o{ SAT_SUPPLIER : supplier_hk
    HUB_PART ||--o{ SAT_PART : part_hk
    LNK_PART_SUPPLIER ||--o{ SAT_PART_SUPPLIER : part_supplier_hk

    HUB_SUPPLIER {
        string supplier_hk PK
        bigint suppkey "BK"
    }

    HUB_PART {
        string part_hk PK
        bigint partkey "BK"
    }

    LNK_PART_SUPPLIER {
        string part_supplier_hk PK
        string part_hk FK
        string supplier_hk FK
    }

    SAT_SUPPLIER {
        string supplier_hk FK
        datetime load_dts
        string hashdiff
        string name
        string address
        string phone
        decimal acctbal
        string comment
    }

    SAT_PART {
        string part_hk FK
        datetime load_dts
        string hashdiff
        string name
        string mfgr
        string brand
        string type
        int size
        string container
        decimal retailprice
        string comment
    }

    SAT_PART_SUPPLIER {
        string part_supplier_hk FK
        datetime load_dts
        string hashdiff
        int availqty
        decimal supplycost
        string comment
    }
```

### Заказы и строки заказов
Заказ связан с клиентом, строка заказа — с заказом, деталью и поставщиком. Строка заказа — отдельный хаб с составным ключом (orderkey, linenumber).

```mermaid
erDiagram
    HUB_ORDER ||--o{ LNK_ORDER_CUSTOMER : order_hk
    HUB_CUSTOMER ||--o{ LNK_ORDER_CUSTOMER : customer_hk
    HUB_ORDER ||--o{ LNK_ORDER_LINEITEM : order_hk
    HUB_LINEITEM ||--o{ LNK_ORDER_LINEITEM : lineitem_hk
    HUB_LINEITEM ||--o{ LNK_LINEITEM_PART_SUPPLIER : lineitem_hk
    HUB_PART ||--o{ LNK_LINEITEM_PART_SUPPLIER : part_hk
    HUB_SUPPLIER ||--o{ LNK_LINEITEM_PART_SUPPLIER : supplier_hk
    HUB_CUSTOMER ||--o{ SAT_CUSTOMER : customer_hk
    HUB_ORDER ||--o{ SAT_ORDER : order_hk
    HUB_LINEITEM ||--o{ SAT_LINEITEM : lineitem_hk

    HUB_SUPPLIER {
        string supplier_hk PK
        bigint suppkey "BK"
    }

    HUB_PART {
        string part_hk PK
        bigint partkey "BK"
    }

    HUB_CUSTOMER {
        string customer_hk PK
        bigint custkey "BK"
    }

    HUB_ORDER {
        string order_hk PK
        bigint orderkey "BK"
    }

    HUB_LINEITEM {
        string lineitem_hk PK
        bigint orderkey "BK"
        int linenumber "BK"
    }

    LNK_ORDER_CUSTOMER {
        string order_customer_hk PK
        string order_hk FK
        string customer_hk FK
    }

    LNK_ORDER_LINEITEM {
        string order_lineitem_hk PK
        string order_hk FK
        string lineitem_hk FK
    }

    LNK_LINEITEM_PART_SUPPLIER {
        string lineitem_part_supplier_hk PK
        string lineitem_hk FK
        string part_hk FK
        string supplier_hk FK
    }

    SAT_CUSTOMER {
        string customer_hk FK
        datetime load_dts
        string hashdiff
        string name
        string address
        string phone
        decimal acctbal
        string mktsegment
        string comment
    }

    SAT_ORDER {
        string order_hk FK
        datetime load_dts
        string hashdiff
        string orderstatus
        decimal totalprice
        date orderdate
        string orderpriority
        string clerk
        int shippriority
        string comment
    }

    SAT_LINEITEM {
        string lineitem_hk FK
        datetime load_dts
        string hashdiff
        decimal quantity
        decimal extendedprice
        decimal discount
        decimal tax
        string returnflag
        string linestatus
        date shipdate
        date commitdate
        date receiptdate
        string shipinstruct
        string shipmode
        string comment
    }
```

## Состав модели
| Тип | Таблица | Бизнес-ключ | Обоснование |
|---|---|---|---|
| Hub | hub_region | regionkey | справочник регионов |
| Hub | hub_nation | nationkey | справочник стран |
| Hub | hub_supplier | suppkey | поставщик |
| Hub | hub_part | partkey | деталь |
| Hub | hub_customer | custkey | клиент |
| Hub | hub_order | orderkey | заказ |
| Hub | hub_lineitem | orderkey + linenumber | строка заказа, собственный составной ключ |
| Link | lnk_nation_region | — | страна принадлежит региону |
| Link | lnk_supplier_nation | — | страна поставщика |
| Link | lnk_customer_nation | — | страна клиента |
| Link | lnk_part_supplier | — | partsupp: какие детали поставляет поставщик |
| Link | lnk_order_customer | — | заказ сделан клиентом |
| Link | lnk_order_lineitem | — | строка входит в заказ |
| Link | lnk_lineitem_part_supplier | — | строка заказа: какая деталь и от какого поставщика |
| Sat | sat_region, sat_nation, sat_supplier, sat_part, sat_customer | — | описательные атрибуты хабов |
| Sat | sat_order, sat_lineitem | — | атрибуты заказа и строки заказа |
| Sat | sat_part_supplier | — | availqty, supplycost, comment — на линке part_supplier |

## Принятые решения и ограничения
- **Хеш-ключи**: `lower(to_hex(md5(to_utf8(...))))` от бизнес-ключа; составные части склеены через `||`. Хеш связи считается от бизнес-ключей всех участников.
- **hashdiff** — md5 всех атрибутов сателлита (NULL заменяется на `~`). Новая версия строки добавляется только при изменении hashdiff.
- **partsupp сделан линком**, а не хабом: это связь part–supplier, у неё нет собственного бизнес-ключа, только составной ключ из двух хабов. Атрибуты лежат в сателлите линка.
- **lineitem сделан хабом**: у строки заказа есть собственный составной бизнес-ключ и атрибуты; связи с заказом, деталью и поставщиком вынесены в линки.
- **Загрузка идемпотентна**: хабы и линки — `INSERT ... WHERE NOT EXISTS`, сателлиты — вставка только новой версии.
- **Загрузка за день**: заказы с `orderdate = ${load_date}` и все их строки. Справочники без даты догружаются целиком (новые ключи и изменившиеся версии).
- **PK/FK**: Trino не умеет создавать их для PostgreSQL-коннектора. Целостность держат хеш-ключи и `NOT EXISTS`; физические ограничения — в `sql/06_postgres_constraints.sql` (выполняются прямо в PostgreSQL).
- **Типы**: tpch отдаёт денежные поля как `double`; в `stg` они приводятся к `DECIMAL(15,2)`.
