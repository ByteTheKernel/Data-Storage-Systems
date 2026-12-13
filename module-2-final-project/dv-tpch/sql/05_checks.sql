-- Проверки качества загрузки: счётчики, дубликаты ключей, «осиротевшие» ссылки, суммы

-- Проверка 1. Количество строк: хабы vs источник
SELECT 'hub_region' t, count(*) dds, (SELECT count(*) FROM postgresql.stg.region) stg FROM postgresql.dds.hub_region UNION ALL
SELECT 'hub_nation', count(*), (SELECT count(*) FROM postgresql.stg.nation) FROM postgresql.dds.hub_nation UNION ALL
SELECT 'hub_supplier', count(*), (SELECT count(*) FROM postgresql.stg.supplier) FROM postgresql.dds.hub_supplier UNION ALL
SELECT 'hub_part', count(*), (SELECT count(*) FROM postgresql.stg.part) FROM postgresql.dds.hub_part UNION ALL
SELECT 'hub_customer', count(*), (SELECT count(*) FROM postgresql.stg.customer) FROM postgresql.dds.hub_customer UNION ALL
SELECT 'hub_order', count(*), (SELECT count(*) FROM postgresql.stg.orders) FROM postgresql.dds.hub_order UNION ALL
SELECT 'hub_lineitem', count(*), (SELECT count(*) FROM postgresql.stg.lineitem) FROM postgresql.dds.hub_lineitem UNION ALL
SELECT 'lnk_part_supplier', count(*), (SELECT count(*) FROM postgresql.stg.partsupp) FROM postgresql.dds.lnk_part_supplier UNION ALL
SELECT 'lnk_lineitem_part_supplier', count(*), (SELECT count(*) FROM postgresql.stg.lineitem) FROM postgresql.dds.lnk_lineitem_part_supplier;

-- Проверка 2. Дубликаты хэш-ключей (ожидается 0 строк)
SELECT 'hub_customer' t, customer_hk k, count(*) c FROM postgresql.dds.hub_customer GROUP BY customer_hk HAVING count(*) > 1 UNION ALL
SELECT 'hub_order', order_hk, count(*) FROM postgresql.dds.hub_order GROUP BY order_hk HAVING count(*) > 1 UNION ALL
SELECT 'hub_lineitem', lineitem_hk, count(*) FROM postgresql.dds.hub_lineitem GROUP BY lineitem_hk HAVING count(*) > 1 UNION ALL
SELECT 'lnk_order_customer', order_customer_hk, count(*) FROM postgresql.dds.lnk_order_customer GROUP BY order_customer_hk HAVING count(*) > 1;

-- Проверка 3. «Осиротевшие» ссылки линков на хабы (ожидается 0)
SELECT 'lnk_order_customer -> hub_customer' chk, count(*) bad
FROM postgresql.dds.lnk_order_customer l LEFT JOIN postgresql.dds.hub_customer h ON h.customer_hk = l.customer_hk WHERE h.customer_hk IS NULL
UNION ALL
SELECT 'lnk_lineitem_part_supplier -> hub_part', count(*)
FROM postgresql.dds.lnk_lineitem_part_supplier l LEFT JOIN postgresql.dds.hub_part h ON h.part_hk = l.part_hk WHERE h.part_hk IS NULL
UNION ALL
SELECT 'lnk_lineitem_part_supplier -> lnk_part_supplier', count(*)
FROM postgresql.dds.lnk_lineitem_part_supplier l LEFT JOIN postgresql.dds.lnk_part_supplier ps
  ON ps.part_hk = l.part_hk AND ps.supplier_hk = l.supplier_hk WHERE ps.part_hk IS NULL;

-- Проверка 4. Сверка суммы: заказы из DDS (через линки) vs источник
SELECT
  (SELECT sum(totalprice) FROM postgresql.dds.sat_order) AS dds_total,
  (SELECT sum(totalprice) FROM postgresql.stg.orders)    AS stg_total,
  (SELECT sum(extendedprice) FROM postgresql.dds.sat_lineitem) AS dds_li_sum,
  (SELECT sum(extendedprice) FROM postgresql.stg.lineitem)     AS stg_li_sum;

-- Проверка 5. Пример реконструкции: заказ → клиент → страна → регион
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

-- Проверка 6. Сателлиты: актуальная версия записи (история хранится, берём последнюю по load_dts)
SELECT customer_hk, load_dts, name, acctbal FROM (
  SELECT s.*, row_number() OVER (PARTITION BY customer_hk ORDER BY load_dts DESC) rn FROM postgresql.dds.sat_customer s
) t WHERE rn = 1 ORDER BY customer_hk LIMIT 10;
