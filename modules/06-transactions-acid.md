# Module 6 — Transactions & ACID

## TL;DR

A **transaction** groups multiple operations so they succeed or fail as **one atomic unit**. **ACID** is the four guarantees that make this safe: **Atomicity** (all or nothing), **Consistency** (constraints always hold), **Isolation** (concurrent transactions don't corrupt each other — Module 7), and **Durability** (committed data survives crashes). The mechanisms behind them: a **WAL/redo log** for atomicity+durability, constraints for consistency, and **MVCC/locking** for isolation.

## Concept

The textbook example: transfer 100 from account A to account B. That's two writes — debit A, credit B. If the system crashes between them, money vanishes. A transaction makes both happen or neither:

```sql
BEGIN;
  UPDATE accounts SET balance = balance - 100 WHERE id = 'A';
  UPDATE accounts SET balance = balance + 100 WHERE id = 'B';
COMMIT;   -- both durable, or ROLLBACK undoes everything
```

**ACID** spells out the guarantees:

- **A — Atomicity**: the transaction is indivisible. On failure/`ROLLBACK`, every change is undone; the database looks like the transaction never ran.
- **C — Consistency**: a transaction moves the DB from one valid state to another — all constraints, FKs, and triggers hold at commit. (This "C" is about *integrity rules*, distinct from the "consistency" in CAP, which is about replicas agreeing — a classic interview trap.)
- **I — Isolation**: concurrent transactions produce a result as if they ran in some serial order; one transaction's in-progress changes aren't visible to others (configurable via isolation levels — Module 7).
- **D — Durability**: once `COMMIT` returns, the data survives crashes, power loss, restarts.

## How It Really Works (Internals)

### Write-Ahead Logging (WAL) powers Atomicity + Durability

The cardinal rule: **write the change to a sequential log before modifying the actual data pages.**

```mermaid
flowchart LR
    txn["Transaction writes"] --> wal["1. Append change to WAL (sequential, fsync)"]
    wal --> commit["2. COMMIT: WAL record flushed to disk"]
    commit --> ack["3. Client gets COMMIT ack"]
    ack --> pages["4. Data pages updated later (lazily, in background)"]
```

- **Durability**: at `COMMIT`, the WAL record is `fsync`'d to disk. Even if the server crashes before the data pages are written, **recovery replays the WAL** (redo) to reconstruct committed changes. Sequential log writes are far faster than random page writes, so this is also a performance win.
- **Atomicity**: uncommitted changes are rolled back using **undo information** (undo log in InnoDB, or old row versions in Postgres MVCC). On crash, recovery undoes the effects of transactions that hadn't committed.

### Commit and the checkpoint

Data pages in memory (the buffer pool/shared buffers) are flushed to disk lazily. A **checkpoint** periodically flushes dirty pages and records a safe restart point, bounding how much WAL must be replayed after a crash. WAL is also what **replication** ships to followers (Module 10) and what enables **point-in-time recovery**.

### Consistency = constraints + the other three

The "C" is partly the application's job (a transaction must be written to preserve invariants) and partly the database's (it enforces PK/FK/UNIQUE/CHECK and rejects the commit otherwise). Atomicity + Isolation + Durability are what *let* the application keep the invariant true.

### Transaction control statements

- `BEGIN` / `START TRANSACTION` — open.
- `COMMIT` — make all changes durable and visible.
- `ROLLBACK` — discard all changes.
- `SAVEPOINT name` / `ROLLBACK TO name` — partial rollback within a transaction.
- **Autocommit**: by default each statement is its own transaction unless you `BEGIN` explicitly.

## Why / When / Trade-offs

- **Use a transaction whenever** a logical operation spans multiple writes that must be consistent together (transfers, order + inventory decrement, multi-table updates).
- **Durability has a cost**: `fsync` on every commit is slow. Some systems offer relaxed durability (group commit, `synchronous_commit = off`) — faster, but you can lose the last few committed transactions on crash. A deliberate trade-off for non-critical data.
- **Distributed transactions** (across services/shards) need **two-phase commit (2PC)** — a coordinator asks all participants to "prepare," then "commit." 2PC is correct but slow and blocks if the coordinator dies; many distributed systems avoid it in favor of **sagas** (a sequence of local transactions with compensating actions) and eventual consistency (Module 8).
- **Long transactions are dangerous**: they hold locks and old row versions, bloating the database and blocking others. Keep transactions short.

## Worked Scenario

An e-commerce "place order" must: (1) insert an order, (2) insert line items, (3) decrement product stock, (4) charge via an external payment API.

- Steps 1-3 are **one local transaction** — if stock can't be decremented (sold out), the whole thing rolls back; no orphan order.
- Step 4 (external API) **cannot be inside the DB transaction** — you can't roll back a credit-card charge, and holding a DB transaction open across a slow network call is a disaster (locks held for seconds).
- Pattern: commit the order as `pending`, call payment outside the transaction, then a second short transaction marks it `paid` or `failed`. For cross-service consistency you use a **saga** with compensation (refund) if a later step fails.

Lesson: ACID is local to one database; spanning external systems needs sagas/idempotency, not one giant transaction.

## Gotchas & Failure Modes

- **Confusing ACID's "C" with CAP's "C"** — ACID consistency = integrity constraints hold; CAP consistency = all replicas return the same latest value. Different concepts; interviewers love this.
- **Long-running transactions** — hold locks, prevent vacuum/cleanup of old versions, cause bloat and blocking. Commit promptly.
- **Doing external I/O inside a transaction** — network calls inside `BEGIN/COMMIT` hold locks across unpredictable latency.
- **Relying on autocommit when you need atomicity** — without an explicit `BEGIN`, each statement commits separately; a mid-sequence failure leaves partial state.
- **Assuming `ROLLBACK` undoes side effects** — it only undoes database changes, not emails sent or APIs called.
- **Ignoring the WAL/disk** — slow commits are often `fsync`/disk-bound; understand `synchronous_commit` before "tuning."

## Interview Q&A

**Q: What is a transaction and what does ACID stand for?**
A: A transaction is a group of operations executed as one indivisible unit. ACID: Atomicity (all-or-nothing), Consistency (constraints/invariants hold before and after), Isolation (concurrent transactions don't interfere), Durability (committed changes survive crashes).

**Q: How does a database guarantee atomicity and durability?**
A: Via write-ahead logging. Every change is appended to a sequential log and fsync'd before commit returns (durability); on crash, recovery replays the log to redo committed work and uses undo information/old versions to roll back uncommitted work (atomicity). Sequential log writes are also faster than random page writes.

**Q: Difference between ACID consistency and CAP consistency?**
A: ACID's C means a transaction leaves the database satisfying all integrity constraints. CAP's C (linearizability) means every read sees the most recent write across all replicas. ACID is about correctness within one node/transaction; CAP is about agreement across distributed replicas.

**Q: What is WAL and why is it faster than writing data pages directly?**
A: Write-Ahead Log records changes sequentially before the data files are updated. Appending to a sequential log and fsync'ing it is far cheaper than random writes to scattered data pages, and it gives crash recovery, replication, and point-in-time recovery. Data pages are flushed lazily at checkpoints.

**Q: How do you handle a transaction that spans multiple services?**
A: Avoid a distributed XA/2PC transaction if possible — it's slow and blocks on coordinator failure. Prefer a saga: a series of local transactions, each with a compensating action to undo prior steps on failure, accepting eventual consistency. Make steps idempotent.

**Q: Why are long transactions bad?**
A: They hold locks longer (blocking others) and prevent cleanup of old row versions (MVCC bloat in Postgres), degrading the whole system. Keep transactions short and never do slow external I/O inside them.

## Verify

```sql
-- Atomicity: rollback undoes everything
BEGIN;
  UPDATE accounts SET balance = balance - 100 WHERE id = 'A';
  UPDATE accounts SET balance = balance + 100 WHERE id = 'B';
ROLLBACK;          -- balances unchanged

-- Savepoints: partial rollback
BEGIN;
  INSERT INTO t VALUES (1);
  SAVEPOINT s1;
  INSERT INTO t VALUES (2);
  ROLLBACK TO s1;  -- keeps row 1, discards row 2
COMMIT;

-- Inspect durability setting (Postgres)
SHOW synchronous_commit;
```

## Further Reading

- [PostgreSQL: Transactions](https://www.postgresql.org/docs/current/tutorial-transactions.html)
- [PostgreSQL: Write-Ahead Logging](https://www.postgresql.org/docs/current/wal-intro.html)
- *Designing Data-Intensive Applications*, Ch. 7 (Transactions)
- [Saga pattern](https://microservices.io/patterns/data/saga.html)
