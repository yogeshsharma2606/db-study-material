# Module 11 — Partitioning & Sharding

## TL;DR

**Partitioning** splits one large dataset into smaller pieces. **Sharding** is partitioning **across multiple machines** so each holds a subset — the primary way to **scale writes and storage beyond one node**. The choice of **partition key** and **strategy** (range, hash, or directory) determines whether load spreads evenly or you get **hotspots**. Sharding's cost: **cross-shard queries, joins, and transactions become hard or impossible**, and **rebalancing** when you add nodes is operationally painful. Shard only when a single node (with replicas) truly can't cope.

## Concept

Replication (Module 10) copies the *whole* dataset to many nodes — great for reads and availability, useless for write/storage scaling. **Sharding** instead *divides* the data: each node (shard) stores and serves only its slice. Together, sharding + replication give you both write scaling and HA (each shard is itself replicated).

Terminology: **partitioning** is the general concept (can be within one node — e.g., Postgres declarative partitioning of a big table into monthly chunks); **sharding** specifically means partitioning **horizontally across servers**. (Horizontal = split rows across nodes; vertical = split columns/tables — different feature.)

The make-or-break decision is the **partition key (shard key)** and the **strategy** for mapping keys to shards.

## How It Really Works (Internals)

### Sharding strategies

```mermaid
flowchart TD
    data["Rows keyed by shard key"] --> strat{"Strategy"}
    strat -->|"Range"| range["Shard A: keys 1-1000<br/>Shard B: 1001-2000"]
    strat -->|"Hash"| hash["shard = hash(key) % N<br/>even spread"]
    strat -->|"Directory"| dir["Lookup table:<br/>key -> shard"]
```

**1. Range partitioning** — assign contiguous key ranges to shards (A: users 1-1M, B: 1M-2M; or by date: Jan, Feb...).
- Pro: efficient **range scans** (`WHERE date BETWEEN`) hit few shards; easy to add a new range.
- Con: **hotspots** — sequential keys (auto-increment ids, timestamps) all land on the newest shard, so one shard takes all the load.

**2. Hash partitioning** — `shard = hash(key) % N`. Spreads keys uniformly.
- Pro: **even load distribution**, no sequential hotspots.
- Con: **range queries scatter** across all shards; **resharding is brutal** — changing N with plain modulo remaps almost every key.

**3. Consistent hashing** — hash keys and nodes onto a ring; a key goes to the next node clockwise. Adding/removing a node only remaps the keys between it and its neighbor (≈1/N), not everything. This is how Dynamo/Cassandra avoid the modulo-resharding catastrophe. **Virtual nodes** smooth out imbalance.

**4. Directory-based** — a lookup service maps key -> shard explicitly.
- Pro: full flexibility, easy rebalancing (just update the map).
- Con: the directory is an extra hop and a potential single point of failure/bottleneck.

### Choosing the shard key

This is the most important decision. A good shard key:

- **Has high cardinality** (many distinct values) so data spreads.
- **Has even access distribution** (no single value gets most traffic).
- **Matches the dominant query** so most queries hit **one shard** (e.g., shard by `tenant_id` if queries are per-tenant).

A bad key (low cardinality, or monotonically increasing) creates hotspots and forces scatter-gather queries.

### Why cross-shard operations are hard

- **Joins** across shards require pulling data from multiple nodes and joining in the app/coordinator — slow, sometimes infeasible. So you often **denormalize** to keep related data co-located, or duplicate small reference tables on every shard.
- **Transactions** spanning shards need distributed transactions (2PC) or sagas — expensive and avoided where possible. ACID is easy within a shard, hard across.
- **Aggregations** (`COUNT`, `GROUP BY`) become **scatter-gather**: query every shard, merge results.
- **Secondary indexes** on non-shard-key columns either become per-shard (local, requires scatter) or global (extra structure to maintain).

### Rebalancing

When you add capacity, data must move to new shards without huge downtime or remapping everything. Plain `hash % N` is the anti-pattern (changes N -> remap all). Solutions: **consistent hashing**, **fixed large number of partitions** assigned to nodes (e.g., 1024 partitions mapped to N nodes; move partitions, not keys — Cassandra/Riak/Elasticsearch style), or directory-based remapping.

## Why / When / Trade-offs

- **Don't shard until you must.** A single Postgres node with read replicas handles enormous load. Sharding adds permanent complexity (routing, cross-shard pain, ops). Exhaust vertical scaling, indexing, caching, and read replicas first.
- **Shard when** write throughput or dataset size exceeds one node, or you need data residency per region/tenant.
- **Range vs hash:** range for time-series/range-query workloads (accept hotspot management); hash/consistent-hash for uniform key-value access (accept scatter for range queries).
- **Pick the shard key around your access pattern** so the common query is single-shard. Getting this wrong is expensive to fix (resharding).
- **Sharding + replication together:** each shard is replicated for HA. This is the standard large-scale topology.

## Worked Scenario

A multi-tenant SaaS app's Postgres is saturated: 10 TB, write-bound.

1. **Choose the shard key:** `tenant_id`. Almost every query is scoped to one tenant, so they'll be **single-shard** — no scatter-gather. High cardinality (thousands of tenants).
2. **Strategy:** hash on `tenant_id` (even spread) — or directory-based if a few "whale" tenants need isolation onto dedicated shards (hybrid).
3. **Co-locate:** all of a tenant's tables shard by the same `tenant_id`, so joins stay within a shard.
4. **Handle the whale problem:** one giant tenant could overload its shard (a hotspot even with hashing). Use directory mapping to place big tenants on their own shards.
5. **Cross-tenant analytics** (rare, e.g., "total revenue across all tenants") becomes scatter-gather or, better, runs against a separate OLAP warehouse fed by ETL — don't make the sharded OLTP store do analytics.
6. **Each shard is replicated** (primary + replica) for availability.

The key insight: choosing `tenant_id` made the *common* path single-shard; the *rare* cross-tenant path was pushed to a different system instead of degrading everything.

## Gotchas & Failure Modes

- **Hotspots from a bad shard key** — monotonically increasing keys (auto-increment, timestamp) with range partitioning send all writes to one shard. Use hashing or a composite key.
- **The celebrity/whale problem** — one value (a huge tenant, a viral user) overwhelms its shard even with good hashing. Needs special handling (split that key, dedicated shard).
- **`hash % N` resharding** — adding a node remaps nearly all keys, causing a massive data shuffle. Use consistent hashing or fixed-partition assignment.
- **Cross-shard joins/transactions** — if your queries constantly span shards, you chose the wrong shard key (or shouldn't have sharded). Co-locate related data.
- **Scatter-gather latency** — a query hitting all shards is as slow as the slowest shard and doesn't scale. Design so common queries are single-shard.
- **Rebalancing downtime** — naive rebalancing locks/moves huge data. Plan for online rebalancing from day one.
- **Lost global constraints** — a `UNIQUE` across all shards isn't enforceable cheaply; uniqueness is only per-shard unless you add a global service.

## Interview Q&A

**Q: What's the difference between replication and sharding?**
A: Replication copies the entire dataset to multiple nodes — it scales reads and provides availability but not write/storage capacity. Sharding splits the dataset so each node holds a subset — it scales writes and storage. They're complementary: you shard for capacity and replicate each shard for availability.

**Q: What's the difference between partitioning and sharding?**
A: Partitioning is the general concept of splitting a dataset into pieces (can be within a single node, like Postgres table partitioning). Sharding is partitioning horizontally across multiple machines. Horizontal partitioning splits rows; vertical splits columns/tables.

**Q: What sharding strategies exist and their trade-offs?**
A: Range (contiguous key ranges) — great for range queries but prone to hotspots on sequential keys. Hash (hash(key) % N) — even distribution but range queries scatter and resharding is costly. Consistent hashing — even distribution with minimal remapping when nodes change. Directory-based — a lookup map gives flexibility at the cost of an extra hop/SPOF.

**Q: How do you choose a shard key?**
A: High cardinality, even access distribution (no hotspots), and alignment with the dominant query so most queries hit a single shard. For multi-tenant apps, tenant_id is often ideal because queries are tenant-scoped. A bad key (low cardinality or monotonic) causes hotspots and scatter-gather.

**Q: Why is consistent hashing better than modulo hashing for sharding?**
A: With `hash % N`, changing N remaps almost every key, forcing a massive data move. Consistent hashing places keys and nodes on a ring so adding/removing a node only relocates the keys between it and its neighbor (~1/N), making scaling far cheaper. Virtual nodes balance the distribution.

**Q: What becomes hard once you shard?**
A: Cross-shard joins, transactions, aggregations, global unique constraints, and secondary indexes on non-shard-key columns. These turn into scatter-gather or distributed transactions. You mitigate by co-locating related data, denormalizing, and pushing cross-shard analytics to a separate OLAP system.
↳ *How do you do a transaction across shards?* Two-phase commit (slow, blocking) or a saga with compensating actions; ideally redesign so the transaction stays within one shard.

**Q: When should you shard?**
A: As a last resort — when a single node plus vertical scaling, indexing, caching, and read replicas can't handle the write throughput or data size, or you need regional data residency. Sharding adds permanent complexity, so delay it as long as feasible.

## Verify

```sql
-- Postgres declarative partitioning (partitioning within a node) - Lab 05
CREATE TABLE events (id BIGINT, created_at DATE, payload TEXT)
  PARTITION BY RANGE (created_at);
CREATE TABLE events_2026_01 PARTITION OF events
  FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');
CREATE TABLE events_2026_02 PARTITION OF events
  FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');

-- Partition pruning: planner touches only the relevant partition
EXPLAIN SELECT * FROM events WHERE created_at = '2026-01-15';
```

```javascript
// MongoDB sharding (across nodes) - concept
sh.enableSharding("studydb")
sh.shardCollection("studydb.events", { tenant_id: "hashed" })
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 6 (Partitioning)
- [PostgreSQL: Table Partitioning](https://www.postgresql.org/docs/current/ddl-partitioning.html)
- [MongoDB: Sharding](https://www.mongodb.com/docs/manual/sharding/)
- [Consistent Hashing explained](https://www.toptal.com/big-data/consistent-hashing)
