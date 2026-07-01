# Lab 03 — Transactions & Isolation Levels

Reproduce read anomalies and a lost update using **two concurrent psql sessions**, then fix them.

## Objectives

- See a non-repeatable read at Read Committed and its absence at Repeatable Read
- See a phantom read
- Reproduce a lost update (the "last seat" oversell) and prevent it

## Setup

```bash
docker cp setup.sql db-study-postgres:/tmp/setup.sql
docker exec -it db-study-postgres psql -U study -d studydb -f /tmp/setup.sql
```

Open **two terminals**, each a separate session:

```bash
# Terminal 1 (Session A)
docker exec -it db-study-postgres psql -U study -d studydb

# Terminal 2 (Session B)
docker exec -it db-study-postgres psql -U study -d studydb
```

Run the steps **interleaved in the order shown** (A1, B1, A2, ...).

---

## Exercise 1 — Non-repeatable read (Read Committed, the default)

**A1**
```sql
BEGIN;  -- default Read Committed
SELECT balance FROM accounts WHERE id = 'A';   -- 500
```

**B1**
```sql
UPDATE accounts SET balance = 400 WHERE id = 'A';   -- autocommits
```

**A2**
```sql
SELECT balance FROM accounts WHERE id = 'A';   -- 400  <-- changed within the same txn!
COMMIT;
```

The same query returned different values inside one transaction: a **non-repeatable read**.

---

## Exercise 2 — Repeatable Read prevents it

Reset: `UPDATE accounts SET balance = 500 WHERE id='A';`

**A1**
```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT balance FROM accounts WHERE id = 'A';   -- 500
```

**B1**
```sql
UPDATE accounts SET balance = 400 WHERE id = 'A';
```

**A2**
```sql
SELECT balance FROM accounts WHERE id = 'A';   -- still 500 (stable snapshot)
COMMIT;
SELECT balance FROM accounts WHERE id = 'A';   -- now 400 (after commit)
```

The transaction saw a **consistent snapshot** — no non-repeatable read.

---

## Exercise 3 — Phantom read

**A1**
```sql
BEGIN;  -- Read Committed
SELECT count(*) FROM accounts WHERE balance >= 400;   -- e.g. 2
```

**B1**
```sql
INSERT INTO accounts VALUES ('C', 900);   -- a new matching row
```

**A2**
```sql
SELECT count(*) FROM accounts WHERE balance >= 400;   -- 3  <-- a phantom appeared
COMMIT;
```

---

## Exercise 4 — Lost update (oversell the last seat) and the fix

### 4a. The bug (Read Committed)

**A1**
```sql
BEGIN;
SELECT available FROM seats WHERE id = 1;   -- 1
```

**B1**
```sql
BEGIN;
SELECT available FROM seats WHERE id = 1;   -- 1 (both saw a seat!)
```

**A2**
```sql
UPDATE seats SET available = available - 1 WHERE id = 1;
COMMIT;
```

**B2**
```sql
UPDATE seats SET available = available - 1 WHERE id = 1;   -- waits, then sets to -1
COMMIT;
SELECT available FROM seats WHERE id = 1;   -- -1  <-- OVERSOLD
```

### 4b. Fix with an atomic conditional update

Reset: `UPDATE seats SET available = 1 WHERE id = 1;`

Both sessions run:
```sql
UPDATE seats SET available = available - 1
 WHERE id = 1 AND available > 0;
-- Check the row count: exactly ONE session updates 1 row; the other updates 0 (rejected).
```

### 4c. Fix with a pessimistic lock

Reset again. 
**A1**
```sql
BEGIN;
SELECT available FROM seats WHERE id = 1 FOR UPDATE;   -- locks the row
```
**B1**
```sql
BEGIN;
SELECT available FROM seats WHERE id = 1 FOR UPDATE;   -- BLOCKS until A commits
```
**A2**
```sql
UPDATE seats SET available = available - 1 WHERE id = 1;
COMMIT;     -- now B unblocks and sees available = 0, so it won't oversell
```

## What to take away

Isolation level controls which anomalies are possible. Read Committed allows non-repeatable and phantom reads and lost updates; Repeatable Read/Serializable tighten this. For specific hotspots, an **atomic conditional update** or `SELECT ... FOR UPDATE` is often cheaper than globally raising isolation.

## Cleanup

```sql
DROP TABLE IF EXISTS accounts, seats;
```

## Related Modules

- [Module 6 — Transactions & ACID](../../modules/06-transactions-acid.md)
- [Module 7 — Isolation Levels & Concurrency Control](../../modules/07-isolation-levels.md)
