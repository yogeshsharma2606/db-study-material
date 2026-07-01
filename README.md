# Database Systems Study Guide

A broad, **interview-prep-depth** curriculum covering **relational and non-relational** databases: data models, schema design, indexing internals (B-Tree / Hash / LSM), transactions and isolation, ACID vs BASE, CAP/PACELC, replication and sharding, query optimization, and the SQL-vs-NoSQL decision. Engine-aware (examples in PostgreSQL and MongoDB) but principles are vendor-agnostic.

**Estimated study time:** ~40 hours over 4-5 weeks.

Every module is written to the same interview-prep template: **TL;DR -> Concept -> How It Really Works (internals + diagram) -> Why/When/Trade-offs -> Worked Scenario -> Gotchas -> Interview Q&A -> Verify -> Further Reading**.

---

## Prerequisites

| Tool | Purpose | Install (Windows / choco) |
|------|---------|---------------------------|
| Container engine | Runs DB containers for labs | Docker Desktop or Rancher Desktop |
| PostgreSQL client (`psql`) | Talk to Postgres | bundled in `postgres` image, or `choco install postgresql` |
| MongoDB shell (`mongosh`) | Talk to MongoDB | bundled in `mongo` image, or `choco install mongodb-shell` |
| `docker compose` | Multi-container labs | bundled with Docker Desktop |

You should be comfortable with basic SQL (`SELECT`, `JOIN`, `WHERE`) and the command line. Deep SQL syntax is refreshed in the [SQL cheatsheet](cheatsheets/sql-cheatsheet.md).

---

## Why both relational and non-relational?

Senior interviews rarely ask "write this query." They ask "**which** datastore, **why**, and what breaks at scale?" That requires understanding the trade-off space: the relational model and its guarantees (ACID, normalization, the optimizer) **and** the non-relational world (document, key-value, wide-column, graph) with its BASE/eventual-consistency, partitioning, and denormalized data modeling. This guide builds both halves and the decision framework that connects them.

---

## Quick Start — Lab Databases

Bring up PostgreSQL + MongoDB locally for the labs:

```bash
cd labs/00-setup
docker compose up -d
```

```bash
# Postgres
docker exec -it db-study-postgres psql -U study -d studydb -c "select version();"

# MongoDB
docker exec -it db-study-mongo mongosh --quiet --eval "db.version()"
```

**Teardown:** `docker compose down -v` (the `-v` also removes the data volumes).

---

## Curriculum (14 modules)

### Foundation

| # | Module | Topics |
|---|--------|--------|
| 1 | [Data Models & The Database Landscape](modules/01-data-models.md) | Relational vs document/key-value/wide-column/graph, OLTP vs OLAP |
| 2 | [Relational Model & Schema Design](modules/02-relational-model.md) | Keys, relationships, ER, integrity, where anomalies come from |
| 3 | [Normalization vs Denormalization](modules/03-normalization.md) | 1NF-BCNF, insert/update/delete anomalies, when to denormalize |

### Storage & Querying

| # | Module | Topics |
|---|--------|--------|
| 4 | [Storage Engines & Indexing](modules/04-indexing.md) | B-Tree, Hash, LSM-tree, clustered vs heap, covering/composite |
| 5 | [Query Processing & Optimization](modules/05-query-optimization.md) | Planner, EXPLAIN, statistics, join algorithms, tuning checklist |

### Transactions & Concurrency

| # | Module | Topics |
|---|--------|--------|
| 6 | [Transactions & ACID](modules/06-transactions-acid.md) | Atomicity/consistency/isolation/durability, WAL, commit |
| 7 | [Isolation Levels & Concurrency Control](modules/07-isolation-levels.md) | Dirty/non-repeatable/phantom reads, MVCC vs locking, serializable |

### Distributed Data

| # | Module | Topics |
|---|--------|--------|
| 8 | [Consistency Models: ACID vs BASE](modules/08-acid-vs-base.md) | Strong vs eventual, tunable consistency |
| 9 | [CAP Theorem & PACELC](modules/09-cap-theorem.md) | CP/AP trade-offs, latency, real-system examples |
| 10 | [Replication](modules/10-replication.md) | Sync/async, leader-follower, multi-leader, quorum, failover |
| 11 | [Partitioning & Sharding](modules/11-sharding.md) | Range/hash/directory, hotspots, rebalancing, cross-shard |

### Decision & Production

| # | Module | Topics |
|---|--------|--------|
| 12 | [Choosing SQL vs NoSQL](modules/12-sql-vs-nosql.md) | Decision factors, access patterns, consistency, scale, cost |
| 13 | [Performance & Scaling Patterns](modules/13-performance-scaling.md) | Caching, pooling, read replicas, N+1, optimization in practice |
| 14 | [NoSQL Data Modeling](modules/14-nosql-modeling.md) | Document/key-value/wide-column/graph patterns and pitfalls |

---

## Hands-On Labs

Complete in order; each lab has its own `README.md`. All labs use the containers from Lab 00.

| Lab | Folder | Topic |
|-----|--------|-------|
| 00 | [labs/00-setup](labs/00-setup/) | PostgreSQL + MongoDB via Docker |
| 01 | [labs/01-schema-normalization](labs/01-schema-normalization/) | Hit anomalies, then normalize |
| 02 | [labs/02-indexing-explain](labs/02-indexing-explain/) | Indexes + reading EXPLAIN |
| 03 | [labs/03-transactions-isolation](labs/03-transactions-isolation/) | Reproduce read anomalies across sessions |
| 04 | [labs/04-replication](labs/04-replication/) | Postgres primary + read replica, observe lag |
| 05 | [labs/05-partitioning-sharding](labs/05-partitioning-sharding/) | Declarative partitioning + sharding concepts |
| 06 | [labs/06-nosql-modeling](labs/06-nosql-modeling/) | MongoDB document modeling vs relational |

---

## Cheatsheets

- [Interview question bank](cheatsheets/interview-questions.md) — ~65 Q&A + follow-ups
- [SQL cheatsheet](cheatsheets/sql-cheatsheet.md) — SQL essentials, EXPLAIN, indexing rules
- [Decision cheatsheet](cheatsheets/decision-cheatsheet.md) — isolation matrix, CAP quadrants, SQL-vs-NoSQL table, tuning checklist

---

## Suggested Schedule

| Week | Modules | Labs | Hours |
|------|---------|------|-------|
| 1 | 1-3 | 00-01 | ~8 |
| 2 | 4-5 | 02 | ~8 |
| 3 | 6-7 | 03 | ~8 |
| 4 | 8-11 | 04-05 | ~10 |
| 5 | 12-14 + interview bank | 06 | ~8 |

---

## Interactive Canvas

Open the companion Canvas beside the chat for the CAP quadrant, isolation-level matrix, index-type comparison, module navigation, and a progress tracker:

`C:\Users\yosh0225\.cursor\projects\empty-window\canvases\database-systems-study-guide.canvas.tsx`

---

## How Each Module Is Structured

1. **TL;DR** — the mental model in a few lines
2. **Concept** — plain-language explanation
3. **How It Really Works** — internals with a diagram
4. **Why / When / Trade-offs** — senior decision-making
5. **Worked Scenario** — a realistic situation end-to-end
6. **Gotchas & Failure Modes** — what bites people
7. **Interview Q&A** — sharp answers + follow-ups
8. **Verify** — commands to run
9. **Further Reading** — authoritative sources

---

## Official References

- [PostgreSQL Documentation](https://www.postgresql.org/docs/)
- [MongoDB Manual](https://www.mongodb.com/docs/manual/)
- *Designing Data-Intensive Applications* — Martin Kleppmann
- [Use The Index, Luke!](https://use-the-index-luke.com/) — SQL indexing
- [Jepsen](https://jepsen.io/analyses) — consistency analyses of real databases
