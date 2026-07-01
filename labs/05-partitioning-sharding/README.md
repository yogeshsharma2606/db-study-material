# Lab 05 — Partitioning & Sharding

Use PostgreSQL **declarative range partitioning** to split a big table by month, watch **partition pruning** in action, then read the **sharding concepts** for scaling across machines.

## Objectives

- Create a range-partitioned table (one partition per month)
- See rows routed to the correct partition automatically
- Observe partition pruning in `EXPLAIN`
- Drop old data instantly by detaching a partition
- Understand how partitioning (one node) relates to sharding (many nodes)

## Part A — Partitioning (hands-on, uses Lab 00 Postgres)

### 1. Run the script

```bash
docker cp partitioning.sql db-study-postgres:/tmp/partitioning.sql
docker exec -it db-study-postgres psql -U study -d studydb -f /tmp/partitioning.sql
```

### 2. What to look for

- The `GROUP BY tableoid` query shows rows physically distributed across `events_2026_01/02/03`.
- The query filtered on `created_at = '2026-01-15'` shows a plan that scans **only one partition** — this is **partition pruning**.
- The query filtered on `payload` (not the partition key) scans **all** partitions — no pruning. This mirrors the sharding lesson: queries that don't include the partition/shard key can't be localized.
- `DETACH PARTITION` + `DROP TABLE` removes a month of data instantly, with no expensive `DELETE`.

## Part B — Sharding (concepts)

Partitioning above happened **within one node**. **Sharding** is the same idea **across machines**, to scale writes and storage beyond one box.

```mermaid
flowchart TD
    rows["Rows keyed by shard key"] --> s{"Strategy"}
    s -->|Range| r["Shard A: Jan-Jun, Shard B: Jul-Dec"]
    s -->|Hash| h["shard = hash(key) % N (even spread)"]
    s -->|Consistent hash| c["ring: add node moves ~1/N keys"]
    s -->|Directory| d["lookup map: key -> shard"]
```

Key points to recite:
- **Shard key** must have high cardinality, even access, and align with the dominant query so most queries hit one shard.
- **Range** is good for range scans but hotspot-prone on sequential keys; **hash** spreads evenly but scatters range queries and makes `% N` resharding painful; **consistent hashing** minimizes data movement when nodes change.
- Once sharded, **cross-shard joins/transactions/aggregations** become hard (scatter-gather or 2PC). Co-locate related data; push analytics to OLAP.

### MongoDB sharding (illustrative — needs a sharded cluster, not in Lab 00)

```javascript
sh.enableSharding("studydb")
sh.shardCollection("studydb.events", { tenant_id: "hashed" })   // hash-sharded
db.events.getShardDistribution()
```

## What to take away

Partitioning and sharding both split data; partitioning is within a node (pruning, easy data lifecycle), sharding is across nodes (write/storage scale, at the cost of cross-shard operations). The shard/partition key choice determines whether your common queries stay localized.

## Cleanup

```sql
DROP TABLE IF EXISTS events CASCADE;
```

## Related Modules

- [Module 11 — Partitioning & Sharding](../../modules/11-sharding.md)
- [Module 10 — Replication](../../modules/10-replication.md)
