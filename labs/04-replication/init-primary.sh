#!/bin/bash
# Runs once on first init of the primary. Creates a replication role the replica uses.
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'replicate';
EOSQL

# Allow the replica container to connect for replication (trusted docker network).
cat >> "$PGDATA/pg_hba.conf" <<-EOF
host    replication     replicator      all                     scram-sha-256
host    all             replicator      all                     scram-sha-256
EOF
