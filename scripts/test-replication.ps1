# Test de bout en bout de la réplication CDC, dans un environnement TEMPORAIRE et isolé :
#   - bases cdc_test (pg-source) et cdc_test_replica (pg-target), créées depuis sql/source-init.sql et sql/target-schema.sql
#   - deux connecteurs temporaires (slot, topics et noms propres à l'exécution), basés sur connectors/*.json
#   - snapshot initial, puis INSERT / UPDATE / DELETE, et comparaison source / cible
#   - nettoyage systématique à la fin : connecteurs, slot, topics et bases supprimés
# La base "shop" et ses connecteurs ne sont jamais touchés.
#
# Usage (depuis le dossier pg-cdc-debezium) :
#   .\scripts\test-replication.ps1          # test complet puis nettoyage
#   .\scripts\test-replication.ps1 -Keep    # garde l'environnement de test pour l'inspecter
param([switch]$Keep)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$OutputEncoding = [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
foreach ($n in 'DOCKER_HOST', 'DOCKER_CERT_PATH', 'DOCKER_TLS_VERIFY', 'DOCKER_MACHINE_NAME') { Remove-Item "env:$n" -ErrorAction SilentlyContinue }

$Connect   = 'http://localhost:8083'
$SourceDb  = 'cdc_test'
$TargetDb  = 'cdc_test_replica'
$Run       = Get-Date -Format 'yyyyMMddHHmmss'
$Prefix    = "cdctest$Run"                 # préfixe des topics de cette exécution
$Slot      = "dbz_test_$Run"               # slot de réplication de cette exécution
$SourceConnector = "test-source-$Run"
$SinkConnector   = "test-sink-$Run"

# ------------------------------------------------------------------ outils
function Invoke-Native([scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'      # les outils écrivent des infos sur stderr
    $out = & $Command 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Échec : $Command`n$($out | Out-String)" }
    return $out
}
function Invoke-Psql([string]$Container, [string]$Database, [string]$Sql) {
    Invoke-Native { docker compose exec -T $Container psql -U postgres -d $Database -v ON_ERROR_STOP=1 -At -c $Sql }
}
function Invoke-Target([string]$Sql) {
    # La table peut ne pas encore exister côté cible : erreur attendue, pas d'arrêt
    $ErrorActionPreference = 'Continue'
    $out = docker compose exec -T pg-target psql -U postgres -d $TargetDb -At -c $Sql 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($out | Out-String).Trim()
}
function Wait-Until([scriptblock]$Condition, [string]$Label, [int]$TimeoutSec = 120) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if (& $Condition) { Write-Host "  [OK] $Label" -ForegroundColor Green; return }
        Start-Sleep -Seconds 2
    }
    throw "Timeout ($TimeoutSec s) : $Label"
}
function Get-ConnectorConfig([string]$File) {
    $config = @{}
    (Get-Content $File -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $config[$_.Name] = $_.Value }
    return $config
}
function Register-Connector([string]$Name, [hashtable]$Config) {
    Invoke-RestMethod -Method Put -Uri "$Connect/connectors/$Name/config" -ContentType 'application/json' `
        -Body ($Config | ConvertTo-Json -Depth 5) | Out-Null
}
function Test-ConnectorRunning([string]$Name) {
    try {
        $st = Invoke-RestMethod "$Connect/connectors/$Name/status"
        return $st.connector.state -eq 'RUNNING' -and $st.tasks.Count -gt 0 -and
               ($st.tasks | Where-Object { $_.state -ne 'RUNNING' }).Count -eq 0
    } catch { return $false }
}

# Empreinte des colonnes métier de chaque table (nombre de lignes + md5)
$checks = @{
    customers = "SELECT count(*) || ':' || coalesce(md5(string_agg(id || '|' || first_name || '|' || last_name || '|' || email, ',' ORDER BY id)), '') FROM customers"
    orders    = "SELECT count(*) || ':' || coalesce(md5(string_agg(id || '|' || customer_id || '|' || amount::numeric(10,2) || '|' || status, ',' ORDER BY id)), '') FROM orders"
}
function Test-InSync {
    foreach ($table in $checks.Keys) {
        $source = (Invoke-Psql pg-source $SourceDb $checks[$table] | Out-String).Trim()
        if ($source -ne (Invoke-Target $checks[$table])) { return $false }
    }
    return $true
}

# ------------------------------------------------------------------ nettoyage
function Remove-TestEnvironment {
    Write-Host "`nNettoyage de l'environnement de test" -ForegroundColor Cyan
    $ErrorActionPreference = 'Continue'
    # Connecteurs de test (de cette exécution et d'éventuelles exécutions interrompues)
    $names = @()
    try { $names = @(Invoke-RestMethod "$Connect/connectors") | ForEach-Object { $_ } | Where-Object { $_ -like 'test-source-*' -or $_ -like 'test-sink-*' } } catch { }
    foreach ($name in $names) {
        try { Invoke-RestMethod -Method Put "$Connect/connectors/$name/stop" | Out-Null } catch { }
        Start-Sleep -Seconds 2
        try { Invoke-RestMethod -Method Delete "$Connect/connectors/$name/offsets" | Out-Null } catch { }
        try { Invoke-RestMethod -Method Delete "$Connect/connectors/$name" | Out-Null; Write-Host "  connecteur $name supprimé" } catch { }
    }
    # Slots de test : attendre qu'ils soient libérés, puis les supprimer (sinon la base ne peut pas être supprimée)
    $deadline = (Get-Date).AddSeconds(30)
    do {
        $active = docker compose exec -T pg-source psql -U postgres -At -c "SELECT count(*) FROM pg_replication_slots WHERE slot_name LIKE 'dbz_test_%' AND active" 2>$null
        if ("$active".Trim() -eq '0') { break }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    docker compose exec -T pg-source psql -U postgres -At -c "SELECT pg_drop_replication_slot(slot_name) FROM pg_replication_slots WHERE slot_name LIKE 'dbz_test_%' AND NOT active" 2>$null | Out-Null
    docker compose exec -T pg-source psql -U postgres -c "DROP DATABASE IF EXISTS $SourceDb WITH (FORCE)" 2>$null | Out-Null
    docker compose exec -T pg-target psql -U postgres -c "DROP DATABASE IF EXISTS $TargetDb WITH (FORCE)" 2>$null | Out-Null
    # Topics de test (données, heartbeat)
    docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --delete --topic '.*cdctest.*' 2>$null | Out-Null
    Write-Host "  slot, bases $SourceDb / $TargetDb et topics de test supprimés"
}

# ------------------------------------------------------------------ test
$success = $false
try {
    Write-Host "0. Kafka Connect joignable ?" -ForegroundColor Cyan
    Invoke-RestMethod $Connect | Out-Null
    Remove-TestEnvironment   # restes d'une exécution interrompue

    Write-Host "`n1. Bases de test" -ForegroundColor Cyan
    Invoke-Psql pg-source postgres "CREATE DATABASE $SourceDb" | Out-Null
    # Même script que la base shop : tables, données de départ, droits du rôle debezium, publication
    Invoke-Native { docker compose exec -T pg-source psql -U postgres -d $SourceDb -v ON_ERROR_STOP=1 -q -f /docker-entrypoint-initdb.d/01-init.sql } | Out-Null
    Invoke-Psql pg-target postgres "CREATE DATABASE $TargetDb" | Out-Null
    Invoke-Native { docker compose exec -T pg-target psql -U postgres -d $TargetDb -v ON_ERROR_STOP=1 -q -f /docker-entrypoint-initdb.d/01-schema.sql } | Out-Null
    Write-Host "  [OK] $SourceDb (pg-source) et $TargetDb (pg-target) créées" -ForegroundColor Green

    Write-Host "`n2. Connecteurs temporaires" -ForegroundColor Cyan
    $source = Get-ConnectorConfig 'connectors/pg-source.json'
    $source['database.dbname']    = $SourceDb
    $source['topic.prefix']       = $Prefix
    $source['slot.name']          = $Slot
    $source['table.include.list'] = 'public.customers,public.orders'
    Register-Connector $SourceConnector $source

    $sink = Get-ConnectorConfig 'connectors/pg-sink.json'
    $sink['topics.regex']                = "$Prefix\.public\..*"
    $sink['connection.url']              = "jdbc:postgresql://pg-target:5432/$TargetDb"
    $sink['transforms.route.regex']      = "$Prefix\.public\.(.*)"
    Register-Connector $SinkConnector $sink

    Wait-Until { Test-ConnectorRunning $SourceConnector } "$SourceConnector RUNNING"
    Wait-Until { Test-ConnectorRunning $SinkConnector } "$SinkConnector RUNNING"

    Write-Host "`n3. Snapshot initial répliqué ?" -ForegroundColor Cyan
    Wait-Until { Test-InSync } "source et cible identiques après snapshot" 180

    Write-Host "`n4. INSERT / UPDATE / DELETE sur la source de test" -ForegroundColor Cyan
    Invoke-Psql pg-source $SourceDb "INSERT INTO customers (first_name, last_name, email) VALUES ('Test', 'CDC', 'test@example.com')" | Out-Null
    Invoke-Psql pg-source $SourceDb "INSERT INTO orders (customer_id, amount, status) SELECT id, 42.42, 'NEW' FROM customers WHERE email = 'test@example.com'" | Out-Null
    Invoke-Psql pg-source $SourceDb "UPDATE orders SET status = 'SHIPPED' WHERE id = (SELECT min(id) FROM orders WHERE status <> 'SHIPPED')" | Out-Null
    Invoke-Psql pg-source $SourceDb "UPDATE customers SET last_name = 'Martin-Updated' WHERE id = 1" | Out-Null
    Invoke-Psql pg-source $SourceDb "DELETE FROM orders WHERE id = (SELECT max(id) FROM orders WHERE customer_id = 2)" | Out-Null

    Write-Host "`n5. Changements répliqués ?" -ForegroundColor Cyan
    $t0 = Get-Date
    Wait-Until { Test-InSync } "source et cible identiques après modifications"
    Write-Host ("  Latence observée : ~{0:N1} s" -f ((Get-Date) - $t0).TotalSeconds)

    Write-Host "`nÉtat de la cible ($TargetDb) :" -ForegroundColor Cyan
    docker compose exec -T pg-target psql -U postgres -d $TargetDb -c "SELECT id, first_name, last_name, email FROM customers ORDER BY id" -c "SELECT id, customer_id, amount, status FROM orders ORDER BY id"
    $success = $true
}
finally {
    if ($Keep) {
        Write-Host "`n-Keep : environnement conservé (bases $SourceDb / $TargetDb, connecteurs $SourceConnector / $SinkConnector)." -ForegroundColor Yellow
        Write-Host "Pour nettoyer : relancer le script (il supprime d'abord les restes), ou -Keep:`$false." -ForegroundColor Yellow
    } else {
        Remove-TestEnvironment
    }
}

if ($success) { Write-Host "`nTEST RÉUSSI (la base shop n'a pas été modifiée)" -ForegroundColor Green }
