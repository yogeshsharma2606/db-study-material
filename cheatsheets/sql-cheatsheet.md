# SQL Cheatsheet

Quick reference for the SQL you need in interviews and the labs. Examples are PostgreSQL-flavored; most are standard SQL.

---

## Core query shape (logical evaluation order)

SQL is written `SELECT ... FROM ... WHERE ...` but **evaluated** in this order — knowing this explains why you can't use a `SELECT` alias in `WHERE`, but can in `ORDER BY`:

```
1. FROM / JOIN      -- assemble rows
2. WHERE            -- filter rows (before grouping)
3. GROUP BY         -- group
4. HAVING           -- filter groups (after aggregation)
5. SELECT           -- choose/compute columns (aliases born here)
6. DISTINCT
7. ORDER BY         -- sort
8. LIMIT / OFFSET   -- paginate
```

---

## Joins

```sql
-- INNER: only matching rows
SELECT o.id, c.name FROM orders o
JOIN customers c ON c.id = o.customer_id;

-- LEFT: all left rows, NULLs where no match (find orphans!)
SELECT c.name, o.id FROM customers c
LEFT JOIN orders o ON o.customer_id = c.id
WHERE o.id IS NULL;            -- customers with no orders

-- Types: INNER, LEFT, RIGHT, FULL OUTER, CROSS (cartesian), self-join
```

| Join | Returns |
|------|---------|
| INNER | Rows matching in both tables |
| LEFT | All left rows + matches (NULL if none) |
| RIGHT | All right rows + matches |
| FULL OUTER | All rows from both, matched where possible |
| CROSS | Every combination (M x N) |

---

## Aggregation & grouping

```sql
SELECT customer_id, COUNT(*) AS n, SUM(total) AS revenue, AVG(total) AS avg
FROM orders
WHERE created_at >= '2026-01-01'   -- filter rows first
GROUP BY customer_id
HAVING SUM(total) > 1000           -- filter groups after aggregation
ORDER BY revenue DESC
LIMIT 10;
```

- `COUNT(*)` counts rows; `COUNT(col)` ignores NULLs; `COUNT(DISTINCT col)` unique non-NULLs.
- Aggregates ignore NULLs (except `COUNT(*)`).

---

## Window functions (don't collapse rows)

```sql
-- Running total and rank without GROUP BY collapsing rows
SELECT id, customer_id, total,
  SUM(total)  OVER (PARTITION BY customer_id ORDER BY created_at) AS running_total,
  ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY total DESC) AS rn,
  RANK()       OVER (ORDER BY total DESC) AS overall_rank
FROM orders;

-- "Top N per group": wrap in a subquery and filter rn <= N
SELECT * FROM (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY total DESC) rn
  FROM orders
) t WHERE rn <= 3;
```

Common functions: `ROW_NUMBER`, `RANK`, `DENSE_RANK`, `LAG`/`LEAD`, `SUM/AVG/COUNT OVER`, `NTILE`, `FIRST_VALUE`.

---

## CTEs & recursion

```sql
-- Readable building blocks
WITH recent AS (
  SELECT * FROM orders WHERE created_at >= '2026-01-01'
)
SELECT customer_id, COUNT(*) FROM recent GROUP BY customer_id;

-- Recursive: walk a hierarchy (org chart, categories)
WITH RECURSIVE subordinates AS (
  SELECT id, manager_id, name FROM employees WHERE id = 1
  UNION ALL
  SELECT e.id, e.manager_id, e.name
  FROM employees e JOIN subordinates s ON e.manager_id = s.id
)
SELECT * FROM subordinates;
```

---

## Upsert & conditional logic

```sql
-- INSERT ... ON CONFLICT (Postgres upsert)
INSERT INTO inventory (sku, qty) VALUES ('PEN', 10)
ON CONFLICT (sku) DO UPDATE SET qty = inventory.qty + EXCLUDED.qty;

-- CASE
SELECT id, CASE WHEN total > 100 THEN 'big' ELSE 'small' END AS bucket FROM orders;

-- COALESCE (first non-null), NULLIF
SELECT COALESCE(nickname, name, 'anon') FROM users;
```

---

## Reading EXPLAIN (optimization)

```sql
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 42;
```

- Run `EXPLAIN ANALYZE` (actually executes) — compare **estimated vs actual rows**; a big gap = stale stats -> run `ANALYZE`.
- Read **bottom-up / most-indented first**.

| Plan node | Meaning | Usually good/bad |
|-----------|---------|------------------|
| Seq Scan | Read whole table | Bad on big tables with selective filter |
| Index Scan | Navigate index, fetch rows | Good for selective predicates |
| Index Only Scan | Answered from covering index | Best (no heap fetch) |
| Bitmap Heap Scan | Combine indexes / medium selectivity | OK |
| Nested Loop | Row-by-row join | Good if inner indexed & outer small |
| Hash Join | Build hash, probe | Good for large unsorted equality joins |
| Sort | Ordering step | Watch for "external merge Disk" (spills) |

---

## Indexing quick rules

```sql
CREATE INDEX idx_orders_customer ON orders (customer_id);            -- B-Tree (default)
CREATE INDEX idx_orders_cust_created ON orders (customer_id, created_at DESC); -- composite
CREATE INDEX idx_orders_active ON orders (customer_id) WHERE status='active';  -- partial
CREATE INDEX idx_users_lower_email ON users (lower(email));          -- expression
CREATE UNIQUE INDEX uq_users_email ON users (email);                 -- unique
CREATE INDEX idx_orders_cover ON orders (customer_id) INCLUDE (total); -- covering
```

- Index `WHERE`, `JOIN`, `ORDER BY`, and FK columns.
- **Composite order = match query**; leftmost-prefix rule (`(a,b)` won't help filtering `b` alone).
- Keep predicates **sargable**: avoid `func(col)`, `col + 0`, leading `%` wildcards, type mismatches.
- Don't over-index (each one taxes writes). Audit unused: `pg_stat_user_indexes`.

---

## Pagination

```sql
-- Bad on deep pages: re-scans skipped rows
SELECT * FROM orders ORDER BY id LIMIT 20 OFFSET 100000;

-- Keyset/seek pagination: fast at any depth
SELECT * FROM orders WHERE id > :last_seen_id ORDER BY id LIMIT 20;
```

---

## Transactions

```sql
BEGIN;
  UPDATE accounts SET balance = balance - 100 WHERE id = 'A';
  UPDATE accounts SET balance = balance + 100 WHERE id = 'B';
COMMIT;                              -- or ROLLBACK

BEGIN ISOLATION LEVEL SERIALIZABLE;  -- set isolation per txn
-- ...
COMMIT;

SELECT ... FOR UPDATE;               -- lock rows (prevent lost update)
```

---

## Useful inspection (Postgres)

```sql
\dt                 -- list tables       \d tablename  -- describe
\di                 -- list indexes
SHOW transaction_isolation;
SELECT * FROM pg_stat_activity;            -- current connections/queries
SELECT * FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 10;
ANALYZE tablename;  -- refresh planner statistics
VACUUM (ANALYZE) tablename;                -- reclaim dead tuples + stats
```

---

## NULL traps

```sql
NULL = NULL            -- => NULL (unknown), NOT true
x <> 'a'               -- excludes NULL rows (add OR x IS NULL)
COUNT(col)             -- ignores NULLs;  COUNT(*) counts all rows
SUM/AVG                -- ignore NULLs
WHERE col IN (1, NULL) -- fine; WHERE col NOT IN (1, NULL) -> never true!
```
