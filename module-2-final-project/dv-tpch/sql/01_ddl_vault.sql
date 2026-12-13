-- Схема dds и таблицы Data Vault: 7 хабов, 7 линков, 8 сателлитов (каталог Trino: postgresql)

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
