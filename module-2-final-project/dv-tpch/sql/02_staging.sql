-- Перегрузка tpch.tiny -> PostgreSQL (схема stg). Типы приведены к спецификации TPC-H (DECIMAL(15,2) и т.д.)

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
