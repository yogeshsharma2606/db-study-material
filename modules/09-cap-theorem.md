# Module 9 — CAP Theorem & PACELC

## TL;DR

The **CAP theorem** says a distributed data store can guarantee at most **two of three**: **Consistency** (every read sees the latest write), **Availability** (every request gets a non-error response), and **Partition tolerance** (the system keeps working despite network splits). Since network partitions *will* happen, **P is non-negotiable** — so the real choice during a partition is **C vs A**: a **CP** system refuses requests to stay consistent; an **AP** system serves possibly-stale data to stay available. **PACELC** extends this: *even when there's no partition (Else)*, you trade **Latency vs Consistency**.

## Concept

In a distributed system, data is replicated across nodes connected by a network. A **partition** is a network failure that splits nodes into groups that can't talk to each other. CAP asks: when that happens, what do you sacrifice?

- **C — Consistency** (here, **linearizability**): every read returns the most recent write. All nodes agree on a single, current value. *(Note: this is CAP's C — different from ACID's C, which is about integrity constraints.)*
- **A — Availability**: every request to a non-failed node gets a non-error response (not necessarily the latest data).
- **P — Partition tolerance**: the system continues operating despite messages being dropped/delayed between nodes.

The theorem's real meaning: **partitions are a fact of life over a network**, so you can't give up P. Therefore, *during a partition*, you must choose **C or A**. When the network is healthy, you can have both.

## How It Really Works (Internals)

### The CAP triangle (pick the surviving pair during a partition)

```mermaid
flowchart TD
    p["Network partition occurs"] --> choice{"Choose during partition"}
    choice -->|"Stay consistent"| cp["CP: reject/timeout requests<br/>that can't be made consistent"]
    choice -->|"Stay available"| ap["AP: serve possibly stale data,<br/>reconcile later"]
```

### What happens during a partition

Imagine 3 replicas; a partition isolates one. A write arrives:

- **CP system** (e.g., a quorum store requiring majority, HBase, ZooKeeper, etcd, MongoDB default): the minority side **cannot reach quorum**, so it **refuses** reads/writes (errors or timeouts) rather than serve stale/divergent data. Consistency preserved, availability sacrificed on the minority.
- **AP system** (e.g., Cassandra, DynamoDB, Riak with low consistency): **both sides keep accepting** reads and writes; they diverge and **reconcile** when the partition heals (last-write-wins, vectors, CRDTs). Availability preserved, consistency sacrificed temporarily.

### CAP is a spectrum, not three boxes

The "pick 2 of 3" framing is a useful simplification but misleading:

- You only trade C vs A **during a partition**; the rest of the time you can have both.
- Consistency and availability are **tunable per request** (quorums, Module 10), so a single system can lean CP for critical writes and AP for cheap reads.
- "CA" (consistency + availability, no partition tolerance) describes a **single-node** system; it isn't a real option for a distributed store because you can't opt out of partitions.

### PACELC — the more complete model

CAP ignores the common case: no partition. **PACELC** (Abadi):

> **If Partition (P)**, trade **A**vailability vs **C**onsistency; **Else (E)**, trade **L**atency vs **C**onsistency.

Even with a healthy network, strong consistency requires coordination (waiting for replicas/quorum), which **adds latency**. So systems are classified like:

| System | Partition behavior | Normal behavior | Class |
|--------|--------------------|-----------------|-------|
| PostgreSQL (single primary) | CP-ish | favors C | PC/EC |
| Cassandra / DynamoDB | AP | favors L | PA/EL |
| MongoDB (default) | CP | favors C | PC/EC |
| Google Spanner | CP | favors C (pays latency) | PC/EC |

## Why / When / Trade-offs

- **Choose CP when** correctness beats uptime on the minority: financial ledgers, inventory, configuration/coordination (etcd, ZooKeeper), anything where serving stale/divergent data is worse than serving an error.
- **Choose AP when** uptime beats freshness: shopping carts, social feeds, telemetry, "like" counts — staying available globally matters more than every read being current, and conflicts can be merged.
- **PACELC's everyday lesson:** strong consistency costs **latency** even with no failures, because of cross-node coordination. If your app is latency-critical and globally distributed, eventual consistency (EL) may be the right default.
- **It's per-operation:** with tunable consistency you don't pick CP or AP for the whole system — you pick per query (Module 10's quorums).

## Worked Scenario

You run a globally distributed datastore across 3 regions. A transatlantic link drops, partitioning EU from US.

- **Bank balances (CP choice):** the partitioned minority region returns errors for writes it can't confirm with a majority. Users in that region briefly can't transact — but no double-spend, no divergent balances. When the link heals, everything is consistent.
- **Product "view count" (AP choice):** every region keeps incrementing its local counter and serving pages. Counts temporarily diverge; on heal, you sum/merge the increments (a CRDT counter). Nobody cares that the count was off by a few for a minute, and the site never went down.

Same outage, opposite correct choices — because the **cost of staleness** differs. That contrast is the heart of CAP interview questions.

And the PACELC angle: even with **no** partition, making the bank balance strongly consistent across regions means a write waits for a majority across oceans — tens of milliseconds of added latency. That's the **Else: Latency vs Consistency** trade you accept for correctness.

## Gotchas & Failure Modes

- **"Pick 2 of 3" taken literally** — you don't choose to drop P; partitions are imposed on you. The choice is C vs A *during* a partition. Saying "we chose CA" for a distributed system is a red flag.
- **Confusing CAP's C with ACID's C** — CAP consistency = all replicas agree on the latest value (linearizability); ACID consistency = constraints hold within a transaction.
- **Forgetting the no-partition case** — teams optimize for rare partitions and ignore that strong consistency taxes latency *all the time* (PACELC's point).
- **Calling MongoDB/Cassandra simply "CP" or "AP"** — both are tunable; behavior depends on write/read concern and consistency level. State the configuration.
- **Assuming AP means "no consistency ever"** — AP systems are *eventually* consistent and offer read-your-writes/quorum options; they're not chaos.
- **Believing CP means "always down during partitions"** — only the side without quorum loses availability; the majority side keeps serving.

## Interview Q&A

**Q: State the CAP theorem.**
A: A distributed data store can simultaneously provide at most two of: Consistency (every read sees the latest write), Availability (every request gets a non-error response), and Partition tolerance (it keeps working despite network splits). Because partitions are unavoidable on a network, you keep P and choose between C and A during a partition.

**Q: Since partitions are inevitable, what's the real choice?**
A: C vs A while a partition is happening. A CP system sacrifices availability — the side that can't reach quorum returns errors to avoid serving stale/divergent data. An AP system sacrifices consistency — all sides stay available and reconcile later. When the network is healthy you can have both.

**Q: Give a CP and an AP example and when you'd pick each.**
A: CP: etcd/ZooKeeper, HBase, MongoDB default — pick for coordination, ledgers, inventory where correctness beats uptime. AP: Cassandra, DynamoDB, Riak — pick for carts, feeds, telemetry where availability and scale beat instant freshness and conflicts can be merged.

**Q: How is CAP's consistency different from ACID's consistency?**
A: CAP's C is linearizability — all replicas reflect the most recent write. ACID's C is integrity — a transaction leaves the database satisfying its constraints. Same word, different concepts; CAP is about distributed agreement, ACID about transactional correctness on a node.

**Q: What is PACELC and why is it a better model?**
A: PACELC says: if there's a Partition, trade Availability vs Consistency; Else (normal operation), trade Latency vs Consistency. It captures what CAP omits — that even without failures, strong consistency costs latency due to cross-node coordination. So Cassandra is PA/EL, Spanner is PC/EC.
↳ *Why does strong consistency cost latency with no partition?* Because a write/read must coordinate with a quorum of replicas (possibly across regions) before responding.

**Q: Can one system be both CP and AP?**
A: Effectively yes, via tunable consistency — you choose consistency level per operation. Cassandra/DynamoDB can be strongly consistent (R+W>N / strong reads) for critical operations and eventually consistent for cheap ones, so the CP/AP behavior is set per request, not globally.

## Verify

```text
# Cassandra: choose the CAP behavior per query via consistency level
CONSISTENCY ALL;       # most consistent (CP-leaning), least available
CONSISTENCY QUORUM;    # majority: balanced
CONSISTENCY ONE;       # most available (AP-leaning), may be stale
```

```javascript
// MongoDB: tune toward C or A per operation
db.coll.insertOne(doc, { writeConcern: { w: "majority" } });   // CP-leaning
db.coll.find().readPref("secondaryPreferred");                 // AP-leaning (may be stale)
```

## Further Reading

- [Brewer: CAP Twelve Years Later](https://www.infoq.com/articles/cap-twelve-years-later-how-the-rules-have-changed/)
- [Abadi: Consistency Tradeoffs in Modern Distributed Database System Design (PACELC)](https://www.cs.umd.edu/~abadi/papers/abadi-pacelc.pdf)
- *Designing Data-Intensive Applications*, Ch. 9 (Consistency and Consensus)
- [Jepsen analyses](https://jepsen.io/analyses) — how real databases behave under partitions
