# Combien de tentatives de connexion échouées passent avant le blocage ?
# La limite de l'app est de 10 tentatives par IP sur 3 minutes.
#   - compteur en mémoire de chaque Pod : avec 3 Pods derrière le Service, jusqu'à ~30 tentatives passent
#   - compteur partagé dans Redis       : exactement 10, quel que soit le nombre de Pods
# Usage : .\scripts\test-rate-limit.ps1 [-Url http://localhost:3000] [-Attempts 35]
# (attendre 3 minutes entre deux exécutions : la fenêtre du limiteur)
param([string]$Url = "http://localhost:3000", [int]$Attempts = 35)

$allowed = 0
$blocked = 0
for ($i = 1; $i -le $Attempts; $i++) {
    # Nouvelle session ET nouvelle connexion TCP à chaque fois (-DisableKeepAlive) : Kubernetes répartit
    # par connexion, une connexion réutilisée tomberait toujours sur le même Pod
    $page = Invoke-WebRequest "$Url/account/sign_in" -UseBasicParsing -DisableKeepAlive -SessionVariable session
    $token = [regex]::Match($page.Content, 'name="csrf-token" content="([^"]+)"').Groups[1].Value
    $form = @{ authenticity_token = $token; 'customer[email]' = 'nobody@example.com'; 'customer[password]' = 'wrong-password' }
    try {
        Invoke-WebRequest "$Url/account/sign_in" -Method Post -Body $form -WebSession $session `
            -UseBasicParsing -DisableKeepAlive -MaximumRedirection 0 -ErrorAction Stop | Out-Null
        $status = 200
    } catch {
        $status = [int]$_.Exception.Response.StatusCode
    }
    # 422 = mot de passe refusé (tentative comptée) ; 302/303 = redirection du limiteur (bloqué)
    if ($status -eq 422) { $allowed++; $mark = '.' } else { $blocked++; $mark = 'X' }
    Write-Host -NoNewline $mark
}
Write-Host ""
Write-Host "Tentatives traitées : $allowed   bloquées par le limiteur : $blocked   (limite attendue : 10)"
