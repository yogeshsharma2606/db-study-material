# Module 14 — NoSQL Data Modeling

## TL;DR

NoSQL modeling inverts the relational rule: instead of normalizing around entities, you **model around your queries**. The golden rule is **"design for your access patterns first."** Decide whether to **embed** (denormalize related data into one document/item for single-read access) or **reference** (link by id, like a relational FK). Each NoSQL family has its own modeling discipline: documents embed aggregates, key-value stores design composite keys, wide-column stores design around the partition+clustering key, and graphs model edges as first-class.

## Concept

In relational design you normalize first and let the flexible query planner figure out joins later. In NoSQL there's usually **no join and no ad-hoc optimizer**, so you must know your queries *before* you model, then shape the data so each query is a single, cheap operation.

The core tension is **embedding vs referencing**:

- **Embed (denormalize)** — nest related data inside the parent (an order with its line items in one document). One read gets everything; great for data read together. Cost: duplication and harder updates if embedded data is shared/changes often, plus document size limits.
- **Reference (normalize)** — store an id pointing to another document/collection, like a foreign key. Avoids duplication; but reading the whole picture needs multiple round trips (application-side joins).

Rule of thumb: **embed for "contains"/read-together one-to-few relationships; reference for many-to-many, large, or independently-changing data.**

## How It Really Works (Internals)

### Document modeling (MongoDB, Couchbase)

```javascript
// EMBEDDED: order with line items - one read, atomic update of the whole order
{
  _id: "order_1001",
  customer: { id: "c42", name: "Ann" },   // small, read-together snapshot
  items: [
    { sku: "PEN", qty: 2, price: 1.50 },
    { sku: "PAD", qty: 1, price: 3.00 }
  ],
  total: 6.00, status: "shipped"
}

// REFERENCED: post references author by id (author changes independently, shared by many posts)
{ _id: "post_9", title: "Hello", author_id: "u7", body: "..." }
```

- **Embed** when the child has no independent life (line items belong to one order), the relationship is one-to-few, and you read them together.
- **Reference** when data is shared (an author across many posts), grows unbounded (a user's millions of events), or changes independently (update once vs update every copy).
- **Watch document size & unbounded arrays** — an array that grows forever (all comments embedded in a post) eventually blows the document limit and slows every read. Use referencing or the "bucket" pattern.

### Key-value modeling (Redis, DynamoDB)

- Everything is accessed by **key**, so design the key to match the lookup: `user:42:profile`, `session:abc`, `cart:42`.
- **DynamoDB single-table design**: combine many entity types in one table using a **partition key (PK)** + **sort key (SK)** and **composite keys** to support multiple access patterns. E.g., PK=`USER#42`, SK=`PROFILE` / `ORDER#1001` lets one query fetch a user and all their orders. You pre-bake every access pattern into the key design.
- **GSIs (Global Secondary Indexes)** add alternate access patterns at extra cost.

### Wide-column modeling (Cassandra)

- Model around the **primary key = partition key + clustering columns**. The partition key decides which node (Module 11); clustering columns decide sort order within the partition.
- **One table per query** is normal — you denormalize the same data into multiple tables, each keyed for a specific query. Writes are cheap (LSM, Module 4), so duplicating on write to make reads single-partition is the right trade.
- Avoid unbounded partitions and cross-partition queries (scatter-gather).

### Graph modeling (Neo4j)

- **Nodes** (entities) and **edges/relationships** (with types and properties) are first-class. "Friends of friends," shortest path, and fraud-ring detection are cheap traversals that would be exponential self-joins in SQL.
- Model the relationships you'll traverse as explicit edges.

### The mantra

```mermaid
flowchart LR
    q["List your access patterns"] --> model["Model data so each pattern = 1 cheap op"]
    model --> embed{"Read together &<br/>owned by parent?"}
    embed -->|"yes"| e["Embed / denormalize"]
    embed -->|"no (shared/large/independent)"| r["Reference by id"]
```

## Why / When / Trade-offs

- **Embed when**: one-to-few, read together, child owned by parent, atomicity over the aggregate matters (a single-document update is atomic in MongoDB). Win: single-read, atomic. Cost: duplication, update fan-out, size limits.
- **Reference when**: many-to-many, large/unbounded, or independently updated data. Win: no duplication, smaller documents. Cost: application-side joins, multiple round trips.
- **Duplicate on write to optimize reads** is idiomatic NoSQL (especially Cassandra) — you accept write amplification and the job of keeping copies in sync because reads are the hot path.
- **You trade flexibility for speed**: the model is fast for designed queries and painful for new ones. A new access pattern may mean a migration or a new denormalized table — the opposite of relational's ad-hoc freedom.
- **Consistency burden moves to the app**: with denormalized copies, you (not the DB) keep them consistent — via transactions where supported, change streams, or background jobs.

## Worked Scenario

Model a blog in MongoDB given the access patterns: (a) show a post with its author and recent comments; (b) list all posts by an author; (c) a post can have thousands of comments.

1. **Author on post** — embed a *small snapshot* `{author_id, author_name}` for display (avoids a lookup on the hot read path), but keep the source of truth in an `authors` collection (reference) because the author is shared and editable.
2. **Comments** — do **not** embed all of them (unbounded array -> document bloat). Put comments in their own collection referencing `post_id`, and embed just the **latest few** in the post for the initial render ("most recent comments" pattern).
3. **Posts by author** — reference `author_id` on posts and index it, so query (b) is a single indexed lookup.
4. **Keeping the snapshot fresh** — when an author renames, update the `authors` doc and run a background job (or change stream) to refresh the denormalized `author_name` on their posts; accept brief staleness.

Contrast with relational: there you'd just normalize into `authors`/`posts`/`comments` and join. In MongoDB you *chose* what to embed vs reference based on read patterns and growth — that's the whole skill.

## Gotchas & Failure Modes

- **Modeling like relational (over-referencing)** — splitting everything into separate collections and doing app-side joins throws away NoSQL's single-read advantage and is slow.
- **Embedding unbounded arrays** — comments/events that grow forever blow the document size limit (16 MB in MongoDB) and make every read heavy. Reference or bucket them.
- **Not knowing access patterns up front** — NoSQL punishes this hard; you may have to remodel/migrate. (If queries are truly unknown, that's a signal to use relational.)
- **Forgetting denormalized data drifts** — duplicated author names/counts go stale unless you actively sync them.
- **Hot partitions** — a wide-column/key-value partition key with low cardinality or a celebrity value overloads one node (Module 11).
- **Assuming cross-document atomicity for free** — single-document updates are atomic; multi-document needs explicit transactions (supported in modern MongoDB but with cost) or saga-style handling.
- **Cross-collection/scatter queries** — analytics across all documents is awkward; push to an OLAP store.

## Interview Q&A

**Q: How is data modeling different in NoSQL vs relational?**
A: Relational: normalize around entities first, then query flexibly with joins via the optimizer. NoSQL: identify your access patterns first, then model the data so each query is a single cheap operation — often denormalizing/duplicating data and shaping keys to match queries. You trade ad-hoc flexibility for read performance on known patterns.

**Q: Embedding vs referencing — how do you choose?**
A: Embed when related data is one-to-few, read together, and owned by the parent (order line items) — one read, atomic updates. Reference when data is many-to-many, large/unbounded, or changes independently (an author shared by many posts) — avoids duplication at the cost of application-side joins. Often you mix: embed a small snapshot for reads, reference the source of truth.

**Q: What's the danger of embedding?**
A: Unbounded growth (an ever-growing array blows the document size limit and slows reads) and update fan-out/staleness (duplicated data must be kept in sync). For shared or unbounded data, reference instead.

**Q: What is single-table design in DynamoDB?**
A: Storing multiple entity types in one table using a composite partition+sort key so a single query can fetch related items (e.g., a user and all their orders under PK=USER#42). You pre-design keys (and GSIs) for every access pattern, trading modeling flexibility for predictable single-digit-ms lookups.

**Q: Why does Cassandra recommend one table per query?**
A: Reads must hit a single partition to be fast, and there are no joins. Since LSM-based writes are cheap, you denormalize the same data into multiple tables, each keyed (partition + clustering) for a specific query — duplicating on write to keep every read single-partition.

**Q: How do you keep denormalized NoSQL data consistent?**
A: With application logic: update copies in a transaction where supported, react to change streams/CDC to propagate updates, or run background reconciliation jobs — accepting eventual consistency. The database won't do it for you the way a relational normalized schema would.
↳ *When would you just use relational instead?* When access patterns are unknown/ad-hoc, you need multi-entity ACID, or relationships are highly interconnected with joins — relational's flexibility and integrity win.

## Verify

```javascript
// MongoDB embedding vs referencing (Lab 06)
// Embedded - one read gets the whole order
db.orders.insertOne({
  _id: "o1", customer: { id: "c42", name: "Ann" },
  items: [{ sku: "PEN", qty: 2 }], total: 3.0
});
db.orders.findOne({ _id: "o1" });            // single read, no join

// Referenced - author shared across posts
db.authors.insertOne({ _id: "u7", name: "Ann" });
db.posts.insertOne({ _id: "p1", author_id: "u7", title: "Hi" });
db.posts.aggregate([                          // application-side join via $lookup
  { $lookup: { from: "authors", localField: "author_id",
               foreignField: "_id", as: "author" } }
]);
```

## Further Reading

- [MongoDB: Data Modeling](https://www.mongodb.com/docs/manual/data-modeling/)
- [MongoDB: Embedded vs References](https://www.mongodb.com/docs/manual/core/data-model-design/)
- [DynamoDB: NoSQL Design & single-table](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-modeling-nosql-B.html)
- [Cassandra: Data Modeling](https://cassandra.apache.org/doc/latest/cassandra/data_modeling/intro.html)
- *Designing Data-Intensive Applications*, Ch. 2 (query languages & data models)
