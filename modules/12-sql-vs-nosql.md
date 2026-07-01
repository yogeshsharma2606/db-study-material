# Module 12 — Choosing SQL vs NoSQL

## TL;DR

There is no universally "better" database — only the right fit for your **data shape, access patterns, consistency needs, scale, and team**. Default to a **relational database**; it's flexible, transactional, and handles far more load than most teams think. Reach for **NoSQL** when a specific, dominant access pattern, scale requirement, or data shape makes relational a poor fit. The senior answer to "SQL or NoSQL?" is always "it depends — here are the factors," followed by a concrete recommendation.

## Concept

This module is the **decision framework** that ties the whole guide together. Every prior topic (data models, ACID, indexing, CAP, replication, sharding) feeds into one question interviewers love: *"How would you choose a database for X?"*

The honest starting point: **relational databases are the right default.** They give you ACID transactions, a flexible query language for unknown future queries, strong integrity, mature tooling, and enough scale for the overwhelming majority of applications. You move away from that default only for a *reason*, not for fashion.

## How It Really Works (Internals) — the decision factors

Run a candidate workload through these factors:

```mermaid
flowchart TD
    start["Choosing a datastore"] --> shape["1. Data shape & relationships"]
    start --> access["2. Access patterns (known vs ad-hoc)"]
    start --> consistency["3. Consistency requirements"]
    start --> scale["4. Scale: throughput & size"]
    start --> ops["5. Ops, team, ecosystem"]
    shape --> decide["Recommendation"]
    access --> decide
    consistency --> decide
    scale --> decide
    ops --> decide
```

**1. Data shape & relationships**
- Highly relational, many-to-many, needs joins -> **relational**.
- Self-contained hierarchical aggregates read/written as a unit -> **document**.
- Pure key -> value lookups -> **key-value**.
- Relationship traversal is the core query -> **graph**.
- Variable/sparse/evolving schema -> document leans easier, though Postgres `jsonb` covers a lot.

**2. Access patterns**
- **Ad-hoc / unknown future queries** -> **relational** (SQL lets you query any way later). This is huge: if you don't yet know how you'll query the data, relational keeps options open.
- **A few well-known, high-volume access patterns** -> NoSQL, modeled around exactly those patterns (DynamoDB single-table design).
- **Heavy aggregation/analytics** -> columnar **OLAP** store, not a transactional DB.

**3. Consistency requirements**
- Strong consistency / multi-entity ACID transactions (money, inventory, bookings) -> **relational** (or distributed SQL like Spanner/CockroachDB).
- Tolerant of eventual consistency for availability/scale -> **NoSQL (BASE)** is fine.

**4. Scale (throughput & size)**
- Up to very large single-node + read replicas -> **relational** handles it.
- Write throughput or data size beyond a single node, with simple access patterns -> **NoSQL** built for horizontal scale (or shard the RDBMS).
- Massive write ingestion (telemetry/IoT/logs) -> **wide-column (Cassandra)** / time-series DB.

**5. Operations, team & ecosystem**
- Team SQL expertise, existing tooling, transactions you'd have to reimplement -> **relational**.
- Managed-service availability, existing platform commitments (DynamoDB on AWS) -> may tip the choice.
- Polyglot is allowed: use both, each for its strength (Module 1).

### Quick mapping table

| Need | Lean toward |
|------|-------------|
| Multi-row ACID transactions | Relational |
| Unknown / ad-hoc queries | Relational |
| Complex joins, strong integrity | Relational |
| Self-contained documents, flexible schema | Document (MongoDB) |
| Simple key lookups, caching, sessions | Key-value (Redis/DynamoDB) |
| Massive write volume, time-series | Wide-column (Cassandra) |
| Relationship traversal (social, fraud) | Graph (Neo4j) |
| Heavy analytics / aggregation | Columnar OLAP (BigQuery, ClickHouse) |
| Horizontal write scale, high availability | NoSQL / sharded SQL |

## Why / When / Trade-offs

- **Default relational, justify NoSQL.** "We need to scale" is not a justification until you've measured that a single node + replicas + caching can't cope. Premature NoSQL costs you transactions, joins, and flexibility.
- **The cost of flexibility:** relational keeps future queries cheap; NoSQL optimizes today's known queries but punishes new access patterns (you may have to remodel/migrate).
- **The cost of scale:** NoSQL scales writes horizontally out of the box; relational needs sharding to do the same, which sacrifices cross-shard joins/transactions (Module 11). So the question becomes *where you pay the complexity* — in the data model (NoSQL) or in sharding (SQL).
- **Consistency is the sharpest divider:** if you need multi-entity ACID, relational (or distributed SQL) is the path of least resistance.
- **Modern blurring:** Postgres has `jsonb` (document-ish) and is often "NoSQL enough"; MongoDB/DynamoDB added transactions; distributed SQL gives horizontal scale *with* ACID. Reason about requirements, not labels — and "just use Postgres" is a defensible senior answer surprisingly often.

## Worked Scenario

Interviewer: *"Design the datastore for a new social media app."* The senior answer maps features to stores instead of picking one database:

- **User accounts, auth** -> **Relational** — needs uniqueness, integrity, transactions.
- **Posts & feeds** -> could be **relational** initially; at massive scale, a **wide-column** store (Cassandra) for the write-heavy timeline, or precomputed feeds in **Redis**.
- **The social graph (followers, friends-of-friends)** -> **graph** database, or an adjacency-list table early on.
- **Sessions, rate limits, caches** -> **key-value (Redis)**.
- **Search** -> **Elasticsearch**.
- **Analytics (DAU, engagement)** -> **columnar OLAP** via ETL.

Then justify: "I'd **start with Postgres for everything** to move fast and keep flexibility, and split out Redis for caching/sessions early. I'd only introduce Cassandra/graph stores when measured scale or query patterns prove Postgres insufficient — driven by data, not speculation." That demonstrates the decision framework *and* engineering pragmatism.

## Gotchas & Failure Modes

- **Choosing NoSQL for scale you don't have** — the most common mistake; you lose transactions/joins for throughput you'll never reach.
- **Choosing NoSQL then needing ad-hoc queries** — you modeled around known patterns; the new analytics query requires a full remodel or a second system.
- **Ignoring transactions** — building money/inventory features on an eventually-consistent store leads to oversells and lost updates.
- **"One database to rule them all"** — forcing every workload into one store (all-SQL or all-Mongo) instead of polyglot persistence where it pays off.
- **Forgetting operational cost** — every additional datastore is more to monitor, back up, secure, and staff. Polyglot has a real price.
- **Label-driven decisions** — picking "NoSQL because it's modern" or "SQL because it's safe" without mapping actual requirements.

## Interview Q&A

**Q: How do you decide between SQL and NoSQL?**
A: I evaluate data shape and relationships, access patterns (ad-hoc vs known), consistency needs (do I need multi-row ACID?), scale (throughput and size vs a single node), and operational/team factors. I default to relational for its flexibility, transactions, and integrity, and move to a specific NoSQL store only when a dominant access pattern, data shape, or scale requirement makes relational a poor fit.

**Q: What are the main reasons to choose NoSQL?**
A: A specific high-volume access pattern you can model around; horizontal write/scale beyond one node; a flexible or rapidly evolving schema; a data shape that fits a non-relational model (documents, pure key-value, graph traversal); or a tolerance for eventual consistency in exchange for availability and latency.

**Q: When is relational the better choice?**
A: When you need ACID transactions across entities, strong integrity, complex or unknown/ad-hoc queries with joins, and your scale fits a single node plus read replicas — which covers most applications. It keeps future query flexibility open, which NoSQL sacrifices.

**Q: Can you get ACID with NoSQL or horizontal scale with SQL?**
A: Increasingly yes. MongoDB and DynamoDB support transactions; distributed SQL (Spanner, CockroachDB, Vitess) provides horizontal scale with ACID. So the SQL/NoSQL line is blurring — decide on requirements (consistency, query flexibility, scale, ops) rather than the label.

**Q: A team says "we'll use MongoDB because we need to scale." How do you respond?**
A: I'd ask for the numbers. A single Postgres node with replicas and caching handles very high load; most apps never exceed it. I'd want measured evidence that relational can't cope before trading away transactions, joins, and query flexibility. If scale is truly the issue, I'd also weigh distributed SQL, which keeps ACID.

**Q: What is polyglot persistence and what's its downside?**
A: Using multiple databases, each chosen for its workload (Postgres for orders, Redis for cache, Elasticsearch for search). The upside is the best tool per job; the downside is operational complexity, more systems to run/secure/back up, and data-synchronization challenges across stores.
↳ *How do you keep data in sync across them?* Via the application writing to each, change-data-capture/event streams, or a single source of truth feeding the others asynchronously.

## Verify

```bash
# Same "users" data, two models - compare ergonomics (Lab 06)

# Relational: schema-on-write, joinable, transactional
docker exec -it db-study-postgres psql -U study -d studydb -c \
"CREATE TABLE users(id serial primary key, email text unique, name text);"

# Document: schema-on-read, self-contained, flexible
docker exec -it db-study-mongo mongosh --quiet --eval \
"db.users.insertOne({email:'a@b.com', name:'Ann', prefs:{theme:'dark'}, roles:['admin']})"
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 1-2 (foundations and data models)
- [Amazon DynamoDB: single-table design](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-modeling-nosql-B.html)
- [When to use which NoSQL model (AWS)](https://aws.amazon.com/nosql/)
- [Just Use Postgres (community essay)](https://www.amazingcto.com/postgres-for-everything/)
