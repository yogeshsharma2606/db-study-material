# Lab 02 — Indexing & Reading EXPLAIN

Watch the query planner switch from a full table scan to index scans, and see composite, covering, and non-sargable behavior on a 200k-row table.

## Objectives

- Read `EXPLAIN ANALYZE` output
- See Seq Scan -> Index Scan after creating an index
- Build a composite index that also satisfies `ORDER BY`
- Get an Index Only Scan from a covering index
- Watch a non-sargable predicate defeat an index

## Steps

### 1. Run the script

```bash
docker cp indexing.sql db-study-postgres:/tmp/indexing.sql
docker exec -it db-study-postgres psql -U study -d studydb -f /tmp/indexing.sql
```

It seeds 200,000 rows and runs the experiments in sequence. Scroll through the output and compare the plans.

### 2. What to look for

| Step | Before | After |
|------|--------|-------|
| 1 -> 2 | `Seq Scan on orders` | `Index Scan` / `Bitmap Heap Scan using idx_orders_customer` |
| 3 | Index Scan + a separate `Sort` | Index provides order, **no Sort node** |
| 4 | Index Scan + heap fetch | `Index Only Scan` (covering index) |
| 5 | `EXTRACT(year ...)` -> `Seq Scan` | rewrite as a range -> `Index Scan` |

### 3. Compare estimated vs actual rows

In each `EXPLAIN ANALYZE`, compare `rows=` (estimated) to `actual rows=`. A large gap means statistics are stale — `ANALYZE` fixes the planner's estimates (the script runs it after each index).

### 4. Experiment yourself

```sql
-- Try a low-selectivity predicate: the planner may PREFER a Seq Scan (correct!)
EXPLAIN ANALYZE SELECT * FROM orders WHERE status = 'paid';   -- ~25% of rows

-- Drop an index and watch the plan regress
DROP INDEX idx_orders_customer;
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 42;
```

## What to take away

The optimizer is **cost-based**: it uses an index only when it estimates that's cheaper than scanning. Selective predicates + the right index = fast; low-selectivity queries or non-sargable predicates fall back to scans.

## Cleanup

```sql
DROP TABLE IF EXISTS orders;
```

## Related Modules

- [Module 4 — Storage Engines & Indexing](../../modules/04-indexing.md)
- [Module 5 — Query Processing & Optimization](../../modules/05-query-optimization.md)
