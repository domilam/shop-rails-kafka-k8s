-- Schéma de la base répliquée shop_replica (pg-target), créé à l'avance plutôt que laissé
-- à l'évolution automatique du sink JDBC : celle-ci ne sait pas ajouter une colonne NOT NULL
-- sans défaut (ex. updated_at) à une table existante, et la tâche sink échoue.
--
-- Règles de la réplique :
--   * colonnes métier uniquement : les secrets (mot de passe, MFA, jetons) sont exclus côté Debezium
--   * colonnes NULLables, clé primaire seule : pas de FK / UNIQUE / CHECK (ordre non garanti entre tables)
--   * idempotent : exécuté à l'initialisation du volume, et rejouable à la main après une migration
--       docker compose exec -T pg-target psql -U postgres -d shop_replica -f - < sql/target-schema.sql

CREATE TABLE IF NOT EXISTS customers (
    id          INTEGER PRIMARY KEY,
    first_name  TEXT,
    last_name   TEXT,
    email       TEXT,
    created_at  TIMESTAMPTZ
);
ALTER TABLE customers
    ADD COLUMN IF NOT EXISTS reset_password_sent_at  TIMESTAMP,
    ADD COLUMN IF NOT EXISTS confirmed_at            TIMESTAMP,
    ADD COLUMN IF NOT EXISTS confirmation_sent_at    TIMESTAMP,
    ADD COLUMN IF NOT EXISTS unconfirmed_email       TEXT,
    ADD COLUMN IF NOT EXISTS failed_attempts         INTEGER,
    ADD COLUMN IF NOT EXISTS locked_at               TIMESTAMP,
    ADD COLUMN IF NOT EXISTS otp_required_for_login  BOOLEAN,
    ADD COLUMN IF NOT EXISTS admin                   BOOLEAN,
    ADD COLUMN IF NOT EXISTS updated_at              TIMESTAMP;

CREATE TABLE IF NOT EXISTS orders (
    id           INTEGER PRIMARY KEY,
    customer_id  INTEGER,
    amount       NUMERIC(10,2),
    status       TEXT,
    created_at   TIMESTAMPTZ
);
ALTER TABLE orders
    ADD COLUMN IF NOT EXISTS subtotal    NUMERIC(10,2),
    ADD COLUMN IF NOT EXISTS tax_amount  NUMERIC(10,2),
    ADD COLUMN IF NOT EXISTS updated_at  TIMESTAMP;

CREATE TABLE IF NOT EXISTS products (
    id              BIGINT PRIMARY KEY,
    sku             TEXT,
    name            TEXT,
    description     TEXT,
    stock_quantity  INTEGER,
    unit_price      NUMERIC(10,2),
    tax_rate        NUMERIC(5,2),
    active          BOOLEAN,
    created_at      TIMESTAMP,
    updated_at      TIMESTAMP
);

CREATE TABLE IF NOT EXISTS order_items (
    id             BIGINT PRIMARY KEY,
    order_id       INTEGER,
    product_id     BIGINT,
    quantity       INTEGER,
    unit_price     NUMERIC(10,2),
    tax_rate       NUMERIC(5,2),
    line_subtotal  NUMERIC(10,2),
    line_tax       NUMERIC(10,2),
    line_total     NUMERIC(10,2),
    created_at     TIMESTAMP,
    updated_at     TIMESTAMP
);
