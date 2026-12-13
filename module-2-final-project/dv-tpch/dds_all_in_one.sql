/* =====================================================================================================
   Итоговое домашнее задание: слой DDS по методологии Data Vault (TPC-H, схема tiny)
   Студент : Орешко Владислав          Инструменты: Trino + PostgreSQL (Docker), DBeaver

   КАК ЗАПУСКАТЬ
   1) docker compose up -d ; в DBeaver подключение Trino: localhost:8080, user guest, пароль пустой.
   2) Файл выполняется как скрипт (Alt+X) сверху вниз, секции 1-4 и 7. Секция 5 — загрузка за день.
   3) Имя каталога PostgreSQL в Trino здесь — «postgresql». Проверьте:  SHOW CATALOGS;
      Если у вас другое (например, «postgres») — заменой по файлу: «postgresql.» -> «<ваш каталог>.»
   4) Параметр дня в секции 5 — переменная DBeaver ${load_date}  (формат 1992-01-02).
      DBeaver спросит значение при запуске. Без DBeaver (Trino CLI в контейнере, имя контейнера trino):
        sed -n '/^-- >>> BEGIN DAILY/,/^-- <<< END DAILY/p' file.sql | sed 's/${load_date}/1992-01-02/g' \
          | docker exec -i trino trino

   ПРИНЯТЫЕ РЕШЕНИЯ
   * Слои: tpch.tiny  ->  postgresql.stg (копия источника)  ->  postgresql.dds (Data Vault).
   * Хэш-ключи: md5 от бизнес-ключа (для составных — конкатенация через '||'); хэш изменений — hashdiff.
   * Загрузка идемпотентна: хабы и линки добавляют только новые ключи (NOT EXISTS), сателлиты — только
     новую версию при изменении hashdiff. Повторный запуск не создаёт дубликатов.
   * «Данные за день» = заказы с o_orderdate = ${load_date} и все их строки (lineitem). Справочники
     (region, nation, supplier, part, partsupp, customer) дат не имеют — они догружаются целиком,
     в DDS попадают только новые ключи и изменившиеся версии.
   * Trino не умеет PRIMARY/FOREIGN KEY в CREATE TABLE для PostgreSQL-коннектора. Целостность держат
     хэш-ключи и NOT EXISTS; физические ограничения можно навесить в самом PostgreSQL (секция 8).
   ===================================================================================================== */


-- =====================================================================================
-- 1. МОДЕЛЬ ДАННЫХ
-- =====================================================================================

--   МОДЕЛЬ DATA VAULT (схема dds)           H = хаб, L = линк, S = сателлит
--
--                        S_region                S_nation
--                           |                       |
--                       H_region --L_nation_region-- H_nation --L_supplier_nation-- H_supplier -- S_supplier
--                                                     |                                 |
--                                          L_customer_nation                    L_part_supplier [S_part_supplier]
--                                                     |                                 |
--   S_customer -- H_customer --L_order_customer-- H_order -- S_order       H_part -- S_part
--                                                     |                                 |
--                                           L_order_lineitem                           |
--                                                     |                                 |
--                                              H_lineitem -- S_lineitem                |
--                                                     |                                 |
--                                             L_lineitem_part_supplier ----------------+
--                                             (lineitem_hk, part_hk, supplier_hk)
--
--   Ключи:
--     *_hk (VARCHAR(32)) = lower(hex(md5(бизнес-ключ[ || бизнес-ключ ...]))) — хэш-ключ хаба/линка;
--     хаб      : hk (PK), бизнес-ключ (UNIQUE), load_dts, record_source;
--     линк     : hk связи (PK) = md5(БК всех участников), hk каждого хаба (FK), load_dts, record_source;
--     сателлит : (hk родителя, load_dts) — PK; hashdiff = md5 всех атрибутов (для поиска изменений);
--     lineitem : составной бизнес-ключ (orderkey, linenumber);
--     partsupp : это связь part<->supplier => линк lnk_part_supplier + сателлит на линке sat_part_supplier.


-- =====================================================================================
-- 2. СОЗДАНИЕ СХЕМЫ dds И ТАБЛИЦ (хабы, линки, сателлиты)
-- =====================================================================================

CREATE SCHEMA IF NOT EXISTS postgresql.dds;

-- ---- Хабы ----
CREATE TABLE IF NOT EXISTS postgresql.dds.hub_region (
    region_hk                  VARCHAR(32) NOT NULL,
    regionkey                  BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_nation (
    nation_hk                  VARCHAR(32) NOT NULL,
    nationkey                  BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_supplier (
    supplier_hk                VARCHAR(32) NOT NULL,
    suppkey                    BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_part (
    part_hk                    VARCHAR(32) NOT NULL,
    partkey                    BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_customer (
    customer_hk                VARCHAR(32) NOT NULL,
    custkey                    BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_order (
    order_hk                   VARCHAR(32) NOT NULL,
    orderkey                   BIGINT NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.hub_lineitem (
    lineitem_hk                VARCHAR(32) NOT NULL,
    orderkey                   BIGINT NOT NULL,
    linenumber                 INTEGER NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

-- ---- Линки ----
CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_nation_region (
    nation_region_hk           VARCHAR(32) NOT NULL,
    nation_hk                  VARCHAR(32) NOT NULL,
    region_hk                  VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_supplier_nation (
    supplier_nation_hk         VARCHAR(32) NOT NULL,
    supplier_hk                VARCHAR(32) NOT NULL,
    nation_hk                  VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_customer_nation (
    customer_nation_hk         VARCHAR(32) NOT NULL,
    customer_hk                VARCHAR(32) NOT NULL,
    nation_hk                  VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_part_supplier (
    part_supplier_hk           VARCHAR(32) NOT NULL,
    part_hk                    VARCHAR(32) NOT NULL,
    supplier_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_order_customer (
    order_customer_hk          VARCHAR(32) NOT NULL,
    order_hk                   VARCHAR(32) NOT NULL,
    customer_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_order_lineitem (
    order_lineitem_hk          VARCHAR(32) NOT NULL,
    order_hk                   VARCHAR(32) NOT NULL,
    lineitem_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.lnk_lineitem_part_supplier (
    lineitem_part_supplier_hk  VARCHAR(32) NOT NULL,
    lineitem_hk                VARCHAR(32) NOT NULL,
    part_hk                    VARCHAR(32) NOT NULL,
    supplier_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    record_source              VARCHAR(50) NOT NULL
);

-- ---- Сателлиты ----
CREATE TABLE IF NOT EXISTS postgresql.dds.sat_region (
    region_hk                  VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    name                       VARCHAR(25),
    comment                    VARCHAR(152),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_nation (
    nation_hk                  VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    name                       VARCHAR(25),
    comment                    VARCHAR(152),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_supplier (
    supplier_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    name                       VARCHAR(25),
    address                    VARCHAR(40),
    phone                      VARCHAR(15),
    acctbal                    DECIMAL(15,2),
    comment                    VARCHAR(101),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_part (
    part_hk                    VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    name                       VARCHAR(55),
    mfgr                       VARCHAR(25),
    brand                      VARCHAR(10),
    type                       VARCHAR(25),
    size                       INTEGER,
    container                  VARCHAR(10),
    retailprice                DECIMAL(15,2),
    comment                    VARCHAR(23),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_customer (
    customer_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    name                       VARCHAR(25),
    address                    VARCHAR(40),
    phone                      VARCHAR(15),
    acctbal                    DECIMAL(15,2),
    mktsegment                 VARCHAR(10),
    comment                    VARCHAR(117),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_part_supplier (
    part_supplier_hk           VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    availqty                   INTEGER,
    supplycost                 DECIMAL(15,2),
    comment                    VARCHAR(199),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_order (
    order_hk                   VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    orderstatus                VARCHAR(1),
    totalprice                 DECIMAL(15,2),
    orderdate                  DATE,
    orderpriority              VARCHAR(15),
    clerk                      VARCHAR(15),
    shippriority               INTEGER,
    comment                    VARCHAR(79),
    record_source              VARCHAR(50) NOT NULL
);

CREATE TABLE IF NOT EXISTS postgresql.dds.sat_lineitem (
    lineitem_hk                VARCHAR(32) NOT NULL,
    load_dts                   TIMESTAMP(3) NOT NULL,
    hashdiff                   VARCHAR(32) NOT NULL,
    quantity                   DECIMAL(15,2),
    extendedprice              DECIMAL(15,2),
    discount                   DECIMAL(15,2),
    tax                        DECIMAL(15,2),
    returnflag                 VARCHAR(1),
    linestatus                 VARCHAR(1),
    shipdate                   DATE,
    commitdate                 DATE,
    receiptdate                DATE,
    shipinstruct               VARCHAR(25),
    shipmode                   VARCHAR(10),
    comment                    VARCHAR(44),
    record_source              VARCHAR(50) NOT NULL
);


-- =====================================================================================
-- 3. ПЕРЕГРУЗКА tpch.tiny -> PostgreSQL (схема stg)
-- =====================================================================================

CREATE SCHEMA IF NOT EXISTS postgresql.stg;

DROP TABLE IF EXISTS postgresql.stg.region;
CREATE TABLE postgresql.stg.region AS
SELECT
    CAST(regionkey AS BIGINT) AS regionkey,
    CAST(name AS VARCHAR(25)) AS name,
    CAST(comment AS VARCHAR(152)) AS comment
FROM tpch.tiny.region;

DROP TABLE IF EXISTS postgresql.stg.nation;
CREATE TABLE postgresql.stg.nation AS
SELECT
    CAST(nationkey AS BIGINT) AS nationkey,
    CAST(name AS VARCHAR(25)) AS name,
    CAST(regionkey AS BIGINT) AS regionkey,
    CAST(comment AS VARCHAR(152)) AS comment
FROM tpch.tiny.nation;

DROP TABLE IF EXISTS postgresql.stg.supplier;
CREATE TABLE postgresql.stg.supplier AS
SELECT
    CAST(suppkey AS BIGINT) AS suppkey,
    CAST(name AS VARCHAR(25)) AS name,
    CAST(address AS VARCHAR(40)) AS address,
    CAST(nationkey AS BIGINT) AS nationkey,
    CAST(phone AS VARCHAR(15)) AS phone,
    CAST(acctbal AS DECIMAL(15,2)) AS acctbal,
    CAST(comment AS VARCHAR(101)) AS comment
FROM tpch.tiny.supplier;

DROP TABLE IF EXISTS postgresql.stg.part;
CREATE TABLE postgresql.stg.part AS
SELECT
    CAST(partkey AS BIGINT) AS partkey,
    CAST(name AS VARCHAR(55)) AS name,
    CAST(mfgr AS VARCHAR(25)) AS mfgr,
    CAST(brand AS VARCHAR(10)) AS brand,
    CAST(type AS VARCHAR(25)) AS type,
    CAST(size AS INTEGER) AS size,
    CAST(container AS VARCHAR(10)) AS container,
    CAST(retailprice AS DECIMAL(15,2)) AS retailprice,
    CAST(comment AS VARCHAR(23)) AS comment
FROM tpch.tiny.part;

DROP TABLE IF EXISTS postgresql.stg.partsupp;
CREATE TABLE postgresql.stg.partsupp AS
SELECT
    CAST(partkey AS BIGINT) AS partkey,
    CAST(suppkey AS BIGINT) AS suppkey,
    CAST(availqty AS INTEGER) AS availqty,
    CAST(supplycost AS DECIMAL(15,2)) AS supplycost,
    CAST(comment AS VARCHAR(199)) AS comment
FROM tpch.tiny.partsupp;

DROP TABLE IF EXISTS postgresql.stg.customer;
CREATE TABLE postgresql.stg.customer AS
SELECT
    CAST(custkey AS BIGINT) AS custkey,
    CAST(name AS VARCHAR(25)) AS name,
    CAST(address AS VARCHAR(40)) AS address,
    CAST(nationkey AS BIGINT) AS nationkey,
    CAST(phone AS VARCHAR(15)) AS phone,
    CAST(acctbal AS DECIMAL(15,2)) AS acctbal,
    CAST(mktsegment AS VARCHAR(10)) AS mktsegment,
    CAST(comment AS VARCHAR(117)) AS comment
FROM tpch.tiny.customer;

DROP TABLE IF EXISTS postgresql.stg.orders;
CREATE TABLE postgresql.stg.orders AS
SELECT
    CAST(orderkey AS BIGINT) AS orderkey,
    CAST(custkey AS BIGINT) AS custkey,
    CAST(orderstatus AS VARCHAR(1)) AS orderstatus,
    CAST(totalprice AS DECIMAL(15,2)) AS totalprice,
    CAST(orderdate AS DATE) AS orderdate,
    CAST(orderpriority AS VARCHAR(15)) AS orderpriority,
    CAST(clerk AS VARCHAR(15)) AS clerk,
    CAST(shippriority AS INTEGER) AS shippriority,
    CAST(comment AS VARCHAR(79)) AS comment
FROM tpch.tiny.orders;

DROP TABLE IF EXISTS postgresql.stg.lineitem;
CREATE TABLE postgresql.stg.lineitem AS
SELECT
    CAST(orderkey AS BIGINT) AS orderkey,
    CAST(partkey AS BIGINT) AS partkey,
    CAST(suppkey AS BIGINT) AS suppkey,
    CAST(linenumber AS INTEGER) AS linenumber,
    CAST(quantity AS DECIMAL(15,2)) AS quantity,
    CAST(extendedprice AS DECIMAL(15,2)) AS extendedprice,
    CAST(discount AS DECIMAL(15,2)) AS discount,
    CAST(tax AS DECIMAL(15,2)) AS tax,
    CAST(returnflag AS VARCHAR(1)) AS returnflag,
    CAST(linestatus AS VARCHAR(1)) AS linestatus,
    CAST(shipdate AS DATE) AS shipdate,
    CAST(commitdate AS DATE) AS commitdate,
    CAST(receiptdate AS DATE) AS receiptdate,
    CAST(shipinstruct AS VARCHAR(25)) AS shipinstruct,
    CAST(shipmode AS VARCHAR(10)) AS shipmode,
    CAST(comment AS VARCHAR(44)) AS comment
FROM tpch.tiny.lineitem;


-- =====================================================================================
-- 4. ПЕРВИЧНАЯ (ПОЛНАЯ) ЗАГРУЗКА stg -> dds
-- =====================================================================================

-- ---------- 4.1 Справочники (без даты) ----------

-- Хабы
-- hub_region
INSERT INTO postgresql.dds.hub_region (region_hk, regionkey, load_dts, record_source)
SELECT n.region_hk, n.regionkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk,
        s.regionkey AS regionkey
    FROM postgresql.stg.region s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_region h WHERE h.region_hk = n.region_hk);

-- hub_nation
INSERT INTO postgresql.dds.hub_nation (nation_hk, nationkey, load_dts, record_source)
SELECT n.nation_hk, n.nationkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        s.nationkey AS nationkey
    FROM postgresql.stg.nation s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_nation h WHERE h.nation_hk = n.nation_hk);

-- hub_supplier
INSERT INTO postgresql.dds.hub_supplier (supplier_hk, suppkey, load_dts, record_source)
SELECT n.supplier_hk, n.suppkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        s.suppkey AS suppkey
    FROM postgresql.stg.supplier s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_supplier h WHERE h.supplier_hk = n.supplier_hk);

-- hub_part
INSERT INTO postgresql.dds.hub_part (part_hk, partkey, load_dts, record_source)
SELECT n.part_hk, n.partkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        s.partkey AS partkey
    FROM postgresql.stg.part s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_part h WHERE h.part_hk = n.part_hk);

-- hub_customer
INSERT INTO postgresql.dds.hub_customer (customer_hk, custkey, load_dts, record_source)
SELECT n.customer_hk, n.custkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        s.custkey AS custkey
    FROM postgresql.stg.customer s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_customer h WHERE h.customer_hk = n.customer_hk);

-- Линки
-- lnk_nation_region
INSERT INTO postgresql.dds.lnk_nation_region (nation_region_hk, nation_hk, region_hk, load_dts, record_source)
SELECT n.nation_region_hk, n.nation_hk, n.region_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR), CAST(s.regionkey AS VARCHAR)))))) AS nation_region_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk
    FROM postgresql.stg.nation s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_nation_region l WHERE l.nation_region_hk = n.nation_region_hk);

-- lnk_supplier_nation
INSERT INTO postgresql.dds.lnk_supplier_nation (supplier_nation_hk, supplier_hk, nation_hk, load_dts, record_source)
SELECT n.supplier_nation_hk, n.supplier_hk, n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR), CAST(s.nationkey AS VARCHAR)))))) AS supplier_nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk
    FROM postgresql.stg.supplier s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_supplier_nation l WHERE l.supplier_nation_hk = n.supplier_nation_hk);

-- lnk_customer_nation
INSERT INTO postgresql.dds.lnk_customer_nation (customer_nation_hk, customer_hk, nation_hk, load_dts, record_source)
SELECT n.customer_nation_hk, n.customer_hk, n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR), CAST(s.nationkey AS VARCHAR)))))) AS customer_nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk
    FROM postgresql.stg.customer s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_customer_nation l WHERE l.customer_nation_hk = n.customer_nation_hk);

-- lnk_part_supplier
INSERT INTO postgresql.dds.lnk_part_supplier (part_supplier_hk, part_hk, supplier_hk, load_dts, record_source)
SELECT n.part_supplier_hk, n.part_hk, n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk
    FROM postgresql.stg.partsupp s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_part_supplier l WHERE l.part_supplier_hk = n.part_supplier_hk);

-- Сателлиты
-- sat_region
INSERT INTO postgresql.dds.sat_region (region_hk, load_dts, hashdiff, name, comment, record_source)
SELECT n.region_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.comment
    FROM postgresql.stg.region s
) n
LEFT JOIN (
    SELECT region_hk, hashdiff FROM (
        SELECT region_hk, hashdiff,
               row_number() OVER (PARTITION BY region_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_region
    ) x WHERE rn = 1
) c ON c.region_hk = n.region_hk
WHERE c.region_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_nation
INSERT INTO postgresql.dds.sat_nation (nation_hk, load_dts, hashdiff, name, comment, record_source)
SELECT n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.comment
    FROM postgresql.stg.nation s
) n
LEFT JOIN (
    SELECT nation_hk, hashdiff FROM (
        SELECT nation_hk, hashdiff,
               row_number() OVER (PARTITION BY nation_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_nation
    ) x WHERE rn = 1
) c ON c.nation_hk = n.nation_hk
WHERE c.nation_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_supplier
INSERT INTO postgresql.dds.sat_supplier (supplier_hk, load_dts, hashdiff, name, address, phone, acctbal, comment, record_source)
SELECT n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.address, n.phone, n.acctbal, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.address AS VARCHAR), '~'),
                    coalesce(CAST(s.phone AS VARCHAR), '~'),
                    coalesce(CAST(s.acctbal AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.address, s.phone, s.acctbal, s.comment
    FROM postgresql.stg.supplier s
) n
LEFT JOIN (
    SELECT supplier_hk, hashdiff FROM (
        SELECT supplier_hk, hashdiff,
               row_number() OVER (PARTITION BY supplier_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_supplier
    ) x WHERE rn = 1
) c ON c.supplier_hk = n.supplier_hk
WHERE c.supplier_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_part
INSERT INTO postgresql.dds.sat_part (part_hk, load_dts, hashdiff, name, mfgr, brand, type, size, container, retailprice, comment, record_source)
SELECT n.part_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.mfgr, n.brand, n.type, n.size, n.container, n.retailprice, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.mfgr AS VARCHAR), '~'),
                    coalesce(CAST(s.brand AS VARCHAR), '~'),
                    coalesce(CAST(s.type AS VARCHAR), '~'),
                    coalesce(CAST(s.size AS VARCHAR), '~'),
                    coalesce(CAST(s.container AS VARCHAR), '~'),
                    coalesce(CAST(s.retailprice AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.mfgr, s.brand, s.type, s.size, s.container, s.retailprice, s.comment
    FROM postgresql.stg.part s
) n
LEFT JOIN (
    SELECT part_hk, hashdiff FROM (
        SELECT part_hk, hashdiff,
               row_number() OVER (PARTITION BY part_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_part
    ) x WHERE rn = 1
) c ON c.part_hk = n.part_hk
WHERE c.part_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_customer
INSERT INTO postgresql.dds.sat_customer (customer_hk, load_dts, hashdiff, name, address, phone, acctbal, mktsegment, comment, record_source)
SELECT n.customer_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.address, n.phone, n.acctbal, n.mktsegment, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.address AS VARCHAR), '~'),
                    coalesce(CAST(s.phone AS VARCHAR), '~'),
                    coalesce(CAST(s.acctbal AS VARCHAR), '~'),
                    coalesce(CAST(s.mktsegment AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.address, s.phone, s.acctbal, s.mktsegment, s.comment
    FROM postgresql.stg.customer s
) n
LEFT JOIN (
    SELECT customer_hk, hashdiff FROM (
        SELECT customer_hk, hashdiff,
               row_number() OVER (PARTITION BY customer_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_customer
    ) x WHERE rn = 1
) c ON c.customer_hk = n.customer_hk
WHERE c.customer_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_part_supplier
INSERT INTO postgresql.dds.sat_part_supplier (part_supplier_hk, load_dts, hashdiff, availqty, supplycost, comment, record_source)
SELECT n.part_supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.availqty, n.supplycost, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.availqty AS VARCHAR), '~'),
                    coalesce(CAST(s.supplycost AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.availqty, s.supplycost, s.comment
    FROM postgresql.stg.partsupp s
) n
LEFT JOIN (
    SELECT part_supplier_hk, hashdiff FROM (
        SELECT part_supplier_hk, hashdiff,
               row_number() OVER (PARTITION BY part_supplier_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_part_supplier
    ) x WHERE rn = 1
) c ON c.part_supplier_hk = n.part_supplier_hk
WHERE c.part_supplier_hk IS NULL OR c.hashdiff <> n.hashdiff;


-- ---------- 4.2 Транзакционные данные: orders, lineitem (все даты) ----------

-- Хабы
-- hub_order
INSERT INTO postgresql.dds.hub_order (order_hk, orderkey, load_dts, record_source)
SELECT n.order_hk, n.orderkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        s.orderkey AS orderkey
    FROM postgresql.stg.orders s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_order h WHERE h.order_hk = n.order_hk);

-- hub_lineitem
INSERT INTO postgresql.dds.hub_lineitem (lineitem_hk, orderkey, linenumber, load_dts, record_source)
SELECT n.lineitem_hk, n.orderkey, n.linenumber, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        s.orderkey AS orderkey,
        s.linenumber AS linenumber
    FROM postgresql.stg.lineitem s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_lineitem h WHERE h.lineitem_hk = n.lineitem_hk);

-- Линки
-- lnk_order_customer
INSERT INTO postgresql.dds.lnk_order_customer (order_customer_hk, order_hk, customer_hk, load_dts, record_source)
SELECT n.order_customer_hk, n.order_hk, n.customer_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.custkey AS VARCHAR)))))) AS order_customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk
    FROM postgresql.stg.orders s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_order_customer l WHERE l.order_customer_hk = n.order_customer_hk);

-- lnk_order_lineitem
INSERT INTO postgresql.dds.lnk_order_lineitem (order_lineitem_hk, order_hk, lineitem_hk, load_dts, record_source)
SELECT n.order_lineitem_hk, n.order_hk, n.lineitem_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS order_lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk
    FROM postgresql.stg.lineitem s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_order_lineitem l WHERE l.order_lineitem_hk = n.order_lineitem_hk);

-- lnk_lineitem_part_supplier
INSERT INTO postgresql.dds.lnk_lineitem_part_supplier (lineitem_part_supplier_hk, lineitem_hk, part_hk, supplier_hk, load_dts, record_source)
SELECT n.lineitem_part_supplier_hk, n.lineitem_hk, n.part_hk, n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR), CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS lineitem_part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk
    FROM postgresql.stg.lineitem s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_lineitem_part_supplier l WHERE l.lineitem_part_supplier_hk = n.lineitem_part_supplier_hk);

-- Сателлиты
-- sat_order
INSERT INTO postgresql.dds.sat_order (order_hk, load_dts, hashdiff, orderstatus, totalprice, orderdate, orderpriority, clerk, shippriority, comment, record_source)
SELECT n.order_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.orderstatus, n.totalprice, n.orderdate, n.orderpriority, n.clerk, n.shippriority, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.orderstatus AS VARCHAR), '~'),
                    coalesce(CAST(s.totalprice AS VARCHAR), '~'),
                    coalesce(CAST(s.orderdate AS VARCHAR), '~'),
                    coalesce(CAST(s.orderpriority AS VARCHAR), '~'),
                    coalesce(CAST(s.clerk AS VARCHAR), '~'),
                    coalesce(CAST(s.shippriority AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.orderstatus, s.totalprice, s.orderdate, s.orderpriority, s.clerk, s.shippriority, s.comment
    FROM postgresql.stg.orders s
) n
LEFT JOIN (
    SELECT order_hk, hashdiff FROM (
        SELECT order_hk, hashdiff,
               row_number() OVER (PARTITION BY order_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_order
    ) x WHERE rn = 1
) c ON c.order_hk = n.order_hk
WHERE c.order_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_lineitem
INSERT INTO postgresql.dds.sat_lineitem (lineitem_hk, load_dts, hashdiff, quantity, extendedprice, discount, tax, returnflag, linestatus, shipdate, commitdate, receiptdate, shipinstruct, shipmode, comment, record_source)
SELECT n.lineitem_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.quantity, n.extendedprice, n.discount, n.tax, n.returnflag, n.linestatus, n.shipdate, n.commitdate, n.receiptdate, n.shipinstruct, n.shipmode, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.quantity AS VARCHAR), '~'),
                    coalesce(CAST(s.extendedprice AS VARCHAR), '~'),
                    coalesce(CAST(s.discount AS VARCHAR), '~'),
                    coalesce(CAST(s.tax AS VARCHAR), '~'),
                    coalesce(CAST(s.returnflag AS VARCHAR), '~'),
                    coalesce(CAST(s.linestatus AS VARCHAR), '~'),
                    coalesce(CAST(s.shipdate AS VARCHAR), '~'),
                    coalesce(CAST(s.commitdate AS VARCHAR), '~'),
                    coalesce(CAST(s.receiptdate AS VARCHAR), '~'),
                    coalesce(CAST(s.shipinstruct AS VARCHAR), '~'),
                    coalesce(CAST(s.shipmode AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.quantity, s.extendedprice, s.discount, s.tax, s.returnflag, s.linestatus, s.shipdate, s.commitdate, s.receiptdate, s.shipinstruct, s.shipmode, s.comment
    FROM postgresql.stg.lineitem s
) n
LEFT JOIN (
    SELECT lineitem_hk, hashdiff FROM (
        SELECT lineitem_hk, hashdiff,
               row_number() OVER (PARTITION BY lineitem_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_lineitem
    ) x WHERE rn = 1
) c ON c.lineitem_hk = n.lineitem_hk
WHERE c.lineitem_hk IS NULL OR c.hashdiff <> n.hashdiff;


-- =====================================================================================
-- 5. ЗАГРУЗКА ДАННЫХ ЗА ДЕНЬ (параметр ${load_date}, формат YYYY-MM-DD)
-- =====================================================================================

-- >>> BEGIN DAILY

-- ---------- 5.1 Справочники: только новые ключи и изменённые версии ----------

-- Хабы
-- hub_region
INSERT INTO postgresql.dds.hub_region (region_hk, regionkey, load_dts, record_source)
SELECT n.region_hk, n.regionkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk,
        s.regionkey AS regionkey
    FROM postgresql.stg.region s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_region h WHERE h.region_hk = n.region_hk);

-- hub_nation
INSERT INTO postgresql.dds.hub_nation (nation_hk, nationkey, load_dts, record_source)
SELECT n.nation_hk, n.nationkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        s.nationkey AS nationkey
    FROM postgresql.stg.nation s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_nation h WHERE h.nation_hk = n.nation_hk);

-- hub_supplier
INSERT INTO postgresql.dds.hub_supplier (supplier_hk, suppkey, load_dts, record_source)
SELECT n.supplier_hk, n.suppkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        s.suppkey AS suppkey
    FROM postgresql.stg.supplier s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_supplier h WHERE h.supplier_hk = n.supplier_hk);

-- hub_part
INSERT INTO postgresql.dds.hub_part (part_hk, partkey, load_dts, record_source)
SELECT n.part_hk, n.partkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        s.partkey AS partkey
    FROM postgresql.stg.part s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_part h WHERE h.part_hk = n.part_hk);

-- hub_customer
INSERT INTO postgresql.dds.hub_customer (customer_hk, custkey, load_dts, record_source)
SELECT n.customer_hk, n.custkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        s.custkey AS custkey
    FROM postgresql.stg.customer s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_customer h WHERE h.customer_hk = n.customer_hk);

-- Линки
-- lnk_nation_region
INSERT INTO postgresql.dds.lnk_nation_region (nation_region_hk, nation_hk, region_hk, load_dts, record_source)
SELECT n.nation_region_hk, n.nation_hk, n.region_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR), CAST(s.regionkey AS VARCHAR)))))) AS nation_region_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk
    FROM postgresql.stg.nation s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_nation_region l WHERE l.nation_region_hk = n.nation_region_hk);

-- lnk_supplier_nation
INSERT INTO postgresql.dds.lnk_supplier_nation (supplier_nation_hk, supplier_hk, nation_hk, load_dts, record_source)
SELECT n.supplier_nation_hk, n.supplier_hk, n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR), CAST(s.nationkey AS VARCHAR)))))) AS supplier_nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk
    FROM postgresql.stg.supplier s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_supplier_nation l WHERE l.supplier_nation_hk = n.supplier_nation_hk);

-- lnk_customer_nation
INSERT INTO postgresql.dds.lnk_customer_nation (customer_nation_hk, customer_hk, nation_hk, load_dts, record_source)
SELECT n.customer_nation_hk, n.customer_hk, n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR), CAST(s.nationkey AS VARCHAR)))))) AS customer_nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk
    FROM postgresql.stg.customer s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_customer_nation l WHERE l.customer_nation_hk = n.customer_nation_hk);

-- lnk_part_supplier
INSERT INTO postgresql.dds.lnk_part_supplier (part_supplier_hk, part_hk, supplier_hk, load_dts, record_source)
SELECT n.part_supplier_hk, n.part_hk, n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk
    FROM postgresql.stg.partsupp s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_part_supplier l WHERE l.part_supplier_hk = n.part_supplier_hk);

-- Сателлиты
-- sat_region
INSERT INTO postgresql.dds.sat_region (region_hk, load_dts, hashdiff, name, comment, record_source)
SELECT n.region_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.regionkey AS VARCHAR)))))) AS region_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.comment
    FROM postgresql.stg.region s
) n
LEFT JOIN (
    SELECT region_hk, hashdiff FROM (
        SELECT region_hk, hashdiff,
               row_number() OVER (PARTITION BY region_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_region
    ) x WHERE rn = 1
) c ON c.region_hk = n.region_hk
WHERE c.region_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_nation
INSERT INTO postgresql.dds.sat_nation (nation_hk, load_dts, hashdiff, name, comment, record_source)
SELECT n.nation_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.nationkey AS VARCHAR)))))) AS nation_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.comment
    FROM postgresql.stg.nation s
) n
LEFT JOIN (
    SELECT nation_hk, hashdiff FROM (
        SELECT nation_hk, hashdiff,
               row_number() OVER (PARTITION BY nation_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_nation
    ) x WHERE rn = 1
) c ON c.nation_hk = n.nation_hk
WHERE c.nation_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_supplier
INSERT INTO postgresql.dds.sat_supplier (supplier_hk, load_dts, hashdiff, name, address, phone, acctbal, comment, record_source)
SELECT n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.address, n.phone, n.acctbal, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.address AS VARCHAR), '~'),
                    coalesce(CAST(s.phone AS VARCHAR), '~'),
                    coalesce(CAST(s.acctbal AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.address, s.phone, s.acctbal, s.comment
    FROM postgresql.stg.supplier s
) n
LEFT JOIN (
    SELECT supplier_hk, hashdiff FROM (
        SELECT supplier_hk, hashdiff,
               row_number() OVER (PARTITION BY supplier_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_supplier
    ) x WHERE rn = 1
) c ON c.supplier_hk = n.supplier_hk
WHERE c.supplier_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_part
INSERT INTO postgresql.dds.sat_part (part_hk, load_dts, hashdiff, name, mfgr, brand, type, size, container, retailprice, comment, record_source)
SELECT n.part_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.mfgr, n.brand, n.type, n.size, n.container, n.retailprice, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.mfgr AS VARCHAR), '~'),
                    coalesce(CAST(s.brand AS VARCHAR), '~'),
                    coalesce(CAST(s.type AS VARCHAR), '~'),
                    coalesce(CAST(s.size AS VARCHAR), '~'),
                    coalesce(CAST(s.container AS VARCHAR), '~'),
                    coalesce(CAST(s.retailprice AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.mfgr, s.brand, s.type, s.size, s.container, s.retailprice, s.comment
    FROM postgresql.stg.part s
) n
LEFT JOIN (
    SELECT part_hk, hashdiff FROM (
        SELECT part_hk, hashdiff,
               row_number() OVER (PARTITION BY part_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_part
    ) x WHERE rn = 1
) c ON c.part_hk = n.part_hk
WHERE c.part_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_customer
INSERT INTO postgresql.dds.sat_customer (customer_hk, load_dts, hashdiff, name, address, phone, acctbal, mktsegment, comment, record_source)
SELECT n.customer_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.name, n.address, n.phone, n.acctbal, n.mktsegment, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.name AS VARCHAR), '~'),
                    coalesce(CAST(s.address AS VARCHAR), '~'),
                    coalesce(CAST(s.phone AS VARCHAR), '~'),
                    coalesce(CAST(s.acctbal AS VARCHAR), '~'),
                    coalesce(CAST(s.mktsegment AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.name, s.address, s.phone, s.acctbal, s.mktsegment, s.comment
    FROM postgresql.stg.customer s
) n
LEFT JOIN (
    SELECT customer_hk, hashdiff FROM (
        SELECT customer_hk, hashdiff,
               row_number() OVER (PARTITION BY customer_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_customer
    ) x WHERE rn = 1
) c ON c.customer_hk = n.customer_hk
WHERE c.customer_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_part_supplier
INSERT INTO postgresql.dds.sat_part_supplier (part_supplier_hk, load_dts, hashdiff, availqty, supplycost, comment, record_source)
SELECT n.part_supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.availqty, n.supplycost, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.availqty AS VARCHAR), '~'),
                    coalesce(CAST(s.supplycost AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.availqty, s.supplycost, s.comment
    FROM postgresql.stg.partsupp s
) n
LEFT JOIN (
    SELECT part_supplier_hk, hashdiff FROM (
        SELECT part_supplier_hk, hashdiff,
               row_number() OVER (PARTITION BY part_supplier_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_part_supplier
    ) x WHERE rn = 1
) c ON c.part_supplier_hk = n.part_supplier_hk
WHERE c.part_supplier_hk IS NULL OR c.hashdiff <> n.hashdiff;


-- ---------- 5.2 Заказы и строки заказов за день ${load_date} ----------

-- Хабы
-- hub_order
INSERT INTO postgresql.dds.hub_order (order_hk, orderkey, load_dts, record_source)
SELECT n.order_hk, n.orderkey, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        s.orderkey AS orderkey
    FROM (SELECT * FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}') s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_order h WHERE h.order_hk = n.order_hk);

-- hub_lineitem
INSERT INTO postgresql.dds.hub_lineitem (lineitem_hk, orderkey, linenumber, load_dts, record_source)
SELECT n.lineitem_hk, n.orderkey, n.linenumber, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        s.orderkey AS orderkey,
        s.linenumber AS linenumber
    FROM (SELECT * FROM postgresql.stg.lineitem WHERE orderkey IN
             (SELECT orderkey FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}')) s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.hub_lineitem h WHERE h.lineitem_hk = n.lineitem_hk);

-- Линки
-- lnk_order_customer
INSERT INTO postgresql.dds.lnk_order_customer (order_customer_hk, order_hk, customer_hk, load_dts, record_source)
SELECT n.order_customer_hk, n.order_hk, n.customer_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.custkey AS VARCHAR)))))) AS order_customer_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.custkey AS VARCHAR)))))) AS customer_hk
    FROM (SELECT * FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}') s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_order_customer l WHERE l.order_customer_hk = n.order_customer_hk);

-- lnk_order_lineitem
INSERT INTO postgresql.dds.lnk_order_lineitem (order_lineitem_hk, order_hk, lineitem_hk, load_dts, record_source)
SELECT n.order_lineitem_hk, n.order_hk, n.lineitem_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS order_lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk
    FROM (SELECT * FROM postgresql.stg.lineitem WHERE orderkey IN
             (SELECT orderkey FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}')) s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_order_lineitem l WHERE l.order_lineitem_hk = n.order_lineitem_hk);

-- lnk_lineitem_part_supplier
INSERT INTO postgresql.dds.lnk_lineitem_part_supplier (lineitem_part_supplier_hk, lineitem_hk, part_hk, supplier_hk, load_dts, record_source)
SELECT n.lineitem_part_supplier_hk, n.lineitem_hk, n.part_hk, n.supplier_hk, CAST(current_timestamp AS TIMESTAMP(3)), 'TPCH.TINY'
FROM (
    SELECT DISTINCT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR), CAST(s.partkey AS VARCHAR), CAST(s.suppkey AS VARCHAR)))))) AS lineitem_part_supplier_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.partkey AS VARCHAR)))))) AS part_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.suppkey AS VARCHAR)))))) AS supplier_hk
    FROM (SELECT * FROM postgresql.stg.lineitem WHERE orderkey IN
             (SELECT orderkey FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}')) s
) n
WHERE NOT EXISTS (SELECT 1 FROM postgresql.dds.lnk_lineitem_part_supplier l WHERE l.lineitem_part_supplier_hk = n.lineitem_part_supplier_hk);

-- Сателлиты
-- sat_order
INSERT INTO postgresql.dds.sat_order (order_hk, load_dts, hashdiff, orderstatus, totalprice, orderdate, orderpriority, clerk, shippriority, comment, record_source)
SELECT n.order_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.orderstatus, n.totalprice, n.orderdate, n.orderpriority, n.clerk, n.shippriority, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR)))))) AS order_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.orderstatus AS VARCHAR), '~'),
                    coalesce(CAST(s.totalprice AS VARCHAR), '~'),
                    coalesce(CAST(s.orderdate AS VARCHAR), '~'),
                    coalesce(CAST(s.orderpriority AS VARCHAR), '~'),
                    coalesce(CAST(s.clerk AS VARCHAR), '~'),
                    coalesce(CAST(s.shippriority AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.orderstatus, s.totalprice, s.orderdate, s.orderpriority, s.clerk, s.shippriority, s.comment
    FROM (SELECT * FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}') s
) n
LEFT JOIN (
    SELECT order_hk, hashdiff FROM (
        SELECT order_hk, hashdiff,
               row_number() OVER (PARTITION BY order_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_order
    ) x WHERE rn = 1
) c ON c.order_hk = n.order_hk
WHERE c.order_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- sat_lineitem
INSERT INTO postgresql.dds.sat_lineitem (lineitem_hk, load_dts, hashdiff, quantity, extendedprice, discount, tax, returnflag, linestatus, shipdate, commitdate, receiptdate, shipinstruct, shipmode, comment, record_source)
SELECT n.lineitem_hk, CAST(current_timestamp AS TIMESTAMP(3)), n.hashdiff, n.quantity, n.extendedprice, n.discount, n.tax, n.returnflag, n.linestatus, n.shipdate, n.commitdate, n.receiptdate, n.shipinstruct, n.shipmode, n.comment, 'TPCH.TINY'
FROM (
    SELECT
        lower(to_hex(md5(to_utf8(concat_ws('||', CAST(s.orderkey AS VARCHAR), CAST(s.linenumber AS VARCHAR)))))) AS lineitem_hk,
        lower(to_hex(md5(to_utf8(concat_ws('||',
                    coalesce(CAST(s.quantity AS VARCHAR), '~'),
                    coalesce(CAST(s.extendedprice AS VARCHAR), '~'),
                    coalesce(CAST(s.discount AS VARCHAR), '~'),
                    coalesce(CAST(s.tax AS VARCHAR), '~'),
                    coalesce(CAST(s.returnflag AS VARCHAR), '~'),
                    coalesce(CAST(s.linestatus AS VARCHAR), '~'),
                    coalesce(CAST(s.shipdate AS VARCHAR), '~'),
                    coalesce(CAST(s.commitdate AS VARCHAR), '~'),
                    coalesce(CAST(s.receiptdate AS VARCHAR), '~'),
                    coalesce(CAST(s.shipinstruct AS VARCHAR), '~'),
                    coalesce(CAST(s.shipmode AS VARCHAR), '~'),
                    coalesce(CAST(s.comment AS VARCHAR), '~')))))) AS hashdiff,
        s.quantity, s.extendedprice, s.discount, s.tax, s.returnflag, s.linestatus, s.shipdate, s.commitdate, s.receiptdate, s.shipinstruct, s.shipmode, s.comment
    FROM (SELECT * FROM postgresql.stg.lineitem WHERE orderkey IN
             (SELECT orderkey FROM postgresql.stg.orders WHERE orderdate = DATE '${load_date}')) s
) n
LEFT JOIN (
    SELECT lineitem_hk, hashdiff FROM (
        SELECT lineitem_hk, hashdiff,
               row_number() OVER (PARTITION BY lineitem_hk ORDER BY load_dts DESC) AS rn
        FROM postgresql.dds.sat_lineitem
    ) x WHERE rn = 1
) c ON c.lineitem_hk = n.lineitem_hk
WHERE c.lineitem_hk IS NULL OR c.hashdiff <> n.hashdiff;

-- <<< END DAILY


-- =====================================================================================
-- 6. ПРОВЕРКА ВЕРСИОННОСТИ САТЕЛЛИТОВ (необязательно)
-- =====================================================================================

-- Меняем клиента в источнике, повторяем загрузку справочников (блок 5.1) — в sat_customer появится
-- вторая версия записи, в hub_customer новых строк не будет.
-- UPDATE postgresql.stg.customer SET acctbal = 99999.99 WHERE custkey = 1;
-- ... выполнить блок 5.1 ...
-- SELECT custkey, load_dts, hashdiff, acctbal FROM postgresql.dds.sat_customer s
--   JOIN postgresql.dds.hub_customer h ON h.customer_hk = s.customer_hk WHERE h.custkey = 1 ORDER BY load_dts;


-- =====================================================================================
-- 7. ПРОВЕРОЧНЫЕ ЗАПРОСЫ
-- =====================================================================================

-- 7.1 Количество строк: хабы vs источник
SELECT 'hub_region' t, count(*) dds, (SELECT count(*) FROM postgresql.stg.region) stg FROM postgresql.dds.hub_region UNION ALL
SELECT 'hub_nation', count(*), (SELECT count(*) FROM postgresql.stg.nation) FROM postgresql.dds.hub_nation UNION ALL
SELECT 'hub_supplier', count(*), (SELECT count(*) FROM postgresql.stg.supplier) FROM postgresql.dds.hub_supplier UNION ALL
SELECT 'hub_part', count(*), (SELECT count(*) FROM postgresql.stg.part) FROM postgresql.dds.hub_part UNION ALL
SELECT 'hub_customer', count(*), (SELECT count(*) FROM postgresql.stg.customer) FROM postgresql.dds.hub_customer UNION ALL
SELECT 'hub_order', count(*), (SELECT count(*) FROM postgresql.stg.orders) FROM postgresql.dds.hub_order UNION ALL
SELECT 'hub_lineitem', count(*), (SELECT count(*) FROM postgresql.stg.lineitem) FROM postgresql.dds.hub_lineitem UNION ALL
SELECT 'lnk_part_supplier', count(*), (SELECT count(*) FROM postgresql.stg.partsupp) FROM postgresql.dds.lnk_part_supplier UNION ALL
SELECT 'lnk_lineitem_part_supplier', count(*), (SELECT count(*) FROM postgresql.stg.lineitem) FROM postgresql.dds.lnk_lineitem_part_supplier;

-- 7.2 Дубликаты хэш-ключей (ожидается 0 строк)
SELECT 'hub_customer' t, customer_hk k, count(*) c FROM postgresql.dds.hub_customer GROUP BY customer_hk HAVING count(*) > 1 UNION ALL
SELECT 'hub_order', order_hk, count(*) FROM postgresql.dds.hub_order GROUP BY order_hk HAVING count(*) > 1 UNION ALL
SELECT 'hub_lineitem', lineitem_hk, count(*) FROM postgresql.dds.hub_lineitem GROUP BY lineitem_hk HAVING count(*) > 1 UNION ALL
SELECT 'lnk_order_customer', order_customer_hk, count(*) FROM postgresql.dds.lnk_order_customer GROUP BY order_customer_hk HAVING count(*) > 1;

-- 7.3 «Осиротевшие» ссылки линков на хабы (ожидается 0)
SELECT 'lnk_order_customer -> hub_customer' chk, count(*) bad
FROM postgresql.dds.lnk_order_customer l LEFT JOIN postgresql.dds.hub_customer h ON h.customer_hk = l.customer_hk WHERE h.customer_hk IS NULL
UNION ALL
SELECT 'lnk_lineitem_part_supplier -> hub_part', count(*)
FROM postgresql.dds.lnk_lineitem_part_supplier l LEFT JOIN postgresql.dds.hub_part h ON h.part_hk = l.part_hk WHERE h.part_hk IS NULL
UNION ALL
SELECT 'lnk_lineitem_part_supplier -> lnk_part_supplier', count(*)
FROM postgresql.dds.lnk_lineitem_part_supplier l LEFT JOIN postgresql.dds.lnk_part_supplier ps
  ON ps.part_hk = l.part_hk AND ps.supplier_hk = l.supplier_hk WHERE ps.part_hk IS NULL;

-- 7.4 Сверка суммы: заказы из DDS (через линки) vs источник
SELECT
  (SELECT sum(totalprice) FROM postgresql.dds.sat_order) AS dds_total,
  (SELECT sum(totalprice) FROM postgresql.stg.orders)    AS stg_total,
  (SELECT sum(extendedprice) FROM postgresql.dds.sat_lineitem) AS dds_li_sum,
  (SELECT sum(extendedprice) FROM postgresql.stg.lineitem)     AS stg_li_sum;

-- 7.5 Пример реконструкции: заказ → клиент → страна → регион
SELECT so.orderdate, ho.orderkey, hc.custkey, sc.name AS customer, sn.name AS nation, sr.name AS region, so.totalprice
FROM postgresql.dds.hub_order ho
JOIN postgresql.dds.sat_order so            ON so.order_hk = ho.order_hk
JOIN postgresql.dds.lnk_order_customer oc   ON oc.order_hk = ho.order_hk
JOIN postgresql.dds.hub_customer hc         ON hc.customer_hk = oc.customer_hk
JOIN postgresql.dds.sat_customer sc         ON sc.customer_hk = hc.customer_hk
JOIN postgresql.dds.lnk_customer_nation cn  ON cn.customer_hk = hc.customer_hk
JOIN postgresql.dds.sat_nation sn           ON sn.nation_hk = cn.nation_hk
JOIN postgresql.dds.lnk_nation_region nr    ON nr.nation_hk = cn.nation_hk
JOIN postgresql.dds.sat_region sr           ON sr.region_hk = nr.region_hk
ORDER BY so.orderdate, ho.orderkey
LIMIT 10;

-- 7.6 Сателлиты: актуальная версия записи (история хранится, берём последнюю по load_dts)
SELECT customer_hk, load_dts, name, acctbal FROM (
  SELECT s.*, row_number() OVER (PARTITION BY customer_hk ORDER BY load_dts DESC) rn FROM postgresql.dds.sat_customer s
) t WHERE rn = 1 ORDER BY customer_hk LIMIT 10;


-- =====================================================================================
-- 8. НЕОБЯЗАТЕЛЬНО: PK/FK в PostgreSQL (выполнять в соединении с PostgreSQL, не в Trino; после первой загрузки)
-- =====================================================================================

-- Раскомментировать и выполнить в DBeaver на соединении с PostgreSQL.

-- ALTER TABLE dds.hub_region ADD CONSTRAINT pk_hub_region PRIMARY KEY (region_hk);
-- ALTER TABLE dds.hub_region ADD CONSTRAINT uq_hub_region_bk UNIQUE (regionkey);
-- ALTER TABLE dds.hub_nation ADD CONSTRAINT pk_hub_nation PRIMARY KEY (nation_hk);
-- ALTER TABLE dds.hub_nation ADD CONSTRAINT uq_hub_nation_bk UNIQUE (nationkey);
-- ALTER TABLE dds.hub_supplier ADD CONSTRAINT pk_hub_supplier PRIMARY KEY (supplier_hk);
-- ALTER TABLE dds.hub_supplier ADD CONSTRAINT uq_hub_supplier_bk UNIQUE (suppkey);
-- ALTER TABLE dds.hub_part ADD CONSTRAINT pk_hub_part PRIMARY KEY (part_hk);
-- ALTER TABLE dds.hub_part ADD CONSTRAINT uq_hub_part_bk UNIQUE (partkey);
-- ALTER TABLE dds.hub_customer ADD CONSTRAINT pk_hub_customer PRIMARY KEY (customer_hk);
-- ALTER TABLE dds.hub_customer ADD CONSTRAINT uq_hub_customer_bk UNIQUE (custkey);
-- ALTER TABLE dds.hub_order ADD CONSTRAINT pk_hub_order PRIMARY KEY (order_hk);
-- ALTER TABLE dds.hub_order ADD CONSTRAINT uq_hub_order_bk UNIQUE (orderkey);
-- ALTER TABLE dds.hub_lineitem ADD CONSTRAINT pk_hub_lineitem PRIMARY KEY (lineitem_hk);
-- ALTER TABLE dds.hub_lineitem ADD CONSTRAINT uq_hub_lineitem_bk UNIQUE (orderkey, linenumber);
-- ALTER TABLE dds.lnk_nation_region ADD CONSTRAINT pk_lnk_nation_region PRIMARY KEY (nation_region_hk);
-- ALTER TABLE dds.lnk_nation_region ADD CONSTRAINT fk_lnk_nation_region_nation_hk FOREIGN KEY (nation_hk) REFERENCES dds.hub_nation (nation_hk);
-- ALTER TABLE dds.lnk_nation_region ADD CONSTRAINT fk_lnk_nation_region_region_hk FOREIGN KEY (region_hk) REFERENCES dds.hub_region (region_hk);
-- ALTER TABLE dds.lnk_supplier_nation ADD CONSTRAINT pk_lnk_supplier_nation PRIMARY KEY (supplier_nation_hk);
-- ALTER TABLE dds.lnk_supplier_nation ADD CONSTRAINT fk_lnk_supplier_nation_supplier_hk FOREIGN KEY (supplier_hk) REFERENCES dds.hub_supplier (supplier_hk);
-- ALTER TABLE dds.lnk_supplier_nation ADD CONSTRAINT fk_lnk_supplier_nation_nation_hk FOREIGN KEY (nation_hk) REFERENCES dds.hub_nation (nation_hk);
-- ALTER TABLE dds.lnk_customer_nation ADD CONSTRAINT pk_lnk_customer_nation PRIMARY KEY (customer_nation_hk);
-- ALTER TABLE dds.lnk_customer_nation ADD CONSTRAINT fk_lnk_customer_nation_customer_hk FOREIGN KEY (customer_hk) REFERENCES dds.hub_customer (customer_hk);
-- ALTER TABLE dds.lnk_customer_nation ADD CONSTRAINT fk_lnk_customer_nation_nation_hk FOREIGN KEY (nation_hk) REFERENCES dds.hub_nation (nation_hk);
-- ALTER TABLE dds.lnk_part_supplier ADD CONSTRAINT pk_lnk_part_supplier PRIMARY KEY (part_supplier_hk);
-- ALTER TABLE dds.lnk_part_supplier ADD CONSTRAINT fk_lnk_part_supplier_part_hk FOREIGN KEY (part_hk) REFERENCES dds.hub_part (part_hk);
-- ALTER TABLE dds.lnk_part_supplier ADD CONSTRAINT fk_lnk_part_supplier_supplier_hk FOREIGN KEY (supplier_hk) REFERENCES dds.hub_supplier (supplier_hk);
-- ALTER TABLE dds.lnk_order_customer ADD CONSTRAINT pk_lnk_order_customer PRIMARY KEY (order_customer_hk);
-- ALTER TABLE dds.lnk_order_customer ADD CONSTRAINT fk_lnk_order_customer_order_hk FOREIGN KEY (order_hk) REFERENCES dds.hub_order (order_hk);
-- ALTER TABLE dds.lnk_order_customer ADD CONSTRAINT fk_lnk_order_customer_customer_hk FOREIGN KEY (customer_hk) REFERENCES dds.hub_customer (customer_hk);
-- ALTER TABLE dds.lnk_order_lineitem ADD CONSTRAINT pk_lnk_order_lineitem PRIMARY KEY (order_lineitem_hk);
-- ALTER TABLE dds.lnk_order_lineitem ADD CONSTRAINT fk_lnk_order_lineitem_order_hk FOREIGN KEY (order_hk) REFERENCES dds.hub_order (order_hk);
-- ALTER TABLE dds.lnk_order_lineitem ADD CONSTRAINT fk_lnk_order_lineitem_lineitem_hk FOREIGN KEY (lineitem_hk) REFERENCES dds.hub_lineitem (lineitem_hk);
-- ALTER TABLE dds.lnk_lineitem_part_supplier ADD CONSTRAINT pk_lnk_lineitem_part_supplier PRIMARY KEY (lineitem_part_supplier_hk);
-- ALTER TABLE dds.lnk_lineitem_part_supplier ADD CONSTRAINT fk_lnk_lineitem_part_supplier_lineitem_hk FOREIGN KEY (lineitem_hk) REFERENCES dds.hub_lineitem (lineitem_hk);
-- ALTER TABLE dds.lnk_lineitem_part_supplier ADD CONSTRAINT fk_lnk_lineitem_part_supplier_part_hk FOREIGN KEY (part_hk) REFERENCES dds.hub_part (part_hk);
-- ALTER TABLE dds.lnk_lineitem_part_supplier ADD CONSTRAINT fk_lnk_lineitem_part_supplier_supplier_hk FOREIGN KEY (supplier_hk) REFERENCES dds.hub_supplier (supplier_hk);
-- ALTER TABLE dds.sat_region ADD CONSTRAINT pk_sat_region PRIMARY KEY (region_hk, load_dts);
-- ALTER TABLE dds.sat_region ADD CONSTRAINT fk_sat_region_parent FOREIGN KEY (region_hk) REFERENCES dds.hub_region (region_hk);
-- ALTER TABLE dds.sat_nation ADD CONSTRAINT pk_sat_nation PRIMARY KEY (nation_hk, load_dts);
-- ALTER TABLE dds.sat_nation ADD CONSTRAINT fk_sat_nation_parent FOREIGN KEY (nation_hk) REFERENCES dds.hub_nation (nation_hk);
-- ALTER TABLE dds.sat_supplier ADD CONSTRAINT pk_sat_supplier PRIMARY KEY (supplier_hk, load_dts);
-- ALTER TABLE dds.sat_supplier ADD CONSTRAINT fk_sat_supplier_parent FOREIGN KEY (supplier_hk) REFERENCES dds.hub_supplier (supplier_hk);
-- ALTER TABLE dds.sat_part ADD CONSTRAINT pk_sat_part PRIMARY KEY (part_hk, load_dts);
-- ALTER TABLE dds.sat_part ADD CONSTRAINT fk_sat_part_parent FOREIGN KEY (part_hk) REFERENCES dds.hub_part (part_hk);
-- ALTER TABLE dds.sat_customer ADD CONSTRAINT pk_sat_customer PRIMARY KEY (customer_hk, load_dts);
-- ALTER TABLE dds.sat_customer ADD CONSTRAINT fk_sat_customer_parent FOREIGN KEY (customer_hk) REFERENCES dds.hub_customer (customer_hk);
-- ALTER TABLE dds.sat_part_supplier ADD CONSTRAINT pk_sat_part_supplier PRIMARY KEY (part_supplier_hk, load_dts);
-- ALTER TABLE dds.sat_part_supplier ADD CONSTRAINT fk_sat_part_supplier_parent FOREIGN KEY (part_supplier_hk) REFERENCES dds.lnk_part_supplier (part_supplier_hk);
-- ALTER TABLE dds.sat_order ADD CONSTRAINT pk_sat_order PRIMARY KEY (order_hk, load_dts);
-- ALTER TABLE dds.sat_order ADD CONSTRAINT fk_sat_order_parent FOREIGN KEY (order_hk) REFERENCES dds.hub_order (order_hk);
-- ALTER TABLE dds.sat_lineitem ADD CONSTRAINT pk_sat_lineitem PRIMARY KEY (lineitem_hk, load_dts);
-- ALTER TABLE dds.sat_lineitem ADD CONSTRAINT fk_sat_lineitem_parent FOREIGN KEY (lineitem_hk) REFERENCES dds.hub_lineitem (lineitem_hk);

