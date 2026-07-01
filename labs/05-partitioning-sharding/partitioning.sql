-- Lab 05 - Declarative range partitioning in Postgres + partition pruning.

DROP TABLE IF EXISTS events CASCADE;
CREATE TABLE events (
  id         BIGSERIAL,
  created_at DATE NOT NULL,
  payload    TEXT,
  PRIMARY KEY (id, created_at)        -- partition key must be in the PK
) PARTITION BY RANGE (created_at);

-- One partition per month
CREATE TABLE events_2026_01 PARTITION OF events
  FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');
CREATE TABLE events_2026_02 PARTITION OF events
  FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');
CREATE TABLE events_2026_03 PARTITION OF events
  FOR VALUES FROM ('2026-03-01') TO ('2026-04-01');

-- Insert spread across months; Postgres routes each row to the right partition
INSERT INTO events (created_at, payload)
SELECT '2026-01-01'::date + (random() * 89)::int, 'p'
FROM generate_series(1, 300000);

ANALYZE events;

-- See the data physically split across partitions
SELECT tableoid::regclass AS partition, count(*)
FROM events GROUP BY 1 ORDER BY 1;

-- PARTITION PRUNING: a query on one month touches only ONE partition.
EXPLAIN (ANALYZE, COSTS OFF)
SELECT count(*) FROM events WHERE created_at = '2026-01-15';
-- Plan should scan only events_2026_01, not the others.

-- A query without the partition key must scan ALL partitions (no pruning).
EXPLAIN (COSTS OFF)
SELECT count(*) FROM events WHERE payload = 'p';

-- Detaching / dropping old data is instant at the partition level (no big DELETE):
ALTER TABLE events DETACH PARTITION events_2026_01;
DROP TABLE events_2026_01;
SELECT tableoid::regclass AS partition, count(*) FROM events GROUP BY 1 ORDER BY 1;
