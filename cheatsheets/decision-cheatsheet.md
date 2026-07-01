# Decision Cheatsheet

The reference tables you want in your head walking into an interview.

---

## Isolation levels vs anomalies

| Isolation Level | Dirty Read | Non-Repeatable Read | Phantom Read | Notes |
|-----------------|:----------:|:-------------------:|:------------:|-------|
| Read Uncommitted | yes | yes | yes | Rarely used; Postgres treats it as Read Committed |
| Read Committed | no | yes | yes | Default in Postgres/Oracle/SQL Server |
| Repeatable Read | no | no | yes* | Default in MySQL/InnoDB; *Postgres prevents phantoms too |
| Serializable | no | no | no | Full isolation; may abort txns (retry needed) |

Also not covered by the standard table:
- **Lost update** — possible at Read Committed/Repeatable Read; prevent with atomic update, `FOR UPDATE`, or Serializable.
- **Write skew** — possible up to Snapshot Isolation/Repeatable Read; only **Serializable** prevents it.

**Pick the lowest level that protects your invariant.** Use explicit locks (`SELECT ... FOR UPDATE`) or atomic statements for specific hotspots instead of globally raising isolation.

---

## ACID vs BASE

| | ACID (strong) | BASE (eventual) |
|---|---|---|
| Priority | Consistency / correctness | Availability / scale |
| Reads | Always latest | May be stale, converge |
| Writes | Coordinated/synchronous | Async propagation |
| Under partition | May reject (CP) | Stays up (AP) |
| Typical | Postgres, MySQL, Spanner | Cassandra, DynamoDB, Riak |
| Use for | Money, inventory, bookings | Feeds, carts, counters, telemetry |

Consistency is a spectrum: strong -> bounded staleness -> causal -> read-your-writes / monotonic reads -> eventual.

---

## CAP quadrants (choose during a partition)

```
              Consistency (C)
                    |
        CP          |          (CA = single node only,
   etcd, ZooKeeper, |           not a real distributed option)
   HBase, MongoDB   |
   (reject to stay  |
    consistent)     |
--------------------+------------------- Availability (A)
                    |
                    |          AP
                    |   Cassandra, DynamoDB,
                    |   Riak (serve stale,
                    |    reconcile later)
                    |
            Partition tolerance (P) is mandatory
```

- Partitions are unavoidable -> keep **P**, choose **C or A** during a partition.
- **PACELC**: if Partition -> A vs C; **Else** -> **Latency vs C** (strong consistency costs latency even with no failure).
- Tunable consistency (quorums) lets one system pick CP/AP **per request**.

---

## Replication topologies

| Topology | Writes | Pros | Cons | Examples |
|----------|--------|------|------|----------|
| Single-leader | One node | Simple, consistent, read-scaling | Write bottleneck, failover | Postgres, MySQL, MongoDB RS |
| Multi-leader | Several nodes | Local low-latency writes, regional HA | Write conflicts to resolve | Multi-DC setups |
| Leaderless/quorum | Any node | Highly available, tunable | Complex semantics, conflicts | Cassandra, DynamoDB, Riak |

- **Sync** = no data loss, higher latency, blocks on slow follower. **Async** = fast, risks loss + stale reads. **Semi-sync** = one sync follower + rest async.
- **Quorum:** `R + W > N` => strong reads. Common: N=3, W=2, R=2.
- Replication scales **reads**; sharding scales **writes**.

---

## Sharding strategies

| Strategy | Distribution | Range queries | Rebalancing | Hotspot risk |
|----------|--------------|---------------|-------------|--------------|
| Range | Contiguous ranges | Efficient (few shards) | Easy (add range) | High (sequential keys) |
| Hash (mod N) | Even | Scatter all shards | Painful (remap ~all) | Low |
| Consistent hashing | Even | Scatter | Easy (~1/N moves) | Low |
| Directory | Arbitrary (lookup map) | Depends | Easy (update map) | Low (manual) |

**Shard key:** high cardinality + even access + aligns with dominant query (so common queries are single-shard). `tenant_id` is the classic good choice.

---

## SQL vs NoSQL selection

| Need | Choose |
|------|--------|
| Multi-row ACID transactions | Relational (or distributed SQL) |
| Unknown / ad-hoc queries, joins | Relational |
| Strong integrity / constraints | Relational |
| Self-contained docs, flexible schema | Document (MongoDB) |
| Simple key lookups, cache, sessions | Key-value (Redis/DynamoDB) |
| Massive write volume, time-series | Wide-column (Cassandra) |
| Relationship traversal | Graph (Neo4j) |
| Heavy analytics / aggregation | Columnar OLAP (BigQuery/ClickHouse) |
| Horizontal write scale + HA | NoSQL or sharded/distributed SQL |

**Default to relational; justify NoSQL with a concrete reason (access pattern, scale, data shape, consistency tolerance) — not fashion.**

### The 5 factors to weigh
1. Data shape & relationships
2. Access patterns (ad-hoc vs known)
3. Consistency requirements
4. Scale (throughput & size)
5. Ops / team / ecosystem

---

## Index type chooser

| Index | Use for | Not for |
|-------|---------|---------|
| B-Tree | equality, ranges, ORDER BY, prefixes | nothing common (universal default) |
| Hash | exact-match only | ranges, ordering, prefixes |
| LSM-tree (engine) | write-heavy workloads | low read amplification needs |
| Composite | multi-column filters (leftmost-prefix) | filtering on a non-leading column alone |
| Covering (INCLUDE) | making a query index-only | wide column sets (bloats index) |
| Partial | skewed predicates (status='active') | uniform predicates |
| Expression | func(col) predicates (lower(email)) | plain column lookups |
| Full-text / trigram | text search, leading `%wildcard` | exact equality |

---

## Query optimization checklist (in order)

1. **Measure** — `EXPLAIN ANALYZE`; find the dominant operator; compare estimated vs actual rows.
2. **Index** — right columns/order for `WHERE`/`JOIN`/`ORDER BY`? Covering possible?
3. **Selectivity** — filter early; avoid `SELECT *`; `LIMIT`.
4. **Statistics** — `ANALYZE`; raise stats target on skewed columns.
5. **Sargability** — no `func(col)`, casts, or leading wildcards in predicates.
6. **Joins** — right type/order; join keys indexed; pre-filter before joining.
7. **N+1** — batch into one join / `IN` query.
8. **Set-based** — replace loops/cursors with set operations.
9. **Pagination** — keyset, not deep `OFFSET`.
10. **Cache / materialize** — for repeated expensive reads.
11. **Schema** — denormalize or partition if the query can't be fixed.

---

## Scaling ladder (cheapest first)

```
1. Optimize queries + indexes   (minutes, often 10-100x)
2. Cache hot reads              (Redis, cache-aside + TTL)
3. Connection pooling           (PgBouncer / HikariCP)
4. Vertical scaling             (bigger box)
5. Read replicas                (scale reads; mind lag)
6. Sharding                     (scale writes; last resort)
```

Always **measure before and after**. Don't shard before you've exhausted 1-5.
