# Module 3 — Normalization vs Denormalization

## TL;DR

**Normalization** organizes data so every fact lives in exactly one place, eliminating redundancy and the **insert/update/delete anomalies** it causes. You normalize by progressively removing repeating groups and dependencies (1NF -> 2NF -> 3NF -> BCNF). **Denormalization** deliberately reintroduces redundancy to make reads faster, accepting the burden of keeping copies in sync. Normalize first for correctness; denormalize later, selectively, for measured performance.

## Concept

Redundant data is the root of corruption. If a customer's address is copied into every order, the copies inevitably diverge. **Normalization** is a formal process to remove that redundancy by splitting tables according to their **functional dependencies** (which columns determine which).

The three anomalies normalization prevents:

- **Update anomaly** — a fact is stored in many rows; updating only some leaves the data inconsistent (one order says the customer is in Pune, another says Mumbai).
- **Insertion anomaly** — you can't record one fact without another being present (can't add a product to a category that has no products, if category lives only in the products table).
- **Deletion anomaly** — deleting one row destroys an unrelated fact (deleting the last order for a customer erases the customer's existence).

## How It Really Works (Internals)

### The normal forms (interview essentials)

```mermaid
flowchart LR
    un["Unnormalized: repeating groups"] --> nf1["1NF: atomic values, no repeating groups"]
    nf1 --> nf2["2NF: no partial dependency on part of a composite key"]
    nf2 --> nf3["3NF: no transitive dependency (non-key -> non-key)"]
    nf3 --> bcnf["BCNF: every determinant is a candidate key"]
```

- **1NF (First Normal Form)** — each cell holds a single atomic value; no repeating groups or arrays-as-columns. Fix `tag1,tag2,tag3` by moving tags to their own rows.
- **2NF** — already 1NF **and** no non-key column depends on only *part* of a composite key. Only relevant when the PK is composite. Example: in `order_items(order_id, product_id, product_name)`, `product_name` depends only on `product_id`, not the whole key -> move it to `products`.
- **3NF** — already 2NF **and** no **transitive dependency** (a non-key column determined by another non-key column). Example: `employees(id, dept_id, dept_name)` — `dept_name` depends on `dept_id`, not directly on the employee. Move it to a `departments` table.
- **BCNF (Boyce-Codd)** — a stricter 3NF: **every** determinant must be a candidate key. Handles rare edge cases with overlapping candidate keys. "Every non-key fact depends on the key, the whole key, and nothing but the key" (3NF), and BCNF tightens the few remaining cases.

The practical target for most OLTP schemas is **3NF / BCNF**.

### Functional dependency, the underlying idea

`A -> B` ("A determines B") means each value of A maps to exactly one value of B. Normalization is just arranging tables so that every non-key column is functionally dependent on the **whole primary key and nothing else**. Anomalies are exactly the symptoms of a dependency that doesn't fit that rule.

### Denormalization: trading writes for reads

Denormalization copies or precomputes data to avoid joins/aggregations at read time:

- **Duplicated columns** — store `customer_name` on `orders` to skip a join when listing orders.
- **Precomputed aggregates** — store `comment_count` on `posts` instead of `COUNT(*)` every read.
- **Materialized views** — the database maintains a precomputed query result you can index.

The cost is **write amplification and drift risk**: every copy must be updated together (in a transaction, via triggers, or via async jobs), or the copies lie.

## Why / When / Trade-offs

- **Normalize (3NF) by default** — it's correct, compact, and flexible. Storage is cheap; data corruption is expensive. Joins on indexed keys are fast for OLTP-sized data.
- **Denormalize when** profiling shows a specific read is too slow and the join/aggregation is the proven cause — typically read-heavy, latency-critical paths (dashboards, feeds, hot list views).
- **Document/NoSQL stores lean denormalized by design** — embedding related data in one document is denormalization that buys single-read access at the cost of update complexity (Module 14).
- **The trade-off in one line:** normalization optimizes writes and integrity; denormalization optimizes reads at the cost of write complexity and consistency risk. Choose based on read/write ratio and how stale a copy may be.

## Worked Scenario

A reporting query for "orders with customer name and city" is slow because it joins `orders -> customers` millions of times for a dashboard that loads constantly.

1. **Confirm the cause** with `EXPLAIN ANALYZE` (Module 5) — yes, the join dominates.
2. **Option A (keep normalized):** add the right indexes and a covering index; often enough.
3. **Option B (denormalize):** add `customer_name` and `city` columns to `orders`, populate on insert, and keep them current with a trigger or by updating both in the same transaction when a customer moves. Reads now need no join.
4. **Option C (materialized view):** `CREATE MATERIALIZED VIEW order_report AS SELECT ... JOIN ...;` refreshed on a schedule — great when slight staleness is acceptable.

You picked B because the dashboard is read 1000:1 over writes and customer city changes are rare — but you documented that `orders.city` is a denormalized copy and added the trigger so it can't silently drift.

## Gotchas & Failure Modes

- **Over-normalization** — splitting into so many tables that simple reads need 8 joins. Past a point, normalization hurts. 3NF is usually the sweet spot.
- **Denormalizing without a sync mechanism** — the copy drifts the moment the source changes. Always pair denormalized data with triggers, transactional updates, or a rebuild job.
- **Denormalizing prematurely** — adding redundancy before you have a measured performance problem buys you write complexity and bugs for no gain. Normalize first.
- **Repeating groups disguised as JSON** — stuffing an array into a `jsonb` column to "avoid a join" is denormalization; fine if read together, painful if you need to query/aggregate across the elements.
- **Confusing 2NF/3NF in interviews** — remember: 2NF is about *partial* dependency on a composite key; 3NF is about *transitive* dependency through another non-key column.

## Interview Q&A

**Q: What is normalization and why do it?**
A: Organizing tables so each fact lives in one place, by removing redundancy based on functional dependencies. It prevents insert, update, and delete anomalies and keeps data consistent. The typical target is 3NF.

**Q: Explain the three anomalies.**
A: Update anomaly — a duplicated fact updated in some rows but not others becomes inconsistent. Insertion anomaly — you can't store one fact without unrelated data being present. Deletion anomaly — removing a row destroys an unrelated fact. All three stem from storing multiple things' facts in one table.

**Q: Walk through 1NF, 2NF, 3NF.**
A: 1NF — atomic values, no repeating groups. 2NF — 1NF plus no non-key column depends on only part of a composite key. 3NF — 2NF plus no transitive dependency (no non-key column determined by another non-key column). Mnemonic: every non-key depends on the key, the whole key, and nothing but the key.

**Q: 3NF vs BCNF?**
A: BCNF is stricter: every determinant must be a candidate key. It handles edge cases with overlapping/composite candidate keys that 3NF allows. Most schemas in 3NF are already in BCNF; the difference matters only in specific multi-candidate-key situations.

**Q: When would you denormalize?**
A: When a specific read path is provably too slow due to joins or aggregation, the workload is read-heavy, and some staleness or extra write work is acceptable. I'd add the redundant column/aggregate or a materialized view and ensure it's kept in sync transactionally or via triggers.
↳ *How do you keep denormalized data consistent?* Update all copies in one transaction, use triggers, or rebuild via a scheduled/materialized-view refresh — and document that the column is a derived copy.

**Q: Is NoSQL normalized or denormalized?**
A: Typically denormalized — document stores embed related data so it's read in one operation. That optimizes reads and matches access patterns but pushes the consistency burden (updating duplicated data) onto the application.

## Verify

```sql
-- Unnormalized -> anomalies (Lab 01 reproduces this)
CREATE TABLE bad_orders (
  order_id INT, customer_email TEXT, customer_city TEXT, product TEXT
);
-- Update anomaly: change a city in only some rows and they disagree.

-- 3NF version
CREATE TABLE customers (id SERIAL PRIMARY KEY, email TEXT UNIQUE, city TEXT);
CREATE TABLE orders   (id SERIAL PRIMARY KEY, customer_id INT REFERENCES customers(id));
CREATE TABLE order_items (order_id INT REFERENCES orders(id), product TEXT, qty INT);

-- Denormalize a read with a materialized view
CREATE MATERIALIZED VIEW order_report AS
  SELECT o.id, c.email, c.city FROM orders o JOIN customers c ON c.id = o.customer_id;
REFRESH MATERIALIZED VIEW order_report;
```

## Further Reading

- *Database System Concepts* (Silberschatz), normalization chapter
- [PostgreSQL: Materialized Views](https://www.postgresql.org/docs/current/rules-materializedviews.html)
- [Wikipedia: Database normalization](https://en.wikipedia.org/wiki/Database_normalization) (good normal-form table)
- *Designing Data-Intensive Applications*, Ch. 2 (normalization vs denormalization)
