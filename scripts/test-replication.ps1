# Test de bout en bout : INSERT / UPDATE / DELETE sur pg-source, vérification sur pg-target.
# Usage (depuis le dossier pg-cdc-debezium) :  .\scripts\test-replication.ps1

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

function Invoke-Source([string]$Sql) {
    docker compose exec -T pg-source psql -U postgres -d shop -v ON_ERROR_STOP=1 -At -c $Sql
    if ($LASTEXITCODE -ne 0) { throw "Erreur SQL source : $Sql" }
}
function Invoke-Target([string]$Sql) {
    # Table absente tant que le sink ne l'a pas créée : erreur psql attendue, ne pas interrompre (PS 5.1)
    $ErrorActionPreference = 'Continue'
    $out =docker compose exec -T pg-target psql -U postgres -d shop_replica -At -c $Sql 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($out | Out-String).Trim()
}
function Wait-Until([scriptblock]$Condition, [string]$Label, [int]$TimeoutSec = 60) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if (& $Condition) { Write-Host "  [OK] $Label" -ForegroundColor Green; return }
        Start-Sleep -Seconds 1
    }
    throw "Timeout ($TimeoutSec s) : $Label"
}

# Requêtes de comparaison (une empreinte md5 par table, colonnes métier)
$checks = @{
    customers = "SELECT count(*) || ':' || coalesce(md5(string_agg(id || '|' || first_name || '|' || last_name || '|' || email, ',' ORDER BY id)), '') FROM customers"
    orders    = "SELECT count(*) || ':' || coalesce(md5(string_agg(id || '|' || customer_id || '|' || amount::numeric(10,2) || '|' || status, ',' ORDER BY id)), '') FROM orders"
}
function Test-InSync {
    foreach ($t in $checks.Keys) {
        $s = (Invoke-Source $checks[$t] | Out-String).Trim()
        $d = Invoke-Target $checks[$t]
        if ($s -ne $d) { return $false }
    }
    return $true
}

Write-Host "1. Connecteurs RUNNING ?" -ForegroundColor Cyan
foreach ($c in 'pg-source', 'pg-sink') {
    Wait-Until {
        try {
            $st = Invoke-RestMethod "http://localhost:8083/connectors/$c/status"
            $st.connector.state -eq 'RUNNING' -and $st.tasks.Count -gt 0 -and ($st.tasks | Where-Object { $_.state -ne 'RUNNING' }).Count -eq 0
        } catch { $false }
    } "$c RUNNING"
}

Write-Host "2. Snapshot initial répliqué ?" -ForegroundColor Cyan
Wait-Until { Test-InSync } "source et cible identiques après snapshot"

Write-Host "3. INSERT / UPDATE / DELETE sur la source" -ForegroundColor Cyan
$stamp = Get-Date -Format 'yyyyMMddHHmmss'
Invoke-Source "INSERT INTO customers (first_name, last_name, email) VALUES ('Test', 'CDC', 'test.$stamp@example.com')" | Out-Null
Invoke-Source "INSERT INTO orders (customer_id, amount, status) SELECT id, 42.42, 'NEW' FROM customers WHERE email = 'test.$stamp@example.com'" | Out-Null
Invoke-Source "UPDATE orders SET status = 'SHIPPED' WHERE id = (SELECT min(id) FROM orders WHERE status <> 'SHIPPED')" | Out-Null
Invoke-Source "UPDATE customers SET last_name = 'Martin-$stamp' WHERE id = 1" | Out-Null
Invoke-Source "DELETE FROM orders WHERE id = (SELECT max(id) FROM orders WHERE customer_id = 2)" | Out-Null

Write-Host "4. Changements répliqués ?" -ForegroundColor Cyan
$t0 = Get-Date
Wait-Until { Test-InSync } "source et cible identiques après modifications"
Write-Host ("  Latence observée : ~{0:N1} s" -f ((Get-Date) - $t0).TotalSeconds)

Write-Host "`nÉtat de la cible :" -ForegroundColor Cyan
docker compose exec -T pg-target psql -U postgres -d shop_replica -c "SELECT * FROM customers ORDER BY id" -c "SELECT * FROM orders ORDER BY id"

Write-Host "Slot de réplication côté source :" -ForegroundColor Cyan
docker compose exec -T pg-source psql -U postgres -d shop -c "SELECT slot_name, plugin, active, pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), confirmed_flush_lsn)) AS retard_wal FROM pg_replication_slots"

Write-Host "`nTEST RÉUSSI" -ForegroundColor Green
