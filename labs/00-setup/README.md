# Lab 00 — Setup: PostgreSQL + MongoDB

Bring up the two database engines used throughout the labs.

## Objectives

- Start PostgreSQL and MongoDB locally with Docker
- Connect to each with its shell
- Confirm versions and basic operations

## Steps

### 1. Start both databases

```bash
cd labs/00-setup
docker compose up -d
```

Wait until both are healthy:

```bash
docker compose ps
```

### 2. Connect to PostgreSQL

```bash
docker exec -it db-study-postgres psql -U study -d studydb
```

```sql
SELECT version();
\dt          -- (no tables yet)
\q
```

Connection string for GUI tools: `postgresql://study:study@localhost:5432/studydb`

### 3. Connect to MongoDB

```bash
docker exec -it db-study-mongo mongosh
```

```javascript
db.version()
db.products.insertOne({ name: "pen", tags: ["office"] })
db.products.find()
exit
```

Connection string: `mongodb://localhost:27017`

### 4. Quick one-liners (no interactive shell)

```bash
docker exec -it db-study-postgres psql -U study -d studydb -c "SELECT now();"
docker exec -it db-study-mongo mongosh --quiet --eval "db.version()"
```

## Cleanup

```bash
docker compose down        # stop, keep data
docker compose down -v     # stop and DELETE data volumes
```

## Related Modules

- [Module 1 — Data Models & The Database Landscape](../../modules/01-data-models.md)
- [Module 12 — Choosing SQL vs NoSQL](../../modules/12-sql-vs-nosql.md)
