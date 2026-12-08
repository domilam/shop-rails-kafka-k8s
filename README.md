# shop-rails-kafka-k8s

[![CI](https://github.com/domilam/shop-rails-kafka-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/domilam/shop-rails-kafka-k8s/actions/workflows/ci.yml)

A small but complete e-commerce application used as a hands-on lab:
**Ruby on Rails 8 + React/TypeScript**, **PostgreSQL**, **change data capture to Kafka with Debezium**,
and a **Kubernetes** deployment with replicas, health probes and zero-downtime rolling updates.

The goal is not the shop itself but the engineering around it: data consistency, security,
replication, failure modes, and the trade-offs behind each decision.

```
                        ┌──────────────── Kafka Connect ─────────────────┐
 Rails app ──writes──▶  pg-source ──WAL──▶ Debezium source ──▶ Kafka ──▶ Debezium JDBC sink ──▶ pg-target
 (shop + admin)        (database "shop")   (secrets stripped)  topics         (upserts, deletes)    (read replica)
                            │
                            └─ outbox_events ─WAL─▶ Debezium pg-outbox + EventRouter ─▶ shop.order.events ─▶ order-notifier
                               (same transaction                                       (key = order id)    (idempotent consumer,
                                as the order)                                                                order e-mails)
```
## What it demonstrates

**Application (Rails 8.1, React 19, TypeScript)**
- Sign-up with email confirmation, **mandatory TOTP multi-factor authentication** (QR code enrolment,
  10 hashed single-use backup codes), two-step login: the session only opens after the second factor.
- Hardening: TOTP secret encrypted at rest (Active Record Encryption), TOTP replay protection,
  account lockout after 5 failed passwords *or* codes, per-IP rate limiting, identical error message
  for unknown e-mail and wrong password, password reset does not sign in (cannot bypass MFA).
- Orders: stock checked and reserved **in one transaction with row locks taken in a fixed order**
  (no overselling, no deadlocks), all-or-nothing, prices and VAT rates frozen on each order line,
  money computed in `BigDecimal` server-side and integer cents client-side, VAT rounded per line.
- Login rate limiting shared by all replicas through Redis (fails open if Redis is down).
- Storefront as React components on a JSON API (same origin, session cookie + CSRF token);
  back office (products, orders, customers) in server-rendered Rails views.

**Data pipeline (PostgreSQL, Kafka, Debezium)**
- Logical replication (`pgoutput`) with a dedicated least-privilege replication role and an explicit publication.
- **Secrets never leave the source database**: password hashes, TOTP secrets, backup codes and tokens are
  removed by the source connector (`column.exclude.list`) *before* Kafka — verified in the topics and the replica.
- Replica schema created up front (`sql/target-schema.sql`): the sink's automatic schema evolution cannot add a
  `NOT NULL` column without default to an existing table and fails the task.
- **Isolated replication test** (`scripts/test-replication.ps1`): it creates temporary databases from the same SQL
  scripts, registers temporary connectors (own slot and topics), checks snapshot + INSERT/UPDATE/DELETE, then removes
  everything. The `shop` database and its connectors are never touched (`-Keep` keeps the environment for inspection).
- Resilience experiments: stop the sink or the target, keep writing, restart — Kafka retains the events and the
  replica catches up; monitor the WAL retained by the replication slot.

**Transactional outbox (domain events)**
- `OrderPlaced`, `OrderStatusChanged` and `OrderCancelled` are written to an `outbox_events` table **in the same
  transaction** as the change they describe: no dual write to the database and Kafka, so no lost event and no event
  for a rolled-back order.
- A dedicated Debezium connector (own slot and publication) reads the table from the WAL; the **EventRouter** SMT
  routes each row to `shop.<aggregate>.events`, keyed by order id (per-order ordering), event id and type in headers.
- Events carry the state consumers need (customer, lines, totals), so consumers never query the shop database.
- `order-notifier` consumes the topic and sends order e-mails. Kafka delivers *at least once*: the consumer claims
  each event id in `processed_events` in the same transaction as its work and commits offsets afterwards, so a
  redelivered event is ignored and a failed one is retried.

**Observability: correlation id and structured logs**
- Every HTTP request gets a **correlation id** (the `X-Request-Id`, taken from the client or generated, and returned in the
  response). It is stored with each outbox event, carried as the Kafka header `correlationId`, restored by the consumer,
  and added to the order e-mail (`X-Correlation-Id`): one id follows an order across every service.
- **JSON logs** (`LOG_FORMAT=json`): one line per log, with `service`, `level` and `correlation_id`; one line per HTTP
  request (lograge) with status, duration, DB time and customer id. Filtering on one id in a tool like Datadog shows the
  whole journey of an order.

**Kubernetes**
- Production image (multi-stage, non-root, assets compiled at build time).
- Stateless web tier: Deployment with 3 replicas, startup/readiness/liveness probes on `/up`,
  `maxUnavailable: 0` rolling updates and rollback; migrations run once per release as a Job;
  PostgreSQL as a StatefulSet with a persistent volume; configuration in ConfigMaps, secrets generated at deploy time.

**Tests and CI**
- 35 tests (171 assertions): order placement and stock, sign-up/confirmation, MFA enrolment and login, replay,
  backup codes, lockout, rate limiting (shared across instances, fail-open), admin access, API, outbox atomicity, consumer idempotency and retry, correlation id propagation, JSON log format.
- An end-to-end smoke test against the running app (sign-up → e-mail → MFA → order through the API).
- GitHub Actions: TypeScript type check, test suite against PostgreSQL, production image build.

## Problems found along the way

These were real issues met while building the lab, kept here because the analysis matters more than the fix.

| Symptom | Root cause | Decision |
|---|---|---|
| Fresh database: seed customers gone, admin got id 1, publication empty | Since Rails 7.1, `db:migrate` on a database without `schema_migrations` **loads `schema.rb` first**, whose `create_table … force: :cascade` drops the existing CDC tables | `db:migrate` overridden to always run migrations and never load the schema (`app/lib/tasks/safe_migrate.rake`) |
| JDBC sink task `FAILED` after a migration | Automatic schema evolution cannot add a `NOT NULL` column without default (`updated_at`) | Pre-create the replica schema; replay it after migrations that add columns |
| Replica empty at start-up | Sink subscribed with a topic regex before the topics existed; the consumer rechecks metadata every 5 min by default | `consumer.override.metadata.max.age.ms=5000` |
| Inserts from psql / BI tools failing | New `updated_at NOT NULL` column on tables also written outside Rails | Database-side `DEFAULT CURRENT_TIMESTAMP` |
| The same outbox event reached Kafka twice (same id) | Kafka was starved of memory; the connector's producer retried a send that had in fact succeeded — at-least-once delivery in practice | The idempotent consumer logged `processed` then `duplicate`: one e-mail |
| Order e-mails stopped; consumer process still `Up` | While Kafka was starved, the consumer's group session expired and it never rejoined: group empty, lag growing, no crash | Watchdog in `bin/order-notifier`: no partition for 120 s → exit, Docker restarts it. Reproduced by pausing Kafka 75 s |
| Outbox events not published for minutes | Under memory pressure (Kubernetes + full stack in 4 GB) the KRaft controller timed out and topic auto-creation stalled | Run the Compose stack and the Kubernetes demo one at a time |
| With 3 web replicas, 30 failed logins got through instead of 10 | The limiter counted in each Pod's memory | Counters in Redis, shared by all Pods: measured 10 (`scripts/test-rate-limit.ps1`) |
| The same test first showed exactly 10 even without Redis | The client reused one TCP connection; Kubernetes balances per connection, so every request hit the same Pod | Test opens a new connection per attempt |

## Run it locally

Requirements: Docker Desktop (WSL2 backend on Windows), about 4 GB of RAM for the Compose stack.

```powershell
Copy-Item .env.example .env      # then fill the three keys:  openssl rand -hex 32
docker compose up -d
```

| Service | URL |
|---|---|
| Shop (React storefront) | http://localhost:3000 |
| Back office | http://localhost:3000/admin — `admin@shop.local` / `ChangeMe-Admin-2026`, MFA set up at first sign-in |
| E-mails (Mailpit catches everything, nothing is sent out) | http://localhost:8025 |
| Kafka UI (topics, messages, connectors) | http://localhost:8080 |
| Kafka Connect REST API | http://localhost:8083 |
| Order events consumer logs | `docker compose logs -f order-notifier` |
| Follow one order across services | `docker compose logs web order-notifier \| Select-String <correlation_id>` |
| Source / replica PostgreSQL | `localhost:5433` (`shop`) / `localhost:5434` (`shop_replica`), `postgres` / `postgres` |

```powershell
.\scripts\test-replication.ps1                                     # end-to-end replication check (temporary databases)
docker compose exec -e RAILS_ENV=test web bin/rails test           # test suite
docker compose exec web bundle exec ruby script/smoke_test.rb      # full user journey against the running app
```

### Kubernetes (Docker Desktop)

Enable Kubernetes in Docker Desktop, stop the Compose stack to free memory (`docker compose stop`), then:

```powershell
docker build -t shop-web:1.0 .\app
powershell -ExecutionPolicy Bypass -File .\k8s\deploy.ps1          # namespace, secrets, Postgres, Redis, Mailpit, migrations, web ×3
kubectl get pods -n shop -w
```

Experiments: delete a web Pod (self-healing), kill the main process (liveness restart), scale, roll out a new
image tag with `deploy.ps1 -Tag 1.1` and roll back, deploy a non-existent tag (old Pods keep serving).

## Known limitations and next steps

- **PostgreSQL is a single point of failure** in the Kubernetes setup (one instance). Next: CloudNativePG
  (primary + replicas, automatic failover) or a managed database. The Debezium replica is an *analytical*
  copy (asynchronous, without credentials) — not a failover target.
- Behind the local load balancer every client has the node's IP, so the per-IP limit is effectively global.
  In production: trust the load balancer's `X-Forwarded-For` (trusted proxies) to rate-limit real client IPs.
- Redis is a single instance; if it is down the limiter fails open (logged) and per-account lockout still applies.
- Outbox events are not consumed on Kubernetes (no Kafka there); `bin/rails outbox:purge` removes old rows.
- The order e-mail is not transactional: a crash between sending and committing can send it twice (never zero).
- Streaming the CDC topics to a warehouse (e.g. Snowflake Kafka connector).
- Demo credentials (`postgres`, `debezium`, admin seed) are intentionally simple and local-only.

## Repository layout

```
app/                 Rails application (models, controllers, React front end in app/frontend, tests)
connectors/          Debezium connectors: replication source, JDBC sink, outbox (EventRouter)
sql/                 Source init script (tables, replication role, publication) and replica schema
k8s/                 Kubernetes manifests and deploy script
docker/rails-dev/    Development image (Ruby + Node)
scripts/             Replication test script
docker-compose.yml   Local stack: PostgreSQL ×2, Kafka (KRaft), Kafka Connect, Kafka UI, Redis, Mailpit, Rails, order-notifier
```

Code comments are written in French.
