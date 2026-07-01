-- Lab 02 - Indexing and reading EXPLAIN.
-- Generates 200k rows, then shows the planner switching from Seq Scan to Index Scan.

DROP TABLE IF EXISTS orders;
CREATE TABLE orders (
  id          SERIAL PRIMARY KEY,
  customer_id INT NOT NULL,
  status      TEXT NOT NULL,
  total       NUMERIC(10,2) NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL
);

-- Seed 200,000 rows
INSERT INTO orders (customer_id, status, total, created_at)
SELECT
  (random() * 5000)::int + 1,
  (ARRAY['pending','paid','shipped','cancelled'])[(random()*3)::int + 1],
  (random() * 500)::numeric(10,2),
  now() - (random() * interval '365 days')
FROM generate_series(1, 200000);

ANALYZE orders;

-- 1) No index on customer_id yet -> expect a Seq Scan
EXPLAIN ANALYZE
SELECT * FROM orders WHERE customer_id = 42;

-- 2) Add a B-Tree index and re-check -> expect an Index Scan / Bitmap Heap Scan
CREATE INDEX idx_orders_customer ON orders (customer_id);
ANALYZE orders;
EXPLAIN ANALYZE
SELECT * FROM orders WHERE customer_id = 42;

-- 3) Composite index matching a multi-column, sorted query
--    WHERE customer_id + status, ORDER BY created_at DESC
CREATE INDEX idx_orders_cust_status_created
  ON orders (customer_id, status, created_at DESC);
ANALYZE orders;

EXPLAIN ANALYZE
SELECT * FROM orders
WHERE customer_id = 42 AND status = 'shipped'
ORDER BY created_at DESC
LIMIT 20;
-- Note: no separate Sort step - the index already provides the order.

-- 4) Covering index -> Index Only Scan (no heap fetch)
CREATE INDEX idx_orders_cover
  ON orders (customer_id) INCLUDE (total);
ANALYZE orders;

EXPLAIN ANALYZE
SELECT customer_id, total FROM orders WHERE customer_id = 42;
-- Look for "Index Only Scan".

-- 5) Non-sargable predicate defeats the index (function on the column)
EXPLAIN ANALYZE
SELECT * FROM orders WHERE EXTRACT(year FROM created_at) = 2026;   -- likely Seq Scan

-- 5b) Sargable rewrite uses an index if one exists on created_at
CREATE INDEX idx_orders_created ON orders (created_at);
ANALYZE orders;
EXPLAIN ANALYZE
SELECT * FROM orders
WHERE created_at >= '2026-01-01' AND created_at < '2027-01-01';

-- 6) Find unused indexes (idx_scan = 0 means never used)
SELECT relname AS table, indexrelname AS index, idx_scan
FROM pg_stat_user_indexes
WHERE relname = 'orders'
ORDER BY idx_scan;
