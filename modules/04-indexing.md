# Module 4 — Storage Engines & Indexing

## TL;DR

An **index** is an auxiliary data structure that turns "scan every row" (O(n)) into "navigate directly" (O(log n) or O(1)). The three workhorses: **B-Tree** (sorted, supports ranges and equality — the default), **Hash** (equality only, O(1)), and **LSM-tree** (write-optimized, used by Cassandra/RocksDB/modern NoSQL). Every index speeds reads but **slows writes and costs storage**, because each write must update each index. Senior skill: knowing *which* index, on *which* columns, and *when not* to add one.

## Concept

Without an index, finding rows means a **full table scan** — read every row and test the predicate. An index is a separate, ordered (or hashed) structure mapping column values to row locations, so the engine jumps straight to matches.

The fundamental trade-off: **indexes make reads faster and writes slower.** A table with five indexes must update five extra structures on every `INSERT`/`UPDATE`/`DELETE`. Indexes also consume disk and memory. So you index the columns you filter/join/sort on — and no more.

Two physical layouts matter:

- **Heap table** (Postgres) — rows live in an unordered heap; every index (including the PK) points into it.
- **Clustered/index-organized table** (InnoDB/MySQL, SQL Server) — the table *is* the primary-key B-Tree; rows are stored in PK order. Secondary indexes store the PK, not a physical pointer.

## How It Really Works (Internals)

### B-Tree (the default, ~99% of indexes)

A **B-Tree** (specifically B+Tree) is a balanced, sorted tree with a high fan-out. Internal nodes hold keys that guide the search; leaf nodes hold the indexed values in sorted order, linked together.

```mermaid
flowchart TD
    root["Root: [50]"] --> a["[20, 35]"]
    root --> b["[70, 90]"]
    a --> l1["leaves 1..19"]
    a --> l2["leaves 20..34"]
    a --> l3["leaves 35..49"]
    b --> l4["leaves 50..69"]
    b --> l5["leaves 70..89"]
    b --> l6["leaves 90+"]
```

- **Lookup** is O(log n): a few node hops from root to leaf. Because nodes are wide (hundreds of keys), even a billion rows is ~4-5 levels deep.
- **Range scans are cheap**: leaves are sorted and linked, so `WHERE created_at BETWEEN x AND y` walks the leaf chain.
- **Supports** equality (`=`), ranges (`<`, `>`, `BETWEEN`), prefix `LIKE 'abc%'`, and `ORDER BY` (the data is already sorted).
- **Reads vs writes**: balanced and read-optimized; inserts may split nodes (some write cost) but stay balanced.

### Hash index

A **hash index** stores `hash(value) -> row location`. Lookup is O(1) for **equality only** — no ranges, no ordering, no prefix matching. Useful for exact-match lookups on large columns; in practice B-Tree is so good that hash indexes are niche (Postgres supports them but B-Tree is usually preferred).

### LSM-Tree (Log-Structured Merge-Tree) — the write-optimized family

Used by **Cassandra, RocksDB, LevelDB, ScyllaDB, and many NoSQL/time-series engines**. Optimized for **high write throughput**.

```mermaid
flowchart TD
    write["Write"] --> memtable["Memtable (in-memory, sorted)"]
    write --> wal["WAL (durability)"]
    memtable -->|"flush when full"| sst0["SSTable (immutable, on disk)"]
    sst0 --> compact["Background compaction merges SSTables"]
    read["Read"] --> memtable
    read --> bloom["Bloom filters -> relevant SSTables"]
```

- **Writes** go to an in-memory sorted **memtable** (plus a WAL for durability) — sequential, fast, no in-place updates.
- When the memtable fills, it's flushed to an immutable on-disk **SSTable**. Updates/deletes are new entries (deletes are **tombstones**); nothing is overwritten in place.
- **Reads** check the memtable, then SSTables newest-to-oldest, using **Bloom filters** to skip SSTables that can't contain the key.
- **Compaction** runs in the background, merging SSTables and dropping superseded/tombstoned rows.
- **Trade-off:** excellent **write amplification** characteristics and sequential I/O (great for writes), but reads can touch multiple SSTables (**read amplification**), and compaction consumes I/O. B-Trees are the opposite: read-optimized, in-place updates, more write cost.

### B-Tree vs LSM in one table

| Aspect | B-Tree | LSM-Tree |
|--------|--------|----------|
| Optimized for | Reads | Writes |
| Writes | In-place, random I/O | Append-only, sequential I/O |
| Reads | One structure, predictable | May check memtable + several SSTables |
| Space | Fragmentation/fill factor | Temporary duplication until compaction |
| Used by | Postgres, MySQL/InnoDB, most RDBMS | Cassandra, RocksDB, Bigtable, LevelDB |

### Composite & covering indexes

- **Composite index** `(a, b, c)` — sorted by a, then b, then c. The **leftmost-prefix rule**: it can serve filters on `a`, `a,b`, or `a,b,c`, but **not** `b` alone. Column order is everything.
- **Covering index** — includes all columns a query needs (`INCLUDE` in Postgres/SQL Server) so the engine answers from the index without touching the table (an **index-only scan**).
- **Partial index** — indexes only rows matching a condition (`WHERE status='active'`), smaller and faster for skewed predicates.

## Why / When / Trade-offs

- **Index columns used in** `WHERE`, `JOIN` conditions, `ORDER BY`, and foreign keys.
- **Composite over multiple single-column indexes** when queries filter on several columns together — but order columns by selectivity/usage and respect the leftmost-prefix rule.
- **Don't index** low-cardinality columns alone (a boolean `is_active` index rarely helps — the optimizer scans anyway), tiny tables, or write-hot tables where each index taxes every insert.
- **Hash vs B-Tree**: B-Tree unless you only ever do equality and have measured a benefit.
- **B-Tree-based RDBMS vs LSM-based NoSQL**: pick LSM-backed stores for write-saturated workloads (telemetry, logs, event streams); B-Tree RDBMS for mixed read/write with range queries and joins.

## Worked Scenario

A query `SELECT * FROM orders WHERE customer_id = 42 AND status = 'shipped' ORDER BY created_at DESC LIMIT 20` is slow on a 50M-row table.

1. `EXPLAIN ANALYZE` shows a **sequential scan** + sort — no usable index.
2. Add a composite index matching the access pattern:
   `CREATE INDEX ON orders (customer_id, status, created_at DESC);`
3. Now the planner does an **index range scan**: jump to `customer_id=42, status='shipped'`, read the already-sorted `created_at` leaves backwards, stop after 20. No sort, no table-wide scan.
4. If the query selects only a few columns, add `INCLUDE (total, ...)` to make it index-only and skip heap fetches entirely.

Column order matters: `(customer_id, status, created_at)` serves this query; `(created_at, customer_id, status)` would not let it jump to the customer efficiently.

## Gotchas & Failure Modes

- **Function/expression kills index use**: `WHERE lower(email) = 'a@b.com'` won't use an index on `email`. Use an **expression index** `(lower(email))` or store normalized.
- **Leading wildcard**: `LIKE '%term'` can't use a B-Tree (no known prefix). Use full-text/trigram indexes.
- **Type mismatch / implicit cast** in a predicate can disable the index.
- **Over-indexing**: every extra index slows writes and bloats storage; unused indexes are pure cost. Audit with `pg_stat_user_indexes`.
- **Leftmost-prefix surprises**: an index on `(a,b)` does nothing for a query filtering only on `b`.
- **Stale statistics**: the planner may ignore a perfectly good index if `ANALYZE` hasn't run and its row estimates are wrong (Module 5).
- **Low-cardinality single-column index**: indexing a 2-value column alone usually isn't worth it.

## Interview Q&A

**Q: What is an index and what's the trade-off?**
A: A secondary data structure mapping column values to row locations so lookups avoid full scans — O(log n) for B-Tree, O(1) for hash. The trade-off is slower writes (each index updates on every write) and extra storage. You index read-hot filter/join/sort columns, not everything.

**Q: B-Tree vs Hash index?**
A: B-Tree is sorted, so it handles equality, ranges, prefix matches, and ORDER BY — the universal default. Hash is O(1) but equality-only with no ordering or ranges. B-Tree is preferred unless you exclusively do exact-match lookups and measured a win.

**Q: What is an LSM-tree and why do NoSQL stores use it?**
A: A Log-Structured Merge-tree buffers writes in an in-memory memtable (plus WAL), flushes to immutable sorted SSTables, and merges them via background compaction. Writes are sequential and fast — ideal for write-heavy workloads like Cassandra. The cost is read amplification (a read may check several SSTables, mitigated by Bloom filters) and compaction I/O. B-Trees are the read-optimized, in-place counterpart.

**Q: Clustered vs non-clustered index?**
A: A clustered index defines the physical row order (the table *is* the index, like InnoDB's PK); there can be only one. Non-clustered/secondary indexes are separate structures pointing back to the row (heap location, or the PK in clustered tables). Postgres uses heap tables, so all its indexes are secondary.

**Q: What's a composite index and the leftmost-prefix rule?**
A: An index on multiple columns sorted by the column order. It can satisfy queries filtering on a leading prefix of those columns — `(a,b,c)` serves filters on `a`, `a+b`, `a+b+c`, but not `b` alone. So order columns to match your query patterns.

**Q: What's a covering index?**
A: An index that contains every column a query needs, so it's answered entirely from the index (index-only scan) without reading the table heap — eliminating random heap I/O.
↳ *How do you know a query is covered?* EXPLAIN shows an "Index Only Scan" and the planner needs no heap fetch.

**Q: Why might an index not be used?**
A: Low selectivity (scanning is cheaper), a function/cast on the column, a leading wildcard, stale statistics, or the query returning a large fraction of rows. The optimizer is cost-based and may correctly choose a seq scan.

## Verify

```sql
-- See a seq scan, then add an index and watch the plan change (Lab 02)
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 42;

CREATE INDEX idx_orders_customer ON orders (customer_id);
ANALYZE orders;
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 42;   -- now Index Scan

-- Composite + covering
CREATE INDEX idx_orders_cust_status_created
  ON orders (customer_id, status, created_at DESC) INCLUDE (total);

-- Find unused indexes
SELECT relname, indexrelname, idx_scan
FROM pg_stat_user_indexes ORDER BY idx_scan ASC;
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 3 (B-Trees vs LSM-Trees, SSTables)
- [Use The Index, Luke!](https://use-the-index-luke.com/) — the definitive practical guide
- [PostgreSQL: Index Types](https://www.postgresql.org/docs/current/indexes-types.html)
- [RocksDB Wiki: LSM-tree](https://github.com/facebook/rocksdb/wiki/Leveled-Compaction)
