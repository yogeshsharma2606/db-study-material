# Module 7 — Isolation Levels & Concurrency Control

## TL;DR

Perfect isolation (every transaction acts as if it ran alone) is expensive, so SQL defines **isolation levels** that trade correctness for concurrency by *permitting* certain anomalies. The anomalies, weakest to strongest protection: **dirty read -> non-repeatable read -> phantom read** (plus **lost update** and **write skew**). The four standard levels — **Read Uncommitted, Read Committed, Repeatable Read, Serializable** — each forbid more anomalies. Databases implement isolation with **locking** and/or **MVCC** (multi-version concurrency control).

## Concept

When transactions run concurrently, their reads and writes interleave. Without control, you get **read/write anomalies**. The SQL standard categorizes them and defines levels that forbid them:

The anomalies:

- **Dirty read** — T1 reads data T2 wrote but hasn't committed; T2 rolls back, so T1 read something that never existed.
- **Non-repeatable read** — T1 reads a row, T2 updates+commits it, T1 reads again and gets a *different value* for the same row.
- **Phantom read** — T1 runs a range query, T2 inserts a *new row* matching it and commits, T1 re-runs the query and sees an extra row (a "phantom").
- **Lost update** — T1 and T2 both read a value, both update based on it, one overwrites the other's change (the classic read-modify-write race).
- **Write skew** — two transactions read overlapping data and each writes based on what they read, individually valid but jointly violating an invariant (e.g., both doctors go off-call because each saw the other still on-call).

## How It Really Works (Internals)

### The standard isolation levels and what they allow

| Isolation Level | Dirty Read | Non-Repeatable Read | Phantom Read |
|-----------------|:----------:|:-------------------:|:------------:|
| **Read Uncommitted** | Possible | Possible | Possible |
| **Read Committed** | Prevented | Possible | Possible |
| **Repeatable Read** | Prevented | Prevented | Possible* |
| **Serializable** | Prevented | Prevented | Prevented |

\* The SQL standard allows phantoms at Repeatable Read, but some engines (e.g., PostgreSQL's snapshot-based Repeatable Read) prevent them too. Always know your **specific engine's** behavior.

```mermaid
flowchart LR
    ru["Read Uncommitted: allows all anomalies"] --> rc["Read Committed: no dirty reads"]
    rc --> rr["Repeatable Read: + no non-repeatable reads"]
    rr --> ser["Serializable: + no phantoms (full isolation)"]
```

### Two ways to enforce isolation

**1. Locking (pessimistic).** Acquire locks before access; conflicting transactions wait.
- **Shared (read) locks** and **exclusive (write) locks**.
- **Two-Phase Locking (2PL)**: acquire all locks (growing phase), then release (shrinking phase); strict 2PL holds write locks to commit. This gives serializability but reduces concurrency and risks **deadlocks**.

**2. MVCC (optimistic, multi-version).** Used by PostgreSQL, Oracle, MySQL/InnoDB, SQL Server (RCSI).
- Each write creates a **new version** of the row tagged with the transaction's id/timestamp; old versions remain.
- Each transaction reads from a **consistent snapshot** — the set of versions committed as of its start (or statement start).
- **Readers never block writers and writers never block readers** — the headline MVCC benefit. Only writer-writer conflicts on the same row contend.
- Postgres specifics: `Read Committed` takes a new snapshot per *statement*; `Repeatable Read`/`Serializable` take one snapshot per *transaction*. Old versions are cleaned up by **VACUUM** (dead-tuple bloat is the cost).

### Serializable: two implementations

- **Strict 2PL** — locks everything; correct but low concurrency.
- **Serializable Snapshot Isolation (SSI)** — Postgres's approach: run optimistically on snapshots, *detect* dangerous read/write dependency cycles at commit, and **abort** one transaction with a serialization error. Great concurrency, but apps must **retry** aborted transactions.

### Preventing lost updates

- **Optimistic**: version column / `WHERE updated_at = :seen` (compare-and-swap); retry on mismatch. Or use Repeatable Read/Serializable which detect the conflict.
- **Pessimistic**: `SELECT ... FOR UPDATE` locks the row so the second reader waits.
- **Atomic write**: `UPDATE accounts SET balance = balance - 100 WHERE ...` does read-modify-write in one statement, avoiding the race entirely.

## Why / When / Trade-offs

- **Read Committed (default in Postgres/Oracle/SQL Server)** — good default: no dirty reads, high concurrency. Accept that two reads in one transaction may differ.
- **Repeatable Read (default in MySQL/InnoDB)** — choose when a transaction must see a stable snapshot (reports, multi-step reads that must agree). In Postgres it also blocks phantoms.
- **Serializable** — choose when correctness is paramount and anomalies like write skew are unacceptable (financial invariants, booking systems). Cost: lower throughput and the need to handle serialization-failure **retries**.
- **Higher isolation = more correctness, less concurrency** (more locking/aborts). Pick the **lowest level that preserves your invariants**, and handle the rest with explicit locking (`FOR UPDATE`) or atomic statements where needed.

## Worked Scenario

A booking system: two users try to grab the **last seat**.

- **At Read Committed**: both read `seats_available = 1`, both `UPDATE seats_available = 0`, both commit -> **two bookings, one seat** (a lost update / oversell).
- **Fix 1 — atomic conditional write:** `UPDATE seats SET available = available - 1 WHERE id = :x AND available > 0;` and check `rowcount`. The DB serializes the row writes; the loser updates 0 rows and is rejected.
- **Fix 2 — pessimistic lock:** `SELECT available FROM seats WHERE id=:x FOR UPDATE;` — the second transaction blocks until the first commits, then sees 0.
- **Fix 3 — Serializable:** both run on snapshots; the conflicting one aborts with a serialization error and the app retries, finding no seat.

All three are valid; you choose based on contention and whether you can add retry logic.

## Gotchas & Failure Modes

- **Assuming default isolation is the same everywhere** — Postgres/Oracle/SQL Server default to Read Committed; MySQL/InnoDB defaults to Repeatable Read. Know your engine.
- **Repeatable Read ≠ no phantoms in the standard**, but *does* prevent them in Postgres. Don't generalize across engines.
- **Lost updates at Read Committed** — the most common real bug. Use atomic updates, `FOR UPDATE`, or higher isolation.
- **Write skew survives Repeatable Read/Snapshot Isolation** — only Serializable (true SSI) catches it. Classic in on-call/inventory invariants.
- **Not retrying serialization failures** — at Serializable, transactions *will* be aborted; code must catch the error and retry, or users see random failures.
- **MVCC bloat** — long transactions keep old versions alive, preventing VACUUM and bloating tables in Postgres.
- **Deadlocks under locking** — two transactions lock rows in opposite order; the DB kills one. Acquire locks in a consistent order.

## Interview Q&A

**Q: What are the SQL isolation levels and which anomalies does each prevent?**
A: Read Uncommitted (allows dirty, non-repeatable, phantom); Read Committed (prevents dirty reads); Repeatable Read (also prevents non-repeatable reads; phantoms allowed by the standard but prevented in Postgres); Serializable (prevents all, behaves as if transactions ran one at a time).

**Q: Explain dirty, non-repeatable, and phantom reads.**
A: Dirty read — reading another transaction's uncommitted change that may be rolled back. Non-repeatable read — re-reading the same row and getting a different value because another transaction updated+committed it. Phantom read — re-running a range query and finding new rows another transaction inserted.

**Q: What is MVCC and what's its key advantage?**
A: Multi-Version Concurrency Control keeps multiple versions of each row; each transaction reads a consistent snapshot. The big win: readers don't block writers and writers don't block readers, so read-heavy workloads get high concurrency without read locks. The cost is storing and cleaning up old versions (VACUUM in Postgres).

**Q: How does Serializable get implemented without locking everything?**
A: Serializable Snapshot Isolation — transactions run optimistically on snapshots; the engine tracks read/write dependencies and aborts a transaction if it detects a cycle that would break serializability. It keeps concurrency high but requires the application to retry aborted transactions.

**Q: What's a lost update and how do you prevent it?**
A: Two transactions read a value, both modify it, and one overwrites the other. Prevent with an atomic conditional update (`SET x = x - 1 WHERE x > 0`), optimistic concurrency (version/`WHERE updated_at=`), pessimistic locking (`SELECT ... FOR UPDATE`), or Serializable isolation.

**Q: What's write skew and which level prevents it?**
A: Two transactions read overlapping data and each writes based on what they saw; each is individually fine but together they violate an invariant (e.g., both removing the last on-call doctor). Snapshot Isolation/Repeatable Read allow it; only Serializable prevents it.
↳ *Why doesn't Snapshot Isolation catch it?* Each transaction reads a valid snapshot and they write *different* rows, so there's no direct write-write conflict to detect.

**Q: Optimistic vs pessimistic concurrency control?**
A: Pessimistic locks data up front and makes others wait (good under high contention, risks deadlocks/blocking). Optimistic assumes conflicts are rare, runs freely, and checks/aborts at commit (good under low contention, needs retry logic). MVCC enables optimistic reads.

## Verify

```sql
-- See and set the level (Lab 03 reproduces anomalies across two sessions)
SHOW transaction_isolation;                 -- Postgres default: read committed

-- Session A
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT balance FROM accounts WHERE id='A';  -- e.g. 500
-- (Session B updates and commits balance=400 here)
SELECT balance FROM accounts WHERE id='A';  -- still 500 (repeatable)
COMMIT;

-- Prevent lost update with a row lock
BEGIN;
SELECT available FROM seats WHERE id=1 FOR UPDATE;
UPDATE seats SET available = available - 1 WHERE id=1;
COMMIT;
```

## Further Reading

- [PostgreSQL: Transaction Isolation](https://www.postgresql.org/docs/current/transaction-iso.html)
- *Designing Data-Intensive Applications*, Ch. 7 (Weak Isolation Levels, Serializability)
- ["A Critique of ANSI SQL Isolation Levels" (Berenson et al.)](https://www.microsoft.com/en-us/research/publication/a-critique-of-ansi-sql-isolation-levels/)
- [Jepsen: Consistency models](https://jepsen.io/consistency)
