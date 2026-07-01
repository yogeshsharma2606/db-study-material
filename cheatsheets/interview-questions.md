# Database Interview Question Bank

~65 questions with concise model answers and the **follow-up** an interviewer usually asks. Grouped by topic. Practice saying each answer out loud in 30-60 seconds. Links point to the module with the full treatment.

Legend: **A** = model answer · **↳** = likely follow-up.

---

## Data Models & Landscape ([M1](../modules/01-data-models.md), [M12](../modules/12-sql-vs-nosql.md))

**1. What's the difference between SQL and NoSQL?**
A: SQL = relational, fixed schema enforced on write, multi-row ACID transactions, flexible joins. NoSQL = umbrella for non-relational models (document, key-value, wide-column, graph), each tuned to an access pattern, built for horizontal scale, often relaxing schema and strong consistency. The real difference is the data model and the consistency/scale trade-offs, not literally "no SQL."

**2. Name the four NoSQL families with a use case each.**
A: Document (MongoDB) - self-contained records like catalogs; key-value (Redis/DynamoDB) - caching/sessions; wide-column (Cassandra) - high-write time-series; graph (Neo4j) - relationship traversal like social/fraud.

**3. OLTP vs OLAP?**
A: OLTP - many small low-latency transactions on current data, row-oriented. OLAP - few large aggregating scans over history, column-oriented. Keep them separate so analytics don't starve transactional latency.
↳ *Why columnar for OLAP?* Reads touch few columns over many rows; contiguous columns mean less I/O and better compression.

**4. What is polyglot persistence?**
A: Using multiple database types, each for its workload (Postgres for orders, Redis for cache, Elasticsearch for search). Upside: best tool per job. Downside: operational complexity and data sync.

**5. Schema-on-write vs schema-on-read?**
A: Schema-on-write (relational) validates structure at insert - integrity up front. Schema-on-read (document) interprets structure at read - flexible for evolving/heterogeneous data, but the schema still lives in your code.

---

## Relational Model & Design ([M2](../modules/02-relational-model.md))

**6. Primary key vs unique key?**
A: Both enforce uniqueness; PK also implies NOT NULL, one per table, is the row identity and usually backs the main index. UNIQUE can be multiple per table and may allow NULLs.

**7. Surrogate vs natural key?**
A: Surrogate (synthetic id) is stable, compact, never changes - my default; I add UNIQUE on the natural key for integrity. Natural keys only when truly immutable and worth avoiding a join.

**8. How do you model many-to-many?**
A: A junction table holding both foreign keys, usually with a composite PK on the pair (e.g., enrollments(student_id, course_id)), plus any relationship attributes.

**9. What does a foreign key guarantee? ON DELETE options?**
A: Referential integrity - the referenced row exists. ON DELETE: RESTRICT/NO ACTION (block), CASCADE (delete children), SET NULL (orphan). I default to RESTRICT to avoid mass deletes.

**10. Explain NULL semantics.**
A: NULL = unknown/absent; comparisons yield "unknown," so use IS NULL. Aggregates skip NULLs, COUNT(col) ignores them, COUNT(*) doesn't. Three-valued logic.
↳ *What does `WHERE col <> 'x'` do to NULLs?* Excludes them - add `OR col IS NULL` to include.

---

## Normalization ([M3](../modules/03-normalization.md))

**11. What is normalization and why?**
A: Organizing tables so each fact lives in one place, based on functional dependencies, to remove redundancy and prevent insert/update/delete anomalies. Typical target: 3NF.

**12. Explain the three anomalies.**
A: Update - a duplicated fact updated in some rows but not others becomes inconsistent. Insertion - can't store one fact without unrelated data. Deletion - removing a row destroys an unrelated fact.

**13. Walk through 1NF, 2NF, 3NF.**
A: 1NF - atomic values, no repeating groups. 2NF - 1NF + no non-key depends on part of a composite key. 3NF - 2NF + no transitive dependency. "Every non-key depends on the key, the whole key, and nothing but the key."

**14. 3NF vs BCNF?**
A: BCNF is stricter - every determinant must be a candidate key. It handles overlapping-candidate-key edge cases 3NF allows. Most 3NF schemas are already BCNF.

**15. When do you denormalize?**
A: When a specific read is provably too slow due to joins/aggregation, the workload is read-heavy, and staleness/extra writes are acceptable. Add the redundant column/aggregate or a materialized view, kept in sync transactionally or via triggers.
↳ *How keep it consistent?* Update all copies in one transaction, triggers, or materialized-view refresh; document it as derived.

---

## Indexing & Storage ([M4](../modules/04-indexing.md))

**16. What is an index and the trade-off?**
A: A secondary structure mapping values to row locations so lookups avoid full scans (O(log n) B-Tree, O(1) hash). Trade-off: slower writes (each index updates per write) and extra storage. Index read-hot filter/join/sort columns only.

**17. B-Tree vs Hash index?**
A: B-Tree is sorted - equality, ranges, prefixes, ORDER BY - the universal default. Hash is O(1) equality-only, no ranges/ordering. Prefer B-Tree unless purely exact-match and measured.

**18. What is an LSM-tree and why do NoSQL stores use it?**
A: Log-Structured Merge-tree - buffers writes in an in-memory memtable (+WAL), flushes to immutable sorted SSTables, merges via background compaction. Sequential, write-optimized (Cassandra/RocksDB). Cost: read amplification (mitigated by Bloom filters) and compaction I/O. B-Trees are the read-optimized, in-place opposite.

**19. Clustered vs non-clustered index?**
A: Clustered defines physical row order (table IS the index, e.g., InnoDB PK), one per table. Non-clustered/secondary are separate structures pointing to rows. Postgres uses heap tables, so all indexes are secondary.

**20. Composite index and the leftmost-prefix rule?**
A: Index on multiple columns sorted by column order. Serves queries filtering a leading prefix - (a,b,c) covers a, a+b, a+b+c, but not b alone. Order columns to match query patterns.

**21. Covering index?**
A: An index containing every column a query needs, so it's answered from the index alone (index-only scan), skipping heap I/O.

**22. Why might an index not be used?**
A: Low selectivity (scan cheaper), function/cast on the column, leading wildcard, stale statistics, or returning most rows. The optimizer is cost-based and may rightly pick a seq scan.
↳ *Fix the wrong case?* Run ANALYZE; raise the statistics target on skewed columns.

---

## Query Optimization ([M5](../modules/05-query-optimization.md))

**23. What does a query optimizer do?**
A: Turns declarative SQL into a physical plan - parses, rewrites, enumerates plans (indexes, join algorithms, order), estimates cost from statistics, executes the cheapest. You say what; it decides how.

**24. How do you optimize a slow query?**
A: EXPLAIN ANALYZE to find the dominant operator; check for missing/wrong indexes, sargable predicates, fresh statistics, reduced columns/rows, N+1 fixes, correct join types/order. Change one thing, re-measure.

**25. Join algorithms and when each is used?**
A: Nested loop (small outer, indexed inner), hash join (large unsorted inputs, equality), merge join (inputs already sorted). Optimizer picks by size/indexes/sort order.

**26. EXPLAIN vs EXPLAIN ANALYZE?**
A: EXPLAIN shows planned operators + estimates without running. EXPLAIN ANALYZE actually runs and shows real rows/time - compare estimates to actuals; a big gap means stale statistics.

**27. What makes a predicate non-sargable?**
A: Anything blocking index use - function/arithmetic on the column (lower(col), col+0), leading wildcard LIKE '%x', or a type-cast mismatch. Rewrite as a direct comparison or add an expression index.

**28. What's the N+1 query problem?**
A: One query for N rows, then one per row for related data - N+1 round trips, often via ORM lazy loading. Fix with a single join or batched WHERE id IN (...).

---

## Transactions & ACID ([M6](../modules/06-transactions-acid.md))

**29. What is a transaction and ACID?**
A: A group of operations executed as one indivisible unit. Atomicity (all-or-nothing), Consistency (constraints hold), Isolation (no interference), Durability (committed survives crashes).

**30. How are atomicity and durability guaranteed?**
A: Write-ahead logging - changes appended to a sequential log and fsync'd before commit (durability); recovery replays the log (redo) and uses undo info/old versions to roll back uncommitted work (atomicity). Sequential log writes also beat random page writes.

**31. ACID consistency vs CAP consistency?**
A: ACID C = a transaction leaves the DB satisfying integrity constraints. CAP C = every read sees the latest write across replicas (linearizability). Same word, different concepts.

**32. What is WAL and why faster than writing data pages?**
A: Write-Ahead Log records changes sequentially before data files change. Sequential append+fsync beats scattered random writes, and gives crash recovery, replication, and PITR. Pages flush lazily at checkpoints.

**33. How handle a transaction across multiple services?**
A: Avoid XA/2PC where possible (slow, blocks on coordinator failure). Prefer a saga - local transactions with compensating actions, eventual consistency, idempotent steps.
↳ *Why avoid 2PC?* It's synchronous and blocks all participants if the coordinator dies mid-commit.

**34. Why are long transactions bad?**
A: They hold locks (blocking others) and keep old row versions alive (MVCC bloat in Postgres). Keep them short; never do slow external I/O inside.

---

## Isolation & Concurrency ([M7](../modules/07-isolation-levels.md))

**35. List the isolation levels and what each prevents.**
A: Read Uncommitted (allows all), Read Committed (no dirty reads), Repeatable Read (also no non-repeatable reads; phantoms allowed by standard, prevented in Postgres), Serializable (prevents all).

**36. Explain dirty, non-repeatable, phantom reads.**
A: Dirty - reading another txn's uncommitted (maybe rolled-back) change. Non-repeatable - re-reading a row and getting a different value (updated+committed elsewhere). Phantom - re-running a range query and seeing new rows inserted by another txn.

**37. What is MVCC and its key advantage?**
A: Multi-Version Concurrency Control keeps multiple row versions; each txn reads a consistent snapshot. Key win: readers don't block writers and vice versa - great read concurrency. Cost: storing/cleaning old versions (VACUUM).

**38. How is Serializable implemented without locking everything?**
A: Serializable Snapshot Isolation - run optimistically on snapshots, track read/write dependencies, abort a txn if a dangerous cycle is detected. High concurrency but apps must retry aborts.

**39. Lost update - what and how to prevent?**
A: Two txns read a value, both modify, one overwrites the other. Prevent with atomic conditional update (SET x = x-1 WHERE x>0), optimistic version check, SELECT ... FOR UPDATE, or Serializable.

**40. Write skew - what level prevents it?**
A: Two txns read overlapping data and each writes based on it; individually valid, jointly breaking an invariant. Snapshot Isolation/Repeatable Read allow it; only Serializable prevents it.

**41. Optimistic vs pessimistic concurrency?**
A: Pessimistic locks up front, others wait (good under contention, risks deadlocks). Optimistic runs freely and checks/aborts at commit (good under low contention, needs retries). MVCC enables optimistic reads.
↳ *Default isolation per engine?* Postgres/Oracle/SQL Server = Read Committed; MySQL/InnoDB = Repeatable Read.

---

## ACID vs BASE ([M8](../modules/08-acid-vs-base.md))

**42. ACID vs BASE?**
A: ACID prioritizes strong consistency/correctness (atomic, isolated, durable, reads see latest). BASE (Basically Available, Soft state, Eventual consistency) prioritizes availability/scale, accepting temporary staleness. Two ends of the consistency/availability trade-off.

**43. What is eventual consistency?**
A: If no new writes occur, all replicas eventually converge; reads may be stale meanwhile. Buys availability and low latency at the cost of immediate freshness.

**44. Is NoSQL always BASE and SQL always ACID?**
A: No - it's a spectrum. Distributed SQL (Spanner/Cockroach) is ACID across nodes; MongoDB/DynamoDB have transactions; Cassandra/DynamoDB offer tunable consistency. Decide on config/workload, not label.

**45. Intermediate consistency models?**
A: Read-your-writes, monotonic reads, causal consistency, bounded staleness - useful guarantees between strong and eventual without full coordination cost.

**46. How decide ACID vs BASE for a feature?**
A: By cost of staleness/conflict. Real harm (money, inventory, uniqueness) -> strong/ACID. Availability/scale matter and brief staleness OK (feeds, carts, counters) -> BASE. Per-feature; most systems use both.

---

## CAP & PACELC ([M9](../modules/09-cap-theorem.md))

**47. State the CAP theorem.**
A: A distributed store provides at most two of Consistency, Availability, Partition tolerance. Partitions are unavoidable, so you keep P and choose C or A during a partition.

**48. Real choice since partitions are inevitable?**
A: C vs A during a partition. CP sacrifices availability (the side without quorum errors out to avoid stale/divergent data); AP sacrifices consistency (all sides stay up, reconcile later). Healthy network = both.

**49. CP and AP examples and when to pick each.**
A: CP: etcd/ZooKeeper, HBase, MongoDB default - ledgers, inventory, coordination. AP: Cassandra, DynamoDB, Riak - carts, feeds, telemetry where uptime beats freshness and conflicts merge.

**50. What is PACELC?**
A: If Partition, trade A vs C; Else, trade Latency vs C. Captures that even without failures, strong consistency costs latency via cross-node coordination. Cassandra = PA/EL, Spanner = PC/EC.
↳ *Why does strong consistency cost latency with no partition?* Writes/reads must coordinate with a quorum, possibly across regions.

---

## Replication ([M10](../modules/10-replication.md))

**51. Why replicate?**
A: High availability (failover), read scaling, lower latency (geo-local), disaster recovery. Challenge: keeping copies consistent as nodes/networks fail.

**52. Synchronous vs asynchronous replication?**
A: Sync - leader waits for follower confirmation; no data loss on failover but higher latency and a slow follower blocks. Async - acks immediately; low latency but risks losing recent writes and serves stale reads. Semi-sync is the middle ground.

**53. What is replication lag and its problems?**
A: Delay before a follower reflects the leader. Causes stale reads, read-your-writes and monotonic-read violations. Mitigate by routing read-after-write to the leader or pinning a user to one replica.

**54. Single-leader vs multi-leader vs leaderless?**
A: Single-leader - one writer, replicate to followers; simple/consistent but a write bottleneck. Multi-leader - several writers (per region); local writes but needs conflict resolution. Leaderless/quorum - any node, R+W>N for consistency; highly available, more complex.

**55. Explain quorum (R + W > N).**
A: With N replicas, writes need W acks, reads query R. If R+W>N the read and latest-write sets overlap, so reads see the latest value. Lower R/W = lower latency, eventual consistency. E.g., N=3, W=2, R=2.

**56. Does replication scale writes?**
A: No - every write goes through the leader (or all replicas). It scales reads and availability. To scale writes you shard.
↳ *What is split-brain?* Two nodes both think they're leader and diverge; prevent with consensus/quorum/fencing.

---

## Partitioning & Sharding ([M11](../modules/11-sharding.md))

**57. Replication vs sharding?**
A: Replication copies the whole dataset (scales reads, availability). Sharding splits the dataset across nodes (scales writes, storage). Complementary - shard for capacity, replicate each shard for HA.

**58. Sharding strategies and trade-offs?**
A: Range - good range scans, hotspot-prone on sequential keys. Hash - even spread, but range queries scatter and resharding is costly. Consistent hashing - even + minimal remap on node changes. Directory - flexible map, extra hop/SPOF.

**59. How choose a shard key?**
A: High cardinality, even access distribution, aligned with the dominant query so most queries hit one shard (e.g., tenant_id for multi-tenant). Bad keys (low cardinality/monotonic) cause hotspots and scatter-gather.

**60. Why consistent hashing over modulo?**
A: hash % N remaps almost all keys when N changes (huge data move). Consistent hashing relocates only ~1/N keys when nodes change; virtual nodes balance it.

**61. What gets hard once you shard?**
A: Cross-shard joins, transactions, aggregations, global uniqueness, non-shard-key indexes - they become scatter-gather or distributed transactions. Mitigate by co-locating related data and pushing analytics to OLAP.
↳ *Cross-shard transaction?* 2PC (slow/blocking) or saga; ideally redesign to stay single-shard.

---

## Performance & Scaling ([M13](../modules/13-performance-scaling.md))

**62. Database is slow - your approach?**
A: Measure first (slow query log, pg_stat_statements, APM). Cheapest fix first: indexes, kill N+1, reduce data. Then cache hot reads, ensure pooling, scale vertically, add read replicas, shard last. Verify each with before/after metrics.

**63. How does caching help and what's the catch?**
A: Serves hot reads from memory (Redis) instead of the DB - big latency/load win. Catch: cache invalidation, stale reads, thundering herd. Manage with TTLs, invalidate-on-write, request coalescing.

**64. Why is connection pooling important?**
A: Opening connections is expensive and each Postgres connection is a process with memory cost; high concurrency exhausts the server. A bounded pool reuses connections. Size to DB capacity, not one-per-request.

**65. Vertical vs horizontal scaling - which first?**
A: Vertical first (simple resize, no app changes, huge modern instances). Then horizontal: read replicas for reads, sharding for writes, which adds routing/consistency complexity.
↳ *Thundering herd?* A hot cache key expires and many requests stampede the DB; prevent with locking/coalescing, staggered TTLs, refresh-ahead.

---

## Scenario Prompts (practice out loud)

- Design the datastore for a ride-sharing / social media / e-commerce app. (Map features to stores; default Postgres, justify each NoSQL choice.)
- Two users buy the last seat at the same time - how do you prevent overselling? (atomic update / FOR UPDATE / Serializable + retry)
- A dashboard query got slow overnight after a data load - diagnose. (stale statistics -> ANALYZE; check EXPLAIN estimates vs actuals)
- Users report "I saved it but it's gone" intermittently - what's happening? (read-your-writes violation from replica lag; route read-after-write to leader)
- Your single Postgres is write-saturated at 10 TB - what now? (exhaust vertical/replicas/cache first; then shard by a well-chosen key)
- Choose a consistency model for cart vs checkout vs ratings. (BASE / ACID / BASE - by cost of staleness)
