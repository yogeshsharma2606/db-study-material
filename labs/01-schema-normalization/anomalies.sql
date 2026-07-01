-- Lab 01 - Demonstrating anomalies in an unnormalized table, then fixing them.
-- Run inside psql:  \i /labs/01-schema-normalization/anomalies.sql
-- or paste section by section.

-- =========================================================
-- PART 1: The unnormalized table (one big flat table)
-- =========================================================
DROP TABLE IF EXISTS bad_orders;
CREATE TABLE bad_orders (
  order_id        INT,
  customer_email  TEXT,
  customer_city   TEXT,   -- a fact about the CUSTOMER, stored per ORDER row
  product         TEXT,
  qty             INT
);

INSERT INTO bad_orders VALUES
  (1, 'ann@example.com', 'Pune',   'Pen', 2),
  (1, 'ann@example.com', 'Pune',   'Pad', 1),   -- same order, city duplicated
  (2, 'ann@example.com', 'Pune',   'Ink', 5);   -- another order, city duplicated again

-- UPDATE ANOMALY: Ann moves to Mumbai. If we forget a row, data is inconsistent.
UPDATE bad_orders SET customer_city = 'Mumbai'
 WHERE customer_email = 'ann@example.com' AND order_id = 1;   -- oops, missed order 2

SELECT DISTINCT customer_email, customer_city FROM bad_orders;  -- Ann is in TWO cities!

-- INSERTION ANOMALY: we cannot record a brand-new customer with no orders yet,
-- because a row requires order/product columns (they'd be NULL/meaningless).

-- DELETION ANOMALY: deleting Ann's only orders erases the fact she exists at all.
-- DELETE FROM bad_orders WHERE customer_email = 'ann@example.com';  -- customer gone

-- =========================================================
-- PART 2: Normalized (3NF) - each fact in exactly one place
-- =========================================================
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
  id    SERIAL PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  city  TEXT
);

CREATE TABLE orders (
  id          SERIAL PRIMARY KEY,
  customer_id INT NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
  created_at  TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE order_items (
  order_id   INT NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product    TEXT NOT NULL,
  qty        INT  NOT NULL CHECK (qty > 0),
  PRIMARY KEY (order_id, product)
);

INSERT INTO customers (email, city) VALUES ('ann@example.com', 'Pune');
INSERT INTO orders (customer_id) VALUES (1), (1);
INSERT INTO order_items VALUES (1, 'Pen', 2), (1, 'Pad', 1), (2, 'Ink', 5);

-- Now Ann's city lives in ONE place. One update, no possibility of drift:
UPDATE customers SET city = 'Mumbai' WHERE email = 'ann@example.com';
SELECT email, city FROM customers;            -- exactly one truth

-- A new customer with no orders is trivial now (no insertion anomaly):
INSERT INTO customers (email, city) VALUES ('bob@example.com', 'Delhi');

-- Referential integrity blocks orphans (no order without a real customer):
-- INSERT INTO orders (customer_id) VALUES (999);  -- ERROR: FK violation

SELECT c.email, c.city, o.id AS order_id, i.product, i.qty
FROM customers c
JOIN orders o      ON o.customer_id = c.id
JOIN order_items i ON i.order_id    = o.id
ORDER BY c.email, o.id;
