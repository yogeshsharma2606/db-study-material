# Module 8 — Consistency Models: ACID vs BASE

## TL;DR

**ACID** and **BASE** are two philosophies for the consistency/availability trade-off. **ACID** (traditional RDBMS) prioritizes **strong consistency and correctness** — every read sees the latest committed write, even if that means refusing service. **BASE** (many NoSQL/distributed systems) prioritizes **availability and scale** — the system stays up and returns *something*, accepting that replicas are **eventually consistent**. BASE is the natural consequence of choosing availability under the CAP theorem (Module 9).

## Concept

As soon as data is **replicated across nodes**, you face a choice: when a write hasn't reached every replica yet, do you (a) block/refuse reads until everyone agrees (consistency first) or (b) serve a possibly-stale read (availability first)? ACID and BASE are the two answers.

**ACID** (recap from Module 6, applied to distributed systems): transactions are atomic, consistent, isolated, durable. In a distributed RDBMS this typically means **strong consistency** — synchronous coordination so reads never see stale data.

**BASE** is a deliberate backronym contrasting with ACID:

- **BA — Basically Available**: the system guarantees a response (success or failure) for every request — it stays up, even during partial failures.
- **S — Soft state**: the state may change over time even without new input, because replicas are converging in the background.
- **E — Eventual consistency**: if no new writes occur, all replicas *eventually* converge to the same value. Reads may be stale in the meantime.

## How It Really Works (Internals)

### Strong vs eventual consistency

```mermaid
flowchart TD
    subgraph strong [Strong Consistency / ACID]
      w1["Write to leader"] --> sync["Synchronously replicate / coordinate"]
      sync --> ack1["Ack only after replicas agree"]
      ack1 --> read1["Every read sees latest value"]
    end
    subgraph eventual [Eventual Consistency / BASE]
      w2["Write to a replica"] --> ack2["Ack immediately"]
      ack2 --> prop["Propagate to other replicas async"]
      prop --> read2["Reads may be stale until convergence"]
    end
```

- **Strong consistency** requires coordination (synchronous replication, consensus, or a single leader) on the write path — higher latency, lower availability under partitions, but reads are always correct.
- **Eventual consistency** acks writes immediately and propagates asynchronously — low latency, high availability, but a read right after a write elsewhere may be stale.

### The consistency spectrum (it's not binary)

Between "strong" and "eventual" live useful **intermediate models**, often offered as **tunable consistency**:

- **Read-your-writes** — you always see your own writes (even if others see stale data).
- **Monotonic reads** — you never see time go backwards (no reading newer then older).
- **Causal consistency** — operations that are causally related are seen in order by everyone.
- **Bounded staleness** — reads are at most N seconds / N versions behind.

### Tunable consistency (quorums)

Systems like **Cassandra** and **DynamoDB** let you choose consistency *per operation* via quorum sizes (see Module 10):

- With **N** replicas, a **W** write quorum and **R** read quorum, if **R + W > N** you get strong (read-your-writes) consistency; if `R + W <= N` you get eventual consistency with lower latency.
- This makes ACID-vs-BASE a **dial**, not a switch: the same database can be strong for critical writes and eventual for cheap reads.

### Where each lives

| | ACID / Strong | BASE / Eventual |
|---|---|---|
| Typical systems | PostgreSQL, MySQL, Spanner, CockroachDB | Cassandra, DynamoDB, Riak, Couchbase |
| Write path | Coordinated/synchronous | Async propagation |
| Read freshness | Always latest | May be stale, converges |
| Availability under partition | May reject (CP) | Stays up (AP) |
| Best for | Money, inventory, bookings | Feeds, carts, counters, telemetry |

## Why / When / Trade-offs

- **Choose ACID/strong** when a stale or conflicting read causes real damage: financial balances, inventory/seat counts, unique constraints, anything where "two truths" is unacceptable. You pay in latency and availability under partitions.
- **Choose BASE/eventual** when availability and scale matter more than instant freshness, and the app can tolerate (or reconcile) brief staleness: social feeds, view counts, shopping carts, product catalogs, sensor data. You gain uptime and throughput.
- **It's per-feature, not per-company.** The same product uses ACID for checkout and BASE for the "people also viewed" widget. Map each feature to the cost of staleness.
- **Eventual consistency pushes work to the app**: you must handle conflicts (last-write-wins, CRDTs, version vectors) and design UX that tolerates staleness (optimistic UI, "pending" states).

## Worked Scenario

A shopping platform:

- **Cart contents** -> **BASE**. If a user adds an item on their phone and it takes a second to appear on their laptop, that's fine. Availability matters more — never block "add to cart." Conflicts (same item added twice) merge.
- **Inventory at checkout** -> **ACID**. You must not sell the last unit twice. The final "reserve stock + charge" step runs strongly consistent (single-leader RDBMS or a quorum write), even if it's slower and can reject during an outage.
- **Product reviews / ratings average** -> **BASE**. A new review showing up a few seconds late, or the average lagging slightly, is invisible to users.

The senior insight: don't make the whole system strong (too slow/fragile) or the whole system eventual (oversells, lost money). **Match the consistency model to each operation's tolerance for staleness.**

## Gotchas & Failure Modes

- **"Eventually" can be a long time** under load, GC pauses, or partitions — and there's usually no upper bound unless the system offers bounded staleness. Don't assume milliseconds.
- **Read-your-writes violations** confuse users ("I just saved it and it's gone!"). If you go eventual, at least pin a user to read their own writes (sticky routing or read-from-leader for that session).
- **Conflict resolution is your problem** in eventual systems — last-write-wins silently discards data; design for it (CRDTs, merge logic, version vectors).
- **Treating ACID as automatically distributed** — a single-node RDBMS is ACID; a *distributed* one needs consensus (Spanner/Cockroach) and pays latency for it. ACID across nodes isn't free.
- **Mislabeling**: many "NoSQL is BASE" claims are dated — MongoDB has multi-document ACID transactions, DynamoDB has transactions, Cassandra has tunable consistency. Reason about the *configuration*, not the label.

## Interview Q&A

**Q: What's the difference between ACID and BASE?**
A: ACID (traditional RDBMS) prioritizes strong consistency and correctness — atomic, isolated, durable transactions where reads always see the latest committed data. BASE (many NoSQL systems) prioritizes availability and scale — Basically Available, Soft state, Eventual consistency — accepting that replicas may be temporarily stale but stay available. They're two ends of the consistency/availability trade-off.

**Q: What does eventual consistency mean?**
A: If no new updates are made, all replicas will eventually converge to the same value. Reads may return stale data in the window before propagation completes. It buys availability and low latency at the cost of immediate freshness.

**Q: Is NoSQL always BASE and SQL always ACID?**
A: No — it's a spectrum and increasingly configurable. Distributed SQL (Spanner, CockroachDB) is ACID across nodes; MongoDB and DynamoDB support ACID transactions; Cassandra/DynamoDB offer tunable consistency per query. Choose based on the workload and configuration, not the SQL/NoSQL label.

**Q: Give intermediate consistency models between strong and eventual.**
A: Read-your-writes (see your own updates), monotonic reads (never go backwards in time), causal consistency (causally related ops seen in order), and bounded staleness (at most N seconds/versions behind). They offer useful guarantees without full strong consistency's cost.

**Q: How do you decide ACID vs BASE for a feature?**
A: By the cost of staleness/conflict. If a stale or conflicting read causes real harm (money, inventory, uniqueness) use strong/ACID. If availability and scale matter more and brief staleness is acceptable (feeds, carts, counters), use BASE. It's per-feature; most systems use both.
↳ *How do you make an eventual system feel consistent to a user?* Read-your-writes via sticky sessions or reading from the leader for that user, plus optimistic UI.

## Verify

```sql
-- Postgres single node is strongly consistent for its own data:
BEGIN; INSERT INTO t(v) VALUES (1); COMMIT;
SELECT * FROM t;   -- immediately reflects the write
```

```text
# Cassandra tunable consistency (concept; cqlsh)
CONSISTENCY QUORUM;   -- R + W > N => strong-ish
CONSISTENCY ONE;      -- fast, eventual
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 5 & 9 (Replication, Consistency)
- [Eventually Consistent — Werner Vogels (Amazon)](https://www.allthingsdistributed.com/2008/12/eventually_consistent.html)
- [Jepsen: Consistency models map](https://jepsen.io/consistency)
- [DynamoDB: Read consistency](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/HowItWorks.ReadConsistency.html)
