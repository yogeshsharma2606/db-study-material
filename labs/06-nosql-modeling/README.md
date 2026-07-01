# Lab 06 — NoSQL Document Modeling (MongoDB)

Model the same blog data two ways — **embedded** vs **referenced** — and feel the trade-offs that define NoSQL data modeling.

## Objectives

- Embed a one-to-few, read-together aggregate (order + items) for single-read access
- Reference shared/independent data (author across posts), with a `$lookup` join
- See why unbounded data (comments) must be referenced, not embedded
- Understand denormalization drift

## Steps

### 1. Run the script

```bash
docker cp modeling.js db-study-mongo:/tmp/modeling.js
docker exec -it db-study-mongo mongosh studydb /tmp/modeling.js
```

Or interactively:

```bash
docker exec -it db-study-mongo mongosh
```
```javascript
use studydb
load("/tmp/modeling.js")   // after docker cp, or paste the file
```

### 2. What to look for

| Pattern | In the script | Lesson |
|---------|---------------|--------|
| **Embed** | `orders` doc holds `items[]` | One read gets the whole order; single-doc update is atomic |
| **Reference** | `posts.author_id -> authors._id` | Shared/independent data; join with `$lookup` |
| **Unbounded -> reference** | `comments` in own collection | Embedding ever-growing arrays blows the 16MB doc limit |
| **Drift** | renaming the author | Referencing keeps one source of truth; embedding copies would need syncing |

### 3. Compare with the relational version (Lab 01)

In Lab 01 you normalized into `customers/orders/order_items` and reassembled with **joins**. Here you *chose* per-relationship whether to embed (denormalize) or reference — driven by **access patterns and growth**, because there's no query planner to optimize joins for you.

### 4. Experiment

```javascript
// Try embedding a snapshot AND referencing the source - a common hybrid:
db.posts.updateOne({ _id: "p1" }, { $set: { author_name: "Ann B." } });  // snapshot for fast reads
// ...now the authors collection is the source of truth; the snapshot can drift.

// Count documents that would join (scatter for analytics across all docs is awkward):
db.posts.countDocuments({ author_id: "u7" });
```

## Decision rule

- **Embed**: one-to-few, read together, owned by parent, want atomic single-doc updates.
- **Reference**: many-to-many, large/unbounded, or independently changing data.
- **Duplicate on write** to speed reads is idiomatic NoSQL — but you own keeping the copies in sync.

## Cleanup

```javascript
db.orders.drop(); db.authors.drop(); db.posts.drop(); db.comments.drop();
```

## Related Modules

- [Module 14 — NoSQL Data Modeling](../../modules/14-nosql-modeling.md)
- [Module 1 — Data Models & The Database Landscape](../../modules/01-data-models.md)
- [Module 12 — Choosing SQL vs NoSQL](../../modules/12-sql-vs-nosql.md)
