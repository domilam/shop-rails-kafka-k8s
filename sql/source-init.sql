-- Exécuté une seule fois à la création du volume pg-source (base "shop").

-- ------------------------------------------------------------------ Schéma métier
CREATE TABLE customers (
    id          SERIAL PRIMARY KEY,
    first_name  TEXT        NOT NULL,
    last_name   TEXT        NOT NULL,
    email       TEXT        NOT NULL UNIQUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE orders (
    id           SERIAL PRIMARY KEY,
    customer_id  INT           NOT NULL REFERENCES customers(id),
    amount       NUMERIC(10,2) NOT NULL,
    status       TEXT          NOT NULL DEFAULT 'NEW',
    created_at   TIMESTAMPTZ   NOT NULL DEFAULT now()
);

-- Image "before" complète dans les événements UPDATE/DELETE (utile pour l'audit / debug)
ALTER TABLE customers REPLICA IDENTITY FULL;
ALTER TABLE orders    REPLICA IDENTITY FULL;

-- ------------------------------------------------------------------ Données initiales (capturées par le snapshot Debezium)
INSERT INTO customers (first_name, last_name, email) VALUES
    ('Alice',  'Martin',  'alice.martin@example.com'),
    ('Bruno',  'Durand',  'bruno.durand@example.com'),
    ('Chloé',  'Bernard', 'chloe.bernard@example.com');

INSERT INTO orders (customer_id, amount, status) VALUES
    (1,  49.90, 'PAID'),
    (1, 120.00, 'NEW'),
    (2,  15.50, 'SHIPPED'),
    (3, 300.00, 'PAID');

-- ------------------------------------------------------------------ Utilisateur dédié à Debezium (moindre privilège)
-- Rôle commun à tout le serveur : créé une seule fois (le script est aussi rejoué sur la base de test cdc_test)
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'debezium') THEN
        CREATE ROLE debezium WITH LOGIN REPLICATION PASSWORD 'debezium';
    END IF;
END
$$;
GRANT USAGE  ON SCHEMA public TO debezium;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO debezium;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO debezium;

-- Publication créée ici (par le propriétaire des tables) : Debezium n'a pas besoin de droits DDL
CREATE PUBLICATION dbz_publication FOR TABLE customers, orders;
