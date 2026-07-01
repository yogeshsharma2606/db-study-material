# Module 2 — Relational Model & Schema Design

## TL;DR

The relational model stores facts as **rows in tables (relations)**, identifies each row with a **primary key**, and connects tables with **foreign keys**. Integrity constraints (PK, FK, UNIQUE, NOT NULL, CHECK) push correctness *into the database* so every application gets it for free. Good schema design models entities and their relationships honestly; **anomalies** (the bugs Module 3 fixes) appear when one table is forced to store facts about more than one thing.

## Concept

A **relation** is a table: a set of **tuples** (rows), each with the same **attributes** (columns). Key terms:

- **Primary key (PK)** — the column(s) that uniquely identify a row. Every table should have one. A **natural key** comes from the data (e.g., email); a **surrogate key** is a synthetic id (`SERIAL`/`UUID`) with no business meaning. Surrogates are usually preferred because business values change.
- **Foreign key (FK)** — a column that references another table's PK, enforcing **referential integrity**: you can't reference a customer that doesn't exist, and (with the right rule) you can't delete a customer who still has orders.
- **Candidate key** — any minimal set of columns that could serve as PK. **Composite key** — a PK made of multiple columns.

**Relationships** between entities come in three shapes:

- **One-to-many** (most common): one customer has many orders. The FK lives on the "many" side (`orders.customer_id`).
- **Many-to-many**: a student takes many courses, a course has many students. Modeled with a **junction/join table** (`enrollments(student_id, course_id)`).
- **One-to-one**: split off rarely-used or sensitive columns; the FK (often also UNIQUE) lives on either side.

## How It Really Works (Internals)

### Constraints as enforced invariants

```mermaid
erDiagram
    CUSTOMER ||--o{ ORDER : places
    ORDER ||--|{ ORDER_ITEM : contains
    PRODUCT ||--o{ ORDER_ITEM : "appears in"
    CUSTOMER {
      int id PK
      string email UK
      string name
    }
    ORDER {
      int id PK
      int customer_id FK
      timestamp created_at
    }
    ORDER_ITEM {
      int order_id FK
      int product_id FK
      int qty
    }
    PRODUCT {
      int id PK
      string name
      numeric price
    }
```

The database enforces these constraints on **every write**, regardless of which app or script does it:

| Constraint | Guarantees |
|-----------|------------|
| `PRIMARY KEY` | Unique + NOT NULL identity per row; usually backs the clustered/primary index |
| `FOREIGN KEY` | The referenced row exists (referential integrity) |
| `UNIQUE` | No duplicate values in the column(s) |
| `NOT NULL` | Value is mandatory |
| `CHECK` | Domain rule, e.g. `price >= 0`, `status IN (...)` |
| `DEFAULT` | Value when none supplied |

### Referential actions

Foreign keys carry an **ON DELETE / ON UPDATE** rule that decides what happens to children when the parent changes:

- `RESTRICT` / `NO ACTION` — block the delete if children exist (safe default).
- `CASCADE` — delete/update children too (convenient, dangerous — a single delete can wipe a subtree).
- `SET NULL` — orphan the children by nulling the FK.

### NULL is not zero, not empty, not false

`NULL` means "unknown / not applicable." It propagates through expressions (`NULL = NULL` is **unknown**, not true), is skipped by most aggregates, and requires `IS NULL` to test. This three-valued logic is a perennial source of bugs and interview questions.

### Surrogate vs natural keys

- **Surrogate** (`id SERIAL`/`UUID`): stable, compact, never changes — but meaningless and needs a join to make sense.
- **Natural** (email, ISBN): meaningful, but business values mutate and can be reused, which breaks FKs. Common practice: surrogate PK for joins **plus** a UNIQUE constraint on the natural key for integrity.

## Why / When / Trade-offs

- **Push integrity into the schema** when correctness matters more than raw write speed. The DB enforces rules even when a buggy service or a manual `UPDATE` runs. The cost: constraints add write-time checks and can make bulk loads slower.
- **FKs vs app-level checks**: FKs are bulletproof and self-documenting but add overhead and can complicate sharding (you can't easily FK across shards). Some high-scale systems drop FKs and enforce integrity in the app — a deliberate trade of safety for scale.
- **Surrogate keys** are the pragmatic default; reach for natural keys only when the value is truly immutable and you benefit from avoiding a lookup.
- **Wide vs narrow tables**: cramming many nullable columns into one table is flexible but signals a modeling problem (see anomalies). Splitting into related tables is cleaner but adds joins.

## Worked Scenario

You're modeling a blog. First attempt — one table:

```
posts(id, title, body, author_name, author_email, author_bio, tag1, tag2, tag3)
```

Problems immediately appear:
- An author's bio is **duplicated** in every post they write. Update it in one place and the others drift (**update anomaly**).
- A brand-new author with no posts yet **can't be stored** at all (**insertion anomaly**).
- `tag1/tag2/tag3` caps tags at three and makes "find posts tagged X" a mess.

The relational fix models the real entities and relationships:

```
authors(id PK, name, email UNIQUE, bio)
posts(id PK, title, body, author_id FK -> authors.id, created_at)
tags(id PK, name UNIQUE)
post_tags(post_id FK, tag_id FK, PRIMARY KEY(post_id, tag_id))   -- many-to-many
```

Now each fact lives in exactly one place, authors exist independently of posts, and tags are unlimited and queryable. This is normalization (Module 3) in action.

## Gotchas & Failure Modes

- **No primary key** — replication, dedup, and updates all suffer; some tools refuse to work. Always define a PK.
- **`ON DELETE CASCADE` everywhere** — one `DELETE` quietly removes half the database. Use `RESTRICT` by default; cascade only where the child genuinely cannot exist without the parent.
- **NULL in a UNIQUE column** — most databases treat multiple NULLs as distinct, so a UNIQUE constraint won't stop multiple NULL rows.
- **Storing CSV in a column** (`tags = 'a,b,c'`) — unqueryable, unindexable, unjoinable. Use a junction table.
- **Using a mutable natural key as PK** — when the email/username changes, every FK referencing it must change too. Surrogate keys avoid this.
- **Forgetting to index foreign keys** — FKs are not auto-indexed in Postgres; unindexed FKs make joins and cascading deletes slow.

## Interview Q&A

**Q: What's the difference between a primary key and a unique key?**
A: Both enforce uniqueness. A primary key also implies NOT NULL and there's exactly one per table (it's the row's identity, usually backing the main index). A table can have many UNIQUE constraints, and UNIQUE columns may allow NULLs.

**Q: Surrogate vs natural key — which do you prefer and why?**
A: Surrogate by default: it's stable, compact, and never changes, so foreign keys stay valid even when business data mutates. I still add a UNIQUE constraint on the natural key for integrity. Natural keys only when the value is genuinely immutable and avoiding a join is worth it.

**Q: How do you model a many-to-many relationship?**
A: With a junction table holding the two foreign keys, typically with a composite primary key on the pair. E.g., `enrollments(student_id, course_id)`. You can hang extra attributes (like `enrolled_at`) on the junction too.

**Q: What does a foreign key actually guarantee, and what are the ON DELETE options?**
A: Referential integrity — the referenced row must exist. ON DELETE options: RESTRICT/NO ACTION (block), CASCADE (delete children), SET NULL (orphan them). I default to RESTRICT to avoid accidental mass deletes.

**Q: Explain NULL semantics.**
A: NULL means unknown/absent. Comparisons with NULL yield "unknown," so you must use `IS NULL`. Aggregates like `SUM`/`AVG` skip NULLs, `COUNT(col)` ignores them but `COUNT(*)` doesn't. It's three-valued logic, which trips up filters and joins.
↳ *What does `WHERE col <> 'x'` do to NULL rows?* It excludes them — NULL `<> 'x'` is unknown, not true, so you must add `OR col IS NULL` if you want them.

## Verify

```sql
-- Run in psql (Lab 00 / Lab 01)
CREATE TABLE authors (
  id    SERIAL PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  name  TEXT NOT NULL,
  bio   TEXT
);

CREATE TABLE posts (
  id         SERIAL PRIMARY KEY,
  author_id  INT NOT NULL REFERENCES authors(id) ON DELETE RESTRICT,
  title      TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT now()
);

-- Referential integrity blocks orphans:
INSERT INTO posts(author_id, title) VALUES (999, 'oops');  -- ERROR: FK violation

-- NULL three-valued logic:
SELECT NULL = NULL AS eq, NULL IS NULL AS is_null;          -- eq = NULL, is_null = true
```

## Further Reading

- [PostgreSQL: Data Definition (Constraints)](https://www.postgresql.org/docs/current/ddl-constraints.html)
- [PostgreSQL: Foreign Keys](https://www.postgresql.org/docs/current/tutorial-fk.html)
- *Database Design for Mere Mortals* — Hernandez
- [Use The Index, Luke! — Foreign keys](https://use-the-index-luke.com/sql/where-clause/the-equals-operator/concatenated-keys)
