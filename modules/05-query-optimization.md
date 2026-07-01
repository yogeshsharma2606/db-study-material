# Module 5 — Query Processing & Optimization

## TL;DR

A SQL query is **declarative** — you say *what*, the **query optimizer** decides *how*. It parses your SQL, generates candidate **execution plans**, estimates each plan's **cost** using table **statistics** (row counts, value distribution), and runs the cheapest. To optimize queries you read the plan (`EXPLAIN ANALYZE`), find the expensive operator (usually a seq scan, a bad join order, or a sort), and fix the root cause — most often a **missing/wrong index**, **stale statistics**, or a query that asks for too much.

## Concept

You never tell the database to "use this index" or "join in this order." You describe the result; the **cost-based optimizer (CBO)** chooses the physical plan. Understanding this is the difference between guessing and engineering.

The journey of a query:

1. **Parse** — validate syntax, resolve table/column names.
2. **Rewrite** — apply view expansion, predicate simplification.
3. **Plan/Optimize** — enumerate possible plans (which index, which join algorithm, which join order) and estimate the cost of each from statistics.
4. **Execute** — run the chosen plan, returning rows.

## How It Really Works (Internals)

### The optimizer pipeline

```mermaid
flowchart LR
    sql["SQL text"] --> parse["Parse + validate"]
    parse --> rewrite["Rewrite (views, simplification)"]
    rewrite --> plan["Plan search: indexes, join algos, join order"]
    plan --> cost["Cost estimate from statistics"]
    cost --> exec["Execute cheapest plan"]
    exec --> rows["Rows"]
```

### Cost is estimated from statistics

The optimizer doesn't know the data; it **estimates**. It keeps statistics per table/column: row count, number of distinct values, most-common values, and a histogram of the distribution. From these it predicts **cardinality** — how many rows each step produces — and picks the plan with the lowest estimated I/O+CPU cost. **If the statistics are stale, the estimates are wrong, and the plan is wrong.** `ANALYZE` (Postgres) / `ANALYZE TABLE` (MySQL) refreshes them; autovacuum usually does it automatically.

### Access methods

- **Sequential scan** — read the whole table. Best when returning a large fraction of rows or the table is tiny.
- **Index scan** — navigate the index, then fetch matching rows from the heap. Best for selective predicates.
- **Index-only scan** — answer entirely from a covering index; no heap access.
- **Bitmap scan** — build a bitmap of matching row locations from one or more indexes, then fetch in physical order (good for medium selectivity / combining indexes).

### Join algorithms (know all three)

| Algorithm | How it works | Best when |
|-----------|--------------|-----------|
| **Nested loop** | For each row in outer, probe inner (ideally via index) | One side small, inner has an index |
| **Hash join** | Build a hash table on the smaller side, probe with the larger | Large, unsorted inputs, equality joins |
| **Merge join** | Sort both inputs, merge in one pass | Inputs already sorted (e.g., on indexed keys) or sortable cheaply |

The optimizer also chooses **join order** — joining the most selective tables first shrinks intermediate results.

### Reading EXPLAIN

- `EXPLAIN` shows the plan + **estimates**; `EXPLAIN ANALYZE` actually runs it and shows **actual** rows/time. Compare estimated vs actual rows — a big gap means bad statistics (the #1 cause of bad plans).
- Read plans **inside-out / bottom-up**: the deepest/most-indented node runs first.
- Watch for: `Seq Scan` on a big table, a `Sort` that spills to disk, a nested loop with huge row counts, and estimated-vs-actual mismatches.

## Why / When / Trade-offs — the optimization checklist

When a query is slow, work down this list (it maps to "factors to consider when optimizing"):

1. **Measure first** — `EXPLAIN ANALYZE`. Never optimize by guessing. Find the dominant operator.
2. **Indexing** — is there an index matching the `WHERE`/`JOIN`/`ORDER BY`? Right columns, right order (leftmost-prefix)? Could a covering index make it index-only?
3. **Selectivity** — are you filtering early? Push predicates down; avoid `SELECT *`; fetch only needed columns/rows (`LIMIT`).
4. **Statistics** — are estimates close to actuals? Run `ANALYZE`; raise the statistics target for skewed columns.
5. **Sargability** — is the predicate index-usable? Avoid functions/casts on the column (`WHERE date(col)=...`), leading wildcards, and `OR` chains that defeat indexes.
6. **Joins** — correct join type? Are join keys indexed? Reduce the number/size of joins; pre-filter before joining.
7. **N+1 queries** — is the app firing one query per row in a loop? Batch into a single join/`IN` query (Module 13).
8. **Set-based, not row-based** — replace cursors/loops with a single set operation.
9. **Pagination** — `OFFSET` on deep pages re-scans; use keyset/seek pagination (`WHERE id > :last`).
10. **Caching / materialization** — if the same expensive result is read repeatedly, cache it or use a materialized view.
11. **Schema** — sometimes the fix is denormalization or partitioning, not the query (Modules 3, 11).

Trade-off awareness: each index you add to fix a read taxes writes; caching adds staleness; denormalization adds sync burden. Optimize the path that matters, measure the effect.

## Worked Scenario

A report times out: `SELECT c.name, SUM(o.total) FROM customers c JOIN orders o ON o.customer_id=c.id WHERE o.created_at >= '2026-01-01' GROUP BY c.name;`

1. `EXPLAIN ANALYZE`: **seq scan on orders (50M rows)** then hash aggregate; estimated rows wildly off from actual.
2. **Statistics**: `ANALYZE orders;` — estimates now realistic.
3. **Index**: `CREATE INDEX ON orders (created_at) INCLUDE (customer_id, total);` — the date filter is selective (only this year), so the planner switches to an index/bitmap scan, and `INCLUDE` makes it index-only (no heap fetch).
4. **Join**: `orders.customer_id` and `customers.id` are both indexed, so the optimizer picks a hash join on the now-small filtered set.
5. Re-run: seconds, not minutes. You fixed it by giving the optimizer better statistics and the right index, not by rewriting the SQL.

## Gotchas & Failure Modes

- **Stale statistics** — the single most common cause of a "suddenly slow" query after a big data change. `ANALYZE`.
- **Non-sargable predicates** — `WHERE YEAR(created_at)=2026` or `WHERE col + 0 = 5` disable indexes; rewrite as range predicates.
- **`SELECT *`** — pulls unneeded columns, prevents index-only scans, and bloats network/memory.
- **`OFFSET 100000 LIMIT 20`** — the engine still produces and discards 100k rows. Use keyset pagination.
- **Implicit type casts** — `WHERE varchar_col = 123` may cast the column and skip the index.
- **Optimizer hints abuse** — forcing a plan hides the real problem (bad stats/index) and rots as data grows. Fix the cause.
- **Testing on tiny data** — a seq scan looks fine on 1k rows and melts on 50M. Test with representative volume.

## Interview Q&A

**Q: What does a query optimizer do?**
A: It turns declarative SQL into a physical execution plan. It parses and rewrites the query, enumerates plans (which indexes, join algorithms, and join order), estimates each plan's cost from table statistics, and executes the cheapest. You specify what you want; it decides how.

**Q: How do you optimize a slow query? Walk me through it.**
A: Measure with EXPLAIN ANALYZE to find the dominant operator. Check for missing/wrong indexes on the WHERE/JOIN/ORDER BY columns, ensure predicates are sargable, refresh statistics, reduce returned columns/rows, fix N+1 patterns, and verify join types and order. Only after measuring do I change indexes, the query, or the schema — then re-measure.

**Q: What are the join algorithms and when is each used?**
A: Nested loop (small outer, indexed inner), hash join (large unsorted inputs on an equality key), merge join (inputs already sorted on the join key). The optimizer picks based on input sizes, indexes, and sort order.

**Q: What's the difference between EXPLAIN and EXPLAIN ANALYZE?**
A: EXPLAIN shows the planned operators and estimated costs/rows without running. EXPLAIN ANALYZE actually executes and reports real timing and row counts, so you can compare estimates to reality — a big gap signals stale statistics.

**Q: What makes a predicate "non-sargable"?**
A: Anything that prevents using an index on the column — wrapping it in a function (`lower(col)`, `date(col)`), arithmetic on it, a leading wildcard `LIKE '%x'`, or a type mismatch forcing a cast. Rewrite as a direct comparison or add an expression index.

**Q: Why would the optimizer choose a seq scan over an index?**
A: When the query returns a large fraction of the table, random index+heap I/O is more expensive than a sequential scan. That's often the correct choice. It can also happen wrongly due to stale statistics underestimating selectivity.
↳ *How do you fix the wrong case?* Run ANALYZE; if estimates are still off, increase the statistics target on the skewed column.

**Q: What's the N+1 query problem?**
A: Issuing one query to get N parent rows, then one query per row to fetch children — N+1 round trips. Fix by fetching everything in a single join or `WHERE id IN (...)` query (eager loading/batching).

## Verify

```sql
-- Compare plans before/after (Lab 02)
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE created_at >= '2026-01-01';

-- See estimated vs actual rows (gap => run ANALYZE)
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 42;

ANALYZE orders;                          -- refresh statistics

-- Non-sargable vs sargable
EXPLAIN SELECT * FROM orders WHERE EXTRACT(year FROM created_at) = 2026;  -- likely seq scan
EXPLAIN SELECT * FROM orders WHERE created_at >= '2026-01-01'
                              AND created_at <  '2027-01-01';            -- index-friendly
```

## Further Reading

- [PostgreSQL: Using EXPLAIN](https://www.postgresql.org/docs/current/using-explain.html)
- [PostgreSQL: Planner Statistics](https://www.postgresql.org/docs/current/planner-stats.html)
- [Use The Index, Luke! — The WHERE clause](https://use-the-index-luke.com/sql/where-clause)
- *Database Internals* — Alex Petrov (query execution)
