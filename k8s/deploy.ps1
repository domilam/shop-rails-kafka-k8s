# Déploie la boutique sur le Kubernetes de Docker Desktop.
# Usage (depuis le dossier pg-cdc-debezium) :
#   docker build -t shop-web:1.0 .\app        # construire l'image d'abord
#   .\k8s\deploy.ps1                          # ou  .\k8s\deploy.ps1 -Tag 1.1  pour une nouvelle version
param([string]$Tag = "1.0")

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$OutputEncoding = [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
foreach ($n in 'DOCKER_HOST', 'DOCKER_CERT_PATH', 'DOCKER_TLS_VERIFY', 'DOCKER_MACHINE_NAME') { Remove-Item "env:$n" -ErrorAction SilentlyContinue }

function Invoke-Kubectl {
    $ErrorActionPreference = 'Continue'   # kubectl écrit des infos sur stderr : ne pas les prendre pour des erreurs
    & kubectl @args
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($args -join ' ') a échoué (code $LASTEXITCODE)" }
}
function New-RandomHex([int]$Bytes) {
    $buffer = New-Object byte[] $Bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buffer)
    -join ($buffer | ForEach-Object { $_.ToString('x2') })
}
function Test-K8sObject([string]$Kind, [string]$Name) {
    $ErrorActionPreference = 'Continue'
    $found = & kubectl get $Kind $Name -n shop --ignore-not-found -o name 2>$null
    return [bool]$found
}
# Remplace le tag de l'image dans un manifeste avant de l'appliquer
function Set-ManifestImage([string]$File) {
    (Get-Content $File -Raw -Encoding UTF8) -replace 'image: shop-web:[\w.-]+', "image: shop-web:$Tag" | kubectl apply -f -
    if ($LASTEXITCODE -ne 0) { throw "kubectl apply $File a échoué" }
}

Write-Host "==> Cluster : docker-desktop, image shop-web:$Tag" -ForegroundColor Cyan
Invoke-Kubectl config use-context docker-desktop | Out-Null
$ErrorActionPreference = 'Continue'; docker image inspect "shop-web:$Tag" *> $null; $ErrorActionPreference = 'Stop'
if ($LASTEXITCODE -ne 0) { throw "Image shop-web:$Tag introuvable : docker build -t shop-web:$Tag ..\app" }

Invoke-Kubectl apply -f 00-namespace.yaml

Write-Host "==> Secrets (générés une seule fois, conservés ensuite)" -ForegroundColor Cyan
if (-not (Test-K8sObject secret postgres-secret)) {
    $dbPassword = New-RandomHex 16
    Invoke-Kubectl create secret generic postgres-secret -n shop --from-literal=password=$dbPassword
    # Clés de chiffrement Active Record : celles du .env local
    $envFile = Get-Content ..\.env | Where-Object { $_ -match '^[A-Z_]+=' }
    $literals = $envFile | ForEach-Object { "--from-literal=$_" }
    Invoke-Kubectl create secret generic shop-web-secrets -n shop `
        --from-literal=DATABASE_PASSWORD=$dbPassword `
        --from-literal=SECRET_KEY_BASE=$(New-RandomHex 64) `
        @literals
} else {
    Write-Host "  déjà présents"
}

Write-Host "==> PostgreSQL (script d'init = sql/source-init.sql)" -ForegroundColor Cyan
if (Test-K8sObject configmap postgres-init) { Invoke-Kubectl delete configmap postgres-init -n shop | Out-Null }
Invoke-Kubectl create configmap postgres-init -n shop --from-file=01-init.sql=..\sql\source-init.sql | Out-Null
Invoke-Kubectl apply -f 10-postgres.yaml
Invoke-Kubectl rollout status statefulset/postgres -n shop --timeout=180s

Write-Host "==> Redis, Mailpit et configuration de l'app" -ForegroundColor Cyan
Invoke-Kubectl apply -f 15-redis.yaml -f 20-mailpit.yaml -f 30-web-config.yaml
Invoke-Kubectl rollout status deployment/redis -n shop --timeout=120s

Write-Host "==> Migrations (Job, une seule fois par déploiement)" -ForegroundColor Cyan
Invoke-Kubectl delete job web-migrate -n shop --ignore-not-found | Out-Null
Set-ManifestImage 40-web-migrate-job.yaml
Invoke-Kubectl wait --for=condition=complete job/web-migrate -n shop --timeout=300s
Invoke-Kubectl logs job/web-migrate -n shop --tail=5

Write-Host "==> Application (Deployment, mise à jour progressive)" -ForegroundColor Cyan
Set-ManifestImage 50-web.yaml
Invoke-Kubectl rollout status deployment/web -n shop --timeout=300s

Write-Host "`n==> État" -ForegroundColor Cyan
Invoke-Kubectl get "pods,services" -n shop -o wide
Write-Host "`nBoutique : http://localhost:3000   Emails : http://localhost:8025" -ForegroundColor Green
