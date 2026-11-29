# Réplication PostgreSQL → PostgreSQL avec Kafka + Debezium + Kafka Connect

```
 ┌───────────┐  WAL (pgoutput)  ┌──────────────────────── Kafka Connect ───────────────────────┐            ┌───────────┐
 │ pg-source │ ───────────────▶ │ Debezium PostgresConnector ──▶ Kafka ──▶ Debezium JDBC Sink  │ ─────────▶ │ pg-target │
 │  :5433    │  slot logique    │      (source)          topics src.public.*      (sink)      │  UPSERT /  │  :5434    │
 └───────────┘                  └──────────────────────────────────────────────────────────────┘  DELETE    └───────────┘
```

| Service        | Rôle                                               | Accès hôte                 |
|----------------|----------------------------------------------------|----------------------------|
| `pg-source`    | PostgreSQL 16, `wal_level=logical`, base `shop`    | `localhost:5433`           |
| `pg-target`    | PostgreSQL 16, base `shop_replica` (vide au départ)| `localhost:5434`           |
| `kafka`        | Kafka 3.9 en mode KRaft (sans ZooKeeper)           | `localhost:9092`           |
| `connect`      | Kafka Connect + plugins Debezium 3.0 (source + JDBC sink) | `http://localhost:8083` |
| `connect-init` | Job one-shot qui enregistre les 2 connecteurs      | –                          |
| `kafka-ui`     | Visualiser topics, messages, connecteurs           | `http://localhost:8080`    |
| `web`          | Boutique Rails 8 + React (écrit dans `shop`)       | `http://localhost:3000`    |
| `mailpit`      | SMTP de test : capture les emails de l'app         | `http://localhost:8025`    |

Identifiants : `postgres` / `postgres` (et `debezium` / `debezium` pour l'utilisateur de réplication sur la source).

## Prérequis

- Docker Desktop (backend WSL2) avec ~4 Go de RAM alloués.

## Démarrage

```powershell
cd pg-cdc-debezium
docker compose up -d
docker compose logs -f connect-init     # doit afficher "Connecteurs enregistrés"
.\scripts\test-replication.ps1          # test INSERT/UPDATE/DELETE de bout en bout
```

## Ce qui se passe

1. **Init source** (`sql/source-init.sql`) : tables `customers` / `orders`, données de départ, rôle `debezium`
   (droits `REPLICATION` + `SELECT` seulement) et publication `dbz_publication`.
2. **Connecteur source** (`connectors/pg-source.json`) : crée le slot `debezium_shop`, fait un **snapshot initial**,
   puis lit le WAL en continu. Un topic par table : `src.public.customers`, `src.public.orders`.
3. **Connecteur sink** (`connectors/pg-sink.json`) : consomme `src.public.*`, renomme le topic en nom de table
   (SMT `RegexRouter`), **crée les tables** dans la cible (`schema.evolution=basic`) et applique
   les changements en `upsert` ; les `DELETE` sont répliqués (`delete.enabled`).

## Expériences à faire

```powershell
# Écrire sur la source
docker compose exec pg-source psql -U postgres -d shop -c "INSERT INTO customers(first_name,last_name,email) VALUES ('Dan','Petit','dan@example.com')"

# Lire sur la cible
docker compose exec pg-target psql -U postgres -d shop_replica -c "SELECT * FROM customers"

# Voir les événements Debezium bruts (before / after / op / source)
docker compose exec kafka /opt/kafka/bin/kafka-console-consumer.sh --bootstrap-server localhost:9092 --topic src.public.customers --from-beginning

# État des connecteurs
Invoke-RestMethod http://localhost:8083/connectors?expand=status | ConvertTo-Json -Depth 6
```

- **Résilience du sink** : `docker compose stop pg-target`, écrire sur la source, `docker compose start pg-target`,
  puis relancer la tâche si elle est FAILED (`Invoke-RestMethod -Method Post "http://localhost:8083/connectors/pg-sink/tasks/0/restart"`).
  Kafka a conservé les événements, la cible rattrape son retard.
- **Résilience de la source** : `docker compose stop connect`, écrire sur la source, observer le slot retenir le WAL
  (requête à la fin du script de test), puis `docker compose start connect` : reprise sans perte depuis l'offset.
- **Évolution de schéma** : `ALTER TABLE customers ADD COLUMN phone TEXT;` puis un INSERT avec `phone` :
  la colonne est ajoutée automatiquement sur la cible.

## Limites à connaître (et à mentionner dans un retour d'expérience)

- **Ce qui n'est pas répliqué** : DDL (sauf ajout de colonnes via le sink), clés étrangères, index secondaires,
  contraintes `UNIQUE`, valeurs `DEFAULT`, séquences, `TRUNCATE` (non géré par défaut). La cible est une copie des
  *données*, pas du schéma : en vrai, on pré-crée le schéma cible (migrations) et on garde `schema.evolution=none`.
- **Ordre** : garanti par clé primaire (une clé → une partition), pas entre tables. Une contrainte FK côté cible
  pourrait donc échouer : c'est pour ça qu'on ne la recrée pas.
- **Slot de réplication** : si Connect est arrêté longtemps, le slot empêche le recyclage du WAL et le disque de
  la source grossit. Surveiller `pg_replication_slots` et, en PG ≥ 13, borner avec `max_slot_wal_keep_size`.
  `heartbeat.interval.ms` fait avancer le slot même quand les tables suivies sont calmes.
- **Sémantique** : at-least-once ; les rejeux sont absorbés par l'`upsert` idempotent sur la clé primaire.
- **Sécurité** : mots de passe en clair dans les JSON, démo uniquement (en prod : `FileConfigProvider` / secrets).

## Application boutique (`app/`, conteneur `web`)

Rails 8.1 + Devise. Boutique en composants React/TypeScript (Vite), back-office en vues Rails.
L'app écrit dans la base `shop` de pg-source : tout ce qu'elle fait est répliqué vers `shop_replica`.

| Page | URL |
|---|---|
| Boutique (catalogue + panier, React) | http://localhost:3000 |
| Mes commandes (React) | http://localhost:3000/orders |
| Créer un compte / se connecter | http://localhost:3000/account/sign_up · `/account/sign_in` |
| Sécurité (codes de secours) | http://localhost:3000/account/mfa |
| Back-office (produits, commandes, clients) | http://localhost:3000/admin |
| Emails reçus (confirmation, mot de passe oublié) | http://localhost:8025 |

Compte admin créé par les seeds : `admin@shop.local` / `ChangeMe-Admin-2026` (MFA à configurer au premier login).

**Parcours** : inscription → email de confirmation (Mailpit) → 1er login → enrôlement MFA obligatoire
(QR code pour Google Authenticator / Authy… + 10 codes de secours) → ensuite chaque login = mot de passe **puis** code à 6 chiffres.

**Sécurité** : MFA TOTP obligatoire, secret TOTP chiffré en base (Active Record Encryption, clés dans `.env`),
codes de secours hachés (bcrypt) et à usage unique, anti-rejeu d'un code TOTP, verrouillage 15 min après 5 échecs
(mot de passe ou code), limitation de débit par IP, messages d'erreur identiques compte inconnu / mauvais mot de passe,
la réinitialisation du mot de passe n'ouvre pas de session (pas de contournement du MFA).

**Commandes** : stock, prix unitaire HT et TVA (%) par produit. À la commande, le stock est vérifié et décrémenté
dans une transaction avec verrous (pas de survente), les prix et taux sont figés sur chaque ligne (`order_items`),
TVA arrondie au centime par ligne. Pas de paiement : la commande est créée au statut `NEW`.
L'admin change le statut ; l'annulation remet le stock.

**Modèle de données** : les tables existantes sont réutilisées. `customers` = comptes (colonnes Devise/MFA ajoutées),
`orders` (+ `subtotal`, `tax_amount` ; `amount` = TTC). Nouvelles tables `products` et `order_items`, ajoutées à la
publication `dbz_publication` par migration.

**Réplication sans secrets** : `column.exclude.list` du connecteur source retire `encrypted_password`, `otp_secret`,
`otp_backup_codes`, les jetons (`reset_password_token`, `confirmation_token`, `unlock_token`) et `consumed_timestep`
*avant* Kafka : ils ne sont ni dans les topics, ni dans `shop_replica`. Le schéma de la réplique est pré-créé par
`sql/target-schema.sql` (l'évolution automatique du sink échoue sur une colonne `NOT NULL` sans défaut).
Après une migration qui ajoute des colonnes, rejouer ce fichier (voir son en-tête) avant d'écrire des données.

```powershell
docker compose logs -f web                                         # logs Rails
docker compose exec -e RAILS_ENV=test web bin/rails test           # tests (base shop_test)
docker compose exec web bundle exec ruby script/smoke_test.rb      # parcours complet contre l'app qui tourne
docker compose exec web bin/rails console                          # console Rails
```

> ⚠️ Ne jamais lancer `db:prepare`, `db:schema:load` ou `db:reset` sur la base de dev `shop` : ils recréent
> (DROP) `customers` / `orders`, suivies par Debezium. Le conteneur ne lance que `db:migrate` et `db:seed`.

## Nettoyage

```powershell
docker compose down -v    # supprime conteneurs + volumes (données, topics, offsets)
```
