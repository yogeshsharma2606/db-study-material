# Lab 01 — Schema Design & Normalization

See the three anomalies appear in an unnormalized table, then eliminate them by normalizing to 3NF.

## Objectives

- Reproduce update, insertion, and deletion anomalies
- Normalize into `customers`, `orders`, `order_items`
- Watch foreign keys enforce referential integrity

## Steps

### 1. Copy the script into the container and run it

```bash
docker cp anomalies.sql db-study-postgres:/tmp/anomalies.sql
docker exec -it db-study-postgres psql -U study -d studydb -f /tmp/anomalies.sql
```

Or open `psql` and paste the file section by section to watch each step:

```bash
docker exec -it db-study-postgres psql -U study -d studydb
```

### 2. Observe the update anomaly

After Part 1, this query returns Ann in **two cities** — because her city was duplicated across order rows and one update missed a row:

```sql
SELECT DISTINCT customer_email, customer_city FROM bad_orders;
```

### 3. Reason about insertion & deletion anomalies

- **Insertion:** you can't add a customer who has no orders (every row needs order/product columns).
- **Deletion:** deleting a customer's only orders erases the fact the customer exists.

### 4. Verify the normalized design fixes them

After Part 2:

```sql
UPDATE customers SET city = 'Mumbai' WHERE email = 'ann@example.com';
SELECT email, city FROM customers;     -- exactly one row, one truth
```

```sql
-- A new customer with no orders is now trivial:
INSERT INTO customers (email, city) VALUES ('carol@example.com', 'Goa');

-- Referential integrity blocks orphan orders:
INSERT INTO orders (customer_id) VALUES (999);   -- ERROR: FK violation (expected)
```

## What to take away

Each fact lives in exactly one place. The city is an attribute of the *customer*, so it belongs in `customers` — not copied onto every order. That single change removes all three anomalies.

## Cleanup

```sql
DROP TABLE IF EXISTS order_items, orders, customers, bad_orders;
```

## Related Modules

- [Module 2 — Relational Model & Schema Design](../../modules/02-relational-model.md)
- [Module 3 — Normalization vs Denormalization](../../modules/03-normalization.md)
