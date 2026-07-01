# Module 10 — Replication

## TL;DR

**Replication** keeps copies of data on multiple nodes for **high availability, read scaling, and disaster recovery**. The main topologies: **single-leader** (one node takes writes, replicates to followers — the RDBMS default), **multi-leader** (several nodes accept writes, used across regions), and **leaderless/quorum** (any node, with **R + W > N** for consistency — Dynamo/Cassandra). The central trade-off is **synchronous** (safe, slower, can block) vs **asynchronous** (fast, but risks data loss and serves stale reads via **replication lag**).

## Concept

Replication = maintaining the same data on more than one node. It buys you:

- **High availability** — if one node dies, another has the data and can take over (**failover**).
- **Read scalability** — spread read traffic across replicas (writes still go to the leader).
- **Disaster recovery / geo-locality** — copies in other regions survive a datacenter loss and serve nearby users with lower latency.

The hard part is keeping copies in agreement while nodes and networks fail.

## How It Really Works (Internals)

### Single-leader (primary/replica) replication

The default for PostgreSQL, MySQL, MongoDB replica sets, etc.

```mermaid
flowchart TD
    client["Client writes"] --> leader["Leader (primary)"]
    leader -->|"replication log / WAL stream"| f1["Follower 1 (read replica)"]
    leader -->|"replication log / WAL stream"| f2["Follower 2 (read replica)"]
    reads["Read clients"] --> f1
    reads --> f2
```

- All **writes go to the leader**; it streams its change log (Postgres WAL, MySQL binlog) to **followers**, which replay it.
- **Reads can go to followers** (read scaling), but followers may be **behind** -> stale reads.
- On leader failure, a **failover** promotes a follower to leader.

### Synchronous vs asynchronous

| | Synchronous | Asynchronous |
|---|---|---|
| Commit waits for | Follower(s) to confirm | Nothing (acks immediately) |
| Durability on leader loss | No data loss (follower has it) | May lose recent writes |
| Latency | Higher (network round-trip) | Lower |
| Risk | A slow/down follower blocks writes | Replication lag, stale reads |

Real systems often use **semi-synchronous**: one synchronous follower (durability) plus others async (don't block on all).

### Replication lag and its anomalies

With async followers, a replica trails the leader by some **lag**. This breaks naive read-from-replica:

- **Read-your-writes violation** — you write to the leader, then read from a lagging follower and don't see your own change. Fix: read-your-own-writes from the leader, or sticky-route the user.
- **Monotonic reads violation** — two reads hit two followers with different lag; the second looks "older." Fix: pin a user to one replica.
- **Consistent prefix violation** — causally related writes seen out of order. Fix: causal tracking.

### Multi-leader replication

Multiple nodes accept writes (e.g., one leader per region), replicating to each other.

- **Pros**: writes are local/fast per region; survives a region outage for writes.
- **Cons**: **write conflicts** — the same row edited in two regions. Must resolve via last-write-wins (lossy), version vectors, or CRDTs. Used in multi-datacenter setups and offline-sync apps (e.g., calendar on multiple devices).

### Leaderless / quorum replication (Dynamo-style)

No designated leader; the client (or a coordinator) writes to **all N replicas** and waits for **W** acks; reads query **R** replicas and take the newest.

- **Quorum rule:** if **R + W > N**, every read overlaps at least one node with the latest write -> strong-ish consistency. If `R + W <= N`, faster but eventual.
- Common: N=3, W=2, R=2. Tunable per request (this is the knob behind Module 8/9's tunable consistency).
- Stale/missing replicas are repaired via **read repair** (fix on read) and **anti-entropy** (background sync). Used by Cassandra, DynamoDB, Riak.

```mermaid
flowchart LR
    w["Write to N=3 replicas"] --> q["Wait for W=2 acks"]
    r["Read from R=2 replicas"] --> newest["Return newest version"]
    note["R + W > N (2+2>3) => overlap => consistent"]
```

## Why / When / Trade-offs

- **Single-leader** is the simplest and most common — strong consistency on the leader, easy reasoning, read scaling via replicas. Limitation: the leader is a write bottleneck and a failover point.
- **Synchronous replication** when you cannot lose committed data (finance) — accept higher latency and that a stuck follower can stall writes (mitigate with semi-sync).
- **Async replication** when low write latency and read scaling matter and you can tolerate small data-loss windows and stale reads (most web apps). Manage lag explicitly.
- **Multi-leader** for multi-region write locality or offline-first apps — only if you can handle conflict resolution.
- **Leaderless/quorum** for always-on, horizontally scalable writes with tunable consistency — at the cost of more complex semantics and conflict handling.
- **Replication scales reads, not writes.** To scale writes you need **sharding** (Module 11). Replication and sharding are usually combined.

## Worked Scenario

A web app's database is read-heavy (95% reads). It's on a single Postgres primary that's CPU-bound.

1. **Add read replicas** (async streaming replication). Route analytics and most `SELECT`s to replicas; writes and read-after-write to the primary.
2. **Hit a bug:** users update their profile, get redirected, and the profile page (served from a replica) shows the *old* data — replication lag + read-your-writes violation.
3. **Fix:** for the short window after a write, route that user's reads to the primary (or use Postgres's `synchronous_commit`/`remote_apply` for that session), then fall back to replicas.
4. **Plan for failover:** configure automated promotion (Patroni/repmgr) so a replica becomes primary if the primary dies, and ensure the app reconnects to the new primary.
5. **When writes eventually become the bottleneck**, introduce sharding (Module 11) — replication alone won't help write throughput.

## Gotchas & Failure Modes

- **Stale reads from replicas** — the default surprise of async replication. Decide per query whether staleness is acceptable; route read-after-write to the leader.
- **Replication lag spikes** under heavy write load or long-running queries on the replica — monitor lag (`pg_stat_replication`) and alert.
- **Split-brain** — a botched failover promotes two leaders; both accept writes and diverge. Use proper consensus/fencing (a single promotion authority) to prevent it.
- **Failover data loss with async** — promoting a follower that hadn't received the last writes silently loses them. Use synchronous/semi-sync for critical data.
- **Multi-leader conflict resolution is hard** — last-write-wins quietly drops data; design conflict handling deliberately.
- **Quorum math mistakes** — `R + W <= N` gives eventual consistency even when you thought it was strong. For strong reads ensure `R + W > N` (and `W > N/2` for write safety).
- **Treating replicas as backups** — replication faithfully copies your mistakes (a `DELETE` replicates instantly). You still need real backups + PITR.

## Interview Q&A

**Q: Why replicate data?**
A: For high availability (survive node failure via failover), read scalability (serve reads from multiple replicas), lower latency (geo-local copies), and disaster recovery. The challenge is keeping copies consistent as nodes and networks fail.

**Q: Synchronous vs asynchronous replication?**
A: Synchronous: the leader waits for follower(s) to confirm before acking the commit — no data loss on leader failure, but higher latency and a slow follower can block writes. Asynchronous: the leader acks immediately and replicates in the background — low latency but risks losing recent writes on failover and serves stale reads. Semi-sync is a common middle ground.

**Q: What is replication lag and what problems does it cause?**
A: The delay before a follower reflects the leader's writes. It causes stale reads, read-your-writes violations (you don't see your own write), and monotonic-read violations (reads appear to go backwards). Mitigate by routing read-after-write to the leader or pinning a user to one replica.

**Q: Compare single-leader, multi-leader, and leaderless replication.**
A: Single-leader: one node takes writes, replicates to followers — simple, consistent, common, but a write bottleneck. Multi-leader: several nodes accept writes (e.g., per region) — local low-latency writes but requires conflict resolution. Leaderless/quorum: any node, with R+W>N for consistency — highly available and tunable, but more complex semantics. 

**Q: Explain quorum consistency (R + W > N).**
A: With N replicas, writes need W acks and reads query R nodes. If R + W > N, the read set and the latest write set overlap by at least one node, so reads see the latest value. Lower R/W means lower latency but eventual consistency. E.g., N=3, W=2, R=2.
↳ *What repairs stale replicas?* Read repair on the read path and background anti-entropy/hinted handoff.

**Q: Does replication help write scaling?**
A: No — every write still goes through the leader (or to all replicas in leaderless). Replication scales reads and improves availability. To scale writes you shard/partition the data across nodes.

**Q: What is split-brain and how do you prevent it?**
A: When a failover or partition causes two nodes to both believe they're the leader and accept divergent writes. Prevent it with consensus-based promotion, quorum/fencing, and a single source of truth for leadership (e.g., etcd/Patroni) so only one leader can exist.

## Verify

```sql
-- On a Postgres primary: see connected replicas and their lag (Lab 04)
SELECT client_addr, state, sent_lsn, replay_lsn,
       (sent_lsn - replay_lsn) AS lag_bytes
FROM pg_stat_replication;

-- Is this node a replica?
SELECT pg_is_in_recovery();           -- true on a follower

-- Lag in seconds on the replica
SELECT now() - pg_last_xact_replay_timestamp() AS replica_lag;
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 5 (Replication)
- [PostgreSQL: Streaming Replication](https://www.postgresql.org/docs/current/warm-standby.html#STREAMING-REPLICATION)
- [Amazon Dynamo paper](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) (quorums, read repair)
- [Patroni (HA for Postgres)](https://patroni.readthedocs.io/)
