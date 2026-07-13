# Module 1 — Data Models & The Database Landscape

## TL;DR

A **data model** is the shape your data takes and the operations the database makes cheap. The relational model optimizes for **flexible ad-hoc queries and integrity**; non-relational models (document, key-value, wide-column, graph) optimize for **specific access patterns, scale, or relationships**. There is no "best" database — only the best fit for your **access patterns, consistency needs, and scale**. Senior interviews test whether you can map a workload to the right model and defend the trade-off.

## Concept

Every database picks a **data model** (how data is structured) and a **storage/distribution strategy** (how it is stored and scaled). These two choices determine what is fast, what is slow, and what is even possible.

The big split:

- **Relational (SQL)** — data lives in **tables** of rows and columns with a fixed schema; relationships are expressed by **foreign keys** and reassembled at query time with **joins**. Strong on integrity, transactions, and ad-hoc querying. PostgreSQL, MySQL, SQL Server, Oracle.
- **Non-relational (NoSQL)** — an umbrella for four very different families:
  - **Document** — self-contained JSON-like documents (MongoDB, Couchbase). Good when data is naturally hierarchical and read together.
  - **Key-value** — a giant distributed hash map; get/put by key (Redis, DynamoDB, Memcached). Fastest possible point lookups.
  - **Wide-column** — rows with dynamic columns grouped into column families, tuned for massive write throughput (Cassandra, HBase, Bigtable).
  - **Graph** — nodes and edges as first-class citizens for relationship-heavy traversal (Neo4j, Neptune).

Orthogonal to the model is the **workload type**:

- **OLTP** (Online Transaction Processing) — many small, fast read/write transactions (e.g., "place order"). Row-oriented, heavily indexed, latency-sensitive.
- **OLAP** (Online Analytical Processing) — few huge aggregating scans over historical data (e.g., "revenue by region by quarter"). Column-oriented (Snowflake, BigQuery, ClickHouse, Redshift).

## How It Really Works (Internals)

### The landscape

```mermaid
flowchart TD
    db["Databases"] --> rel["Relational / SQL"]
    db --> nosql["Non-relational / NoSQL"]

    rel --> oltp["OLTP: PostgreSQL, MySQL"]
    rel --> olap["OLAP: Snowflake, BigQuery, ClickHouse"]

    nosql --> doc["Document: MongoDB"]
    nosql --> kv["Key-Value: Redis, DynamoDB"]
    nosql --> wc["Wide-Column: Cassandra"]
    nosql --> graphdb["Graph: Neo4j"]
```

### Why the model dictates performance

A database makes its chosen access pattern O(1) or O(log n) and everything else O(n) or worse.

- A **key-value** store makes "get value for key X" a single hash lookup — but "find all keys where value > 100" requires a full scan, because it has no idea what's inside the value.
- A **relational** store makes "join orders to customers and filter by date" efficient via indexes and a query planner — but spreads one logical entity across many tables, so reading a full object is several joins.
- A **document** store makes "load this whole order with its line items" a single read (everything is in one document) — but a query that cuts *across* documents (analytics) is awkward.
- A **graph** store makes "friends of friends of friends" a cheap pointer-chase — a query that in SQL is an exponential pile of self-joins.

### Schema-on-write vs schema-on-read

- **Relational = schema-on-write**: the structure is enforced when you insert. Bad data is rejected at the door. Great for integrity; migrations are explicit.
- **Document = schema-on-read** (often called "schemaless," which is misleading): the structure is interpreted when you read. Flexible for evolving/heterogeneous data, but the schema still exists — it just lives in your application code, and old documents can have old shapes.

### Polyglot persistence

Real systems rarely use one database. A typical product might use Postgres for orders (needs transactions), Redis for sessions/cache (needs speed), Elasticsearch for search, and a data warehouse for analytics. This is **polyglot persistence** — pick the right tool per workload, accept the operational cost of running several.

## Why / When / Trade-offs

- **Choose relational when** you need transactions across multiple entities, strong integrity, flexible/unknown query patterns, and moderate scale (a single beefy Postgres handles a *lot*). This is the correct default.
- **Choose document when** data is read and written as a self-contained unit, the schema varies, and you want horizontal scale without joins (catalogs, user profiles, content).
- **Choose key-value when** access is purely by primary key and you need extreme throughput/low latency (caching, sessions, feature flags).
- **Choose wide-column when** you have massive write volume and known query patterns, and can tolerate eventual consistency (time-series, event logs, IoT).
- **Choose graph when** relationships and traversal *are* the query (social networks, fraud rings, recommendations).
- **The core trade-off:** relational gives you query flexibility and integrity at the cost of join overhead and harder horizontal scaling; NoSQL gives you scale and a model tuned to one access pattern at the cost of flexibility and (often) consistency guarantees.

## Worked Scenario

You're designing the backend for a ride-sharing app. Where does each piece live?

- **Trips, payments, driver payouts** -> **Relational (Postgres)**. Money and state transitions need ACID transactions; a payout must not double-charge.
- **Driver location updates (thousands/sec, recent only)** -> **Key-value / in-memory (Redis)** or a wide-column store. Massive write rate, simple key (driver_id), short TTL.
- **User and driver profiles** -> **Document (MongoDB)** if profile shapes vary a lot, otherwise just Postgres.
- **"Find drivers near me"** -> a **geospatial index** (Postgres+PostGIS or Redis geo) — a specialized index, not a new database.
- **Analytics: rides per city per hour** -> **OLAP warehouse** fed by a nightly/streaming ETL from the OLTP store.

The lesson: one app, several stores, each chosen by its access pattern — that's the senior answer, not "we used MongoDB for everything."

## Gotchas & Failure Modes

- **"NoSQL means no schema"** — false. The schema moved into your application. Heterogeneous old documents become a maintenance tax.
- **"NoSQL is faster than SQL"** — only for the access pattern it was designed for. For a join-heavy ad-hoc query, a relational DB crushes a document store.
- **Picking NoSQL for scale you don't have** — a single Postgres instance handles tens of thousands of TPS and terabytes. Most teams adopt NoSQL/sharding far too early and pay in lost transactions and flexibility.
- **Running OLAP queries on your OLTP database** — giant aggregations lock up and starve your transactional workload. Separate them.
- **Confusing the model with the product** — Postgres can store JSON documents (`jsonb`); MongoDB has multi-document transactions. The boundaries blur; reason about the *workload*, not the marketing.

## Interview Q&A

**Q: What's the difference between SQL and NoSQL databases?**
A: SQL databases use a fixed relational schema with tables, enforce it on write, support multi-row ACID transactions, and let you query flexibly with joins. "NoSQL" is an umbrella for non-relational models (document, key-value, wide-column, graph), each optimized for a particular access pattern and for horizontal scale, often relaxing schema rigidity and strong consistency in exchange. The real distinction isn't "no SQL" — it's the data model and the consistency/scale trade-offs.

**Q: Name the NoSQL families and a use case for each.**
A: Document (MongoDB) for self-contained hierarchical records like product catalogs; key-value (Redis/DynamoDB) for caching and sessions; wide-column (Cassandra) for high-write time-series/event data; graph (Neo4j) for relationship traversal like social graphs and fraud detection.

**Q: OLTP vs OLAP?**
A: OLTP is many small low-latency transactions on current data (row-oriented, indexed). OLAP is few large aggregating scans over historical data (column-oriented). You generally separate them so analytics don't degrade transactional latency.
↳ *Why are OLAP stores columnar?* Analytics touch few columns over many rows; storing each column contiguously means you read only what you need and compress it far better.

**Q: Can a relational database scale horizontally?**
A: Yes, but it's harder — reads scale easily with replicas; writes scale via sharding/partitioning, which sacrifices easy cross-shard joins and transactions. NoSQL systems were built distributed-first, which is why they scale writes more naturally.

**Q: What is polyglot persistence?**
A: Using multiple database types in one system, each chosen for its workload — e.g., Postgres for orders, Redis for cache, Elasticsearch for search. The trade-off is operational complexity and data-sync concerns.

## Verify

```bash
# Spin up both engines (Lab 00)
cd labs/00-setup && docker compose up -d

# Relational: structured, schema-on-write
docker exec -it db-study-postgres psql -U study -d studydb -c "\dt"

# Document: schema-on-read
docker exec -it db-study-mongo mongosh --quiet --eval "db.products.insertOne({name:'pen', tags:['office']}); db.products.find()"
```

## Further Reading

- *Designing Data-Intensive Applications*, Ch. 2 (Data Models and Query Languages)
- [PostgreSQL: About](https://www.postgresql.org/about/)
- [MongoDB: Data Modeling Introduction](https://www.mongodb.com/docs/manual/core/data-modeling-introduction/)
- [Martin Fowler: Polyglot Persistence](https://martinfowler.com/bliki/PolyglotPersistence.html)
