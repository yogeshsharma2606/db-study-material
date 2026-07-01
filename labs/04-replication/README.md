# Lab 04 — Replication (Primary + Read Replica)

Set up a PostgreSQL **primary** streaming to a **read replica**, write on the primary, read it on the replica, and observe replication lag and read-only enforcement.

> This lab uses its **own** docker-compose (separate from Lab 00) on ports 5433 (primary) and 5434 (replica).

## Objectives

- Stand up streaming replication with `pg_basebackup`
- Confirm writes propagate primary -> replica
- See the replica reject writes (read-only standby)
- Measure replication lag

## Steps

### 1. Start the cluster

```bash
cd labs/04-replication
docker compose up -d
```

The replica clones the primary on first boot (watch `docker compose logs -f replica` for "Cloning primary..."). Give it ~15-20s.

### 2. Confirm replication is connected (on the primary)

```bash
docker exec -it db-study-primary psql -U study -d studydb -c \
"SELECT client_addr, state, sync_state FROM pg_stat_replication;"
```

You should see one `streaming` row for the replica.

### 3. Confirm each node's role

```bash
# Primary -> false ; Replica -> true
docker exec -it db-study-primary psql -U study -d studydb -c "SELECT pg_is_in_recovery();"
docker exec -it db-study-replica psql -U study -d studydb -c "SELECT pg_is_in_recovery();"
```

### 4. Write on primary, read on replica

```bash
docker exec -it db-study-primary psql -U study -d studydb -c \
"CREATE TABLE IF NOT EXISTS t(id serial primary key, v text); INSERT INTO t(v) VALUES ('hello');"

# Read it back on the replica (propagates in milliseconds)
docker exec -it db-study-replica psql -U study -d studydb -c "SELECT * FROM t;"
```

### 5. The replica is read-only

```bash
docker exec -it db-study-replica psql -U study -d studydb -c "INSERT INTO t(v) VALUES ('nope');"
# ERROR: cannot execute INSERT in a read-only transaction
```

This is why **writes always go to the primary**; replicas scale reads only.

### 6. Observe replication lag

```bash
# On the primary: bytes the replica is behind
docker exec -it db-study-primary psql -U study -d studydb -c \
"SELECT client_addr, sent_lsn, replay_lsn, (sent_lsn - replay_lsn) AS lag_bytes FROM pg_stat_replication;"

# On the replica: lag in time
docker exec -it db-study-replica psql -U study -d studydb -c \
"SELECT now() - pg_last_xact_replay_timestamp() AS replica_lag;"
```

To make lag visible, generate load on the primary and re-check:

```bash
docker exec -it db-study-primary psql -U study -d studydb -c \
"INSERT INTO t(v) SELECT 'row ' || g FROM generate_series(1,500000) g;"
```

## What to take away

Streaming replication ships the primary's WAL to a hot standby. The standby is read-only and may lag slightly — so reading your own writes from a replica can return stale data (route read-after-write to the primary). Replication scales reads and provides failover, not write throughput.

## Cleanup

```bash
docker compose down -v
```

## Related Modules

- [Module 10 — Replication](../../modules/10-replication.md)
- [Module 6 — Transactions & ACID](../../modules/06-transactions-acid.md) (WAL)
