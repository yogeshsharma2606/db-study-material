# Module 13 — Performance & Scaling Patterns

## TL;DR

Database performance work follows a hierarchy: **measure -> tune queries/indexes -> cache -> pool connections -> scale reads (replicas) -> scale writes (shard)**. Most "the database is slow" problems are actually **missing indexes, N+1 queries, or no caching** — not a need for more hardware or NoSQL. Scale **vertically** (bigger box) before **horizontally** (more boxes), and always **measure before and after** every change.

## Concept

This module is the practical, production-facing synthesis: given a real slow system, what do you actually do, and in what order? The guiding principle is to apply the **cheapest, most local fix first** and escalate only when measurement proves you must.

The scaling ladder, cheapest/safest to most complex:

1. **Optimize queries & indexes** (Module 5) — usually the biggest win, lowest cost.
2. **Cache** — avoid hitting the DB at all for hot reads.
3. **Connection pooling** — stop wasting resources on connection churn.
4. **Vertical scaling** — bigger instance (more CPU/RAM/IOPS).
5. **Read replicas** — scale reads horizontally (Module 10).
6. **Sharding** — scale writes/storage horizontally (Module 11).

## How It Really Works (Internals)

### Caching: the highest-leverage pattern

```mermaid
flowchart LR
    app["App"] -->|"1. check"| cache["Cache (Redis)"]
    cache -->|"hit: return"| app
    app -->|"2. miss: query"| db["Database"]
    db -->|"3. result"| app
    app -->|"4. populate"| cache
```

- **Cache-aside (lazy loading)** — app checks cache; on miss, reads DB and populates cache. Most common. Risk: thundering herd on cold cache; stale data until TTL/invalidation.
- **Write-through** — write to cache and DB together (consistent cache, slower writes).
- **Write-behind** — write to cache, async to DB (fast, risk of loss).
- **Invalidation** is the hard part ("there are only two hard things..."): use TTLs, explicit invalidation on write, or versioned keys. Decide tolerable staleness.
- **What to cache:** hot read-mostly data (user profiles, product info, computed aggregates, session data, rendered fragments).

### Connection pooling

Opening a DB connection is expensive (TCP + auth + backend process/thread). Each Postgres connection is a process with real memory cost; thousands of direct connections crush the server.

- A **pool** keeps a fixed set of connections open and hands them out, drastically cutting overhead.
- Use a pooler (**PgBouncer**, app-side HikariCP, etc.). Size the pool deliberately: too few -> queuing; too many -> memory pressure and context-switching. A common heuristic: pool size ≈ a small multiple of CPU cores, not "one per request."
- Serverless/Lambda especially needs an external pooler because each invocation can open its own connection.

### Fixing N+1 queries

The single most common app-level performance bug:

```text
# N+1: 1 query for posts, then 1 per post for its author  -> 101 queries
posts = SELECT * FROM posts LIMIT 100;
for p in posts: author = SELECT * FROM users WHERE id = p.author_id;

# Fixed: 1 (or 2) queries total
SELECT * FROM posts JOIN users ON users.id = posts.author_id LIMIT 100;
# or batch:  SELECT * FROM users WHERE id IN (<all author_ids>);
```

ORMs cause this silently via lazy loading; use **eager loading / joins / batch loaders** (e.g., DataLoader).

### Vertical vs horizontal scaling

| | Vertical (scale up) | Horizontal (scale out) |
|---|---|---|
| How | Bigger CPU/RAM/disk | More nodes (replicas/shards) |
| Complexity | Low (just resize) | High (routing, consistency) |
| Limit | Hardware ceiling, single point of failure | Near-unlimited but complex |
| When | First resort | When vertical/replicas exhausted |

Scale up first (simple, no app changes), then out (replicas for reads, shards for writes).

### Other production levers

- **Batch writes** — insert/update in batches instead of row-by-row (one round trip, less WAL/commit overhead).
- **Keyset pagination** instead of deep `OFFSET` (Module 5).
- **Materialized views / precomputed aggregates** for expensive repeated reads (Module 3).
- **Partitioning** big tables for query pruning and cheaper maintenance (Module 11).
- **Right isolation level** — don't pay for Serializable where Read Committed suffices (Module 7).
- **Monitor**: slow query log, `pg_stat_statements`, cache hit ratio, replication lag, connection count, lock waits.

## Why / When / Trade-offs

- **Cache when** reads dominate and some staleness is acceptable — huge latency/load win, at the cost of invalidation complexity and possible staleness.
- **Pool always** — there's essentially no downside to a correctly sized pool; it's table stakes.
- **Vertical scale when** you need a quick win and haven't hit hardware limits — simplest lever, but a ceiling and a single point of failure.
- **Read replicas when** reads dominate and you've outgrown one node — but handle replication lag/stale reads (Module 10).
- **Shard when** writes/size exceed one node — last resort, permanent complexity (Module 11).
- **Order matters:** a missing index or N+1 fix is minutes of work and often 10-100x; reaching for sharding first is months of work for a problem you might not have. Always **measure before/after** so you know the change helped.

## Worked Scenario

A product page is slow under load. Walk the ladder:

1. **Measure** — APM shows the page issues 250 DB queries. Classic **N+1**: it loads a product, then loops fetching each review's author.
2. **Fix N+1** — replace the loop with a single join / batched `IN` query. 250 -> 3 queries. Page latency drops 5x. (Cost: zero infra.)
3. **Index** — `EXPLAIN` shows the reviews query seq-scans; add `CREATE INDEX ON reviews(product_id)`. Another big drop.
4. **Cache** — the product + aggregate rating are read 1000:1 over writes; cache them in Redis (cache-aside, TTL 60s, invalidate on review write). DB load for this page falls ~90%.
5. **Pool** — connection count spikes under load; put PgBouncer in front, cap the pool. Tail latencies stabilize.
6. **Replicas** — reads still dominate globally; add read replicas and route product reads there, keeping writes on the primary.
7. Only if writes later saturate the primary do you consider **sharding**.

You solved it with query fixes + caching long before touching infrastructure — the senior instinct.

## Gotchas & Failure Modes

- **Optimizing without measuring** — guessing wastes effort and can make things worse. Profile first, verify after.
- **N+1 hidden by the ORM** — lazy loading looks innocent in code; watch the actual query count.
- **Cache invalidation bugs** — serving stale data after writes; pick a clear strategy (TTL + invalidate on write) and test it.
- **Thundering herd** — when a hot cache key expires, thousands of requests stampede the DB simultaneously. Mitigate with request coalescing/locks, staggered TTLs, or refresh-ahead.
- **Too many connections** — every request opening its own connection exhausts the DB; pool and cap.
- **Caching everything** — low-hit-rate caches add complexity and memory cost for little gain. Cache hot, read-mostly data.
- **Sharding too early** — paying permanent complexity for scale you don't have.
- **Replica reads for read-after-write** — stale-read bugs; route those to the primary (Module 10).

## Interview Q&A

**Q: Your database is slow. How do you approach it?**
A: Measure first — use the slow query log, pg_stat_statements, and APM to find the actual hot/slow queries and the query count per request. Then apply the cheapest fix that works: add/fix indexes, eliminate N+1 queries, reduce returned data. Next, cache hot reads, ensure connection pooling, then scale vertically, add read replicas, and only shard as a last resort. I verify each change with before/after metrics.

**Q: What's the N+1 problem and how do you fix it?**
A: Issuing one query for a list, then one query per item for related data — N+1 round trips, often hidden by ORM lazy loading. Fix with eager loading: a single join or a batched `WHERE id IN (...)` query, or a batch loader like DataLoader.

**Q: How does caching improve performance and what's the catch?**
A: It serves hot reads from fast memory (e.g., Redis) instead of querying the DB, cutting latency and DB load dramatically. The catch is cache invalidation — keeping cached data fresh — plus risks like stale reads and thundering herd. You manage it with TTLs, invalidation on write, and request coalescing.

**Q: Why is connection pooling important?**
A: Opening DB connections is expensive, and each Postgres connection consumes a backend process and memory. Without pooling, high concurrency exhausts the server. A pool reuses a bounded set of connections, cutting overhead and protecting the database. Size it to the DB's capacity, not one-per-request.

**Q: Vertical vs horizontal scaling — which first and why?**
A: Vertical first — it's simple (just resize), requires no app changes, and modern instances are huge. When you hit the hardware ceiling or need HA, scale horizontally: read replicas for reads, sharding for writes. Horizontal scaling adds routing and consistency complexity, so you defer it.

**Q: What metrics do you watch for DB health?**
A: Slow/most-frequent queries (pg_stat_statements), cache hit ratio, active connections and pool saturation, replication lag, lock waits/deadlocks, CPU/IO/disk, and table/index bloat. These tell you whether to tune queries, cache, pool, or scale.
↳ *What's a thundering herd and how do you prevent it?* When a popular cache key expires and many requests hit the DB at once; prevent with locking/coalescing, staggered TTLs, or refresh-ahead.

## Verify

```sql
-- Find your worst queries (enable pg_stat_statements)
SELECT query, calls, mean_exec_time, total_exec_time
FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 10;

-- Cache hit ratio (should be high, >0.99 for hot OLTP)
SELECT sum(blks_hit) / nullif(sum(blks_hit + blks_read),0) AS cache_hit_ratio
FROM pg_stat_database;

-- Connection count vs limit
SELECT count(*) AS conns, current_setting('max_connections') AS max FROM pg_stat_activity;
```

## Further Reading

- [PostgreSQL: pg_stat_statements](https://www.postgresql.org/docs/current/pgstatstatements.html)
- [PgBouncer](https://www.pgbouncer.org/) (connection pooling)
- [The N+1 problem](https://www.sqlite.org/np1queryproblem.html)
- *Designing Data-Intensive Applications*, Ch. 1 (reliability, scalability, maintainability)
