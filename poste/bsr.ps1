# Commande du poste Blue Smart Robotics (Windows). Même usage que sur Mac :
#   bsr etat | bsr maj | bsr publier [dépôt] "phrase" | bsr aide

$Org  = if ($env:BSR_ORG)  { $env:BSR_ORG }  else { "Blue-Smart-Robotics" }
$Root = if ($env:BSR_ROOT) { $env:BSR_ROOT } else { Join-Path $env:USERPROFILE "dev\Blue-Smart-Robotics" }
$KitUrl = "https://raw.githubusercontent.com/$Org/.github/main/poste"
$SecretsNoms = '(^|/)(\.env(\..*)?|.*\.pem|.*\.key|.*\.p12|.*\.pfx|id_rsa.*|id_ed25519.*|credentials.*\.json|.*secret.*\.(json|ya?ml|txt))$'
$SecretsContenu = 'AIza[0-9A-Za-z_-]{35}|sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----'

function Etat {
  "{0,-26} {1,-18} {2}" -f "DÉPÔT", "BRANCHE", "ÉTAT"
  foreach ($dir in Get-ChildItem -Directory $Root) {
    $c = $dir.FullName
    if (-not (Test-Path (Join-Path $c ".git"))) { continue }
    git -C $c fetch -q 2>$null | Out-Null
    $branche = git -C $c branch --show-current
    $modifs = @(git -C $c status --porcelain).Count
    $avance = git -C $c rev-list --count '@{u}..HEAD' 2>$null; if (-not $avance) { $avance = 0 }
    $retard = git -C $c rev-list --count 'HEAD..@{u}' 2>$null; if (-not $retard) { $retard = 0 }
    $l = @()
    if ($modifs -gt 0) { $l += "$modifs fichier(s) modifié(s)" }
    if ([int]$avance -gt 0) { $l += "$avance envoi(s) à publier" }
    if ([int]$retard -gt 0) { $l += "$retard nouveauté(s) à récupérer (bsr maj)" }
    if (-not $l) { $l = @("à jour") }
    "{0,-26} {1,-18} {2}" -f $dir.Name, $branche, ($l -join " · ")
  }
}

function Maj {
  $gh = Join-Path $Root ".github"
  if (Test-Path (Join-Path $gh ".git")) { git -C $gh pull --ff-only -q 2>$null | Out-Null }
  $inst = Join-Path $gh "poste\installer.ps1"
  if (Test-Path $inst) { & powershell -NoProfile -ExecutionPolicy Bypass -File $inst }
  else { Invoke-RestMethod "$KitUrl/installer.ps1" | Invoke-Expression }
}

function Publier($a) {
  $depot = $null; $phrase = $null
  if ($a.Count -ge 2) { $depot = $a[0]; $phrase = $a[1] } elseif ($a.Count -eq 1) { $phrase = $a[0] }
  if ($depot) { $c = Join-Path $Root $depot } else { $c = git rev-parse --show-toplevel 2>$null; $depot = Split-Path $c -Leaf }
  if (-not $c -or -not (Test-Path (Join-Path $c ".git"))) { Write-Host "Dépôt introuvable : $depot" -ForegroundColor Red; exit 1 }
  if (-not $phrase) { $phrase = Read-Host "Phrase courte décrivant la modification (elle entre dans la feuille de route)" }
  if ($phrase.Length -lt 5) { Write-Host "Il faut une phrase d'au moins quelques mots." -ForegroundColor Red; exit 1 }
  if ($phrase.Length -gt 72) { Write-Host "Phrase trop longue ($($phrase.Length) caractères) : 72 au plus, elle s'affiche dans la feuille de route." -ForegroundColor Red; exit 1 }
  Push-Location $c
  try {
    $branche = git branch --show-current
    git add -A
    $fichiers = @(git diff --cached --name-only)
    if ($fichiers.Count -gt 0) {
      $suspects = $fichiers | Where-Object { $_ -match $SecretsNoms }
      if (-not $suspects) {
        $ajouts = (git diff --cached -U0) | Where-Object { $_ -like "+*" }
        if ($ajouts -match $SecretsContenu) { $suspects = @("contenu ressemblant à une clé d'accès") }
      }
      if ($suspects) {
        git reset -q
        Write-Host "Envoi refusé : secret probable dans les modifications de $depot :" -ForegroundColor Red
        $suspects | ForEach-Object { "  $_" }
        "Retirer le fichier ou la clé (et révoquer la clé si elle a déjà circulé), puis recommencer."
        exit 1
      }
      "$depot ($branche) : $($fichiers.Count) fichier(s)"
      $fichiers | Select-Object -First 15 | ForEach-Object { "  $_" }
      git commit -q -m $phrase
    } elseif ((git rev-list --count '@{u}..HEAD' 2>$null) -eq "0") { "$depot : rien à publier."; exit 0 }
    git pull --rebase -q 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
      git rebase --abort 2>$null | Out-Null
      Write-Host "Quelqu'un a modifié les mêmes lignes sur GitHub : il faut fusionner à la main. Rien n'est perdu." -ForegroundColor Red
      exit 1
    }
    $sortie = git push -q -u origin $branche 2>&1
    if ($LASTEXITCODE -eq 0) { "Publié sur GitHub : $Org/$depot, branche $branche." }
    elseif ($sortie -match 'protected|GH006|review') {
      Write-Host "La branche $branche est protégée : la modification part sur une branche à part, à faire relire." -ForegroundColor Yellow
      $type = "feat"; $p = $phrase.ToLower()
      if ($p -match '^(corrig|correction|répar|repar|fix)') { $type = "fix" }
      elseif ($p -match '^(doc|lisezmoi|readme|rédig|explique)') { $type = "doc" }
      elseif ($p -match '^(ci |intégration continue|workflow)') { $type = "ci" }
      elseif ($p -match '^(schéma|schema|carte|pcb|kicad|routage)') { $type = "hw" }
      $sujet = (-join ($phrase.Normalize([Text.NormalizationForm]::FormD).ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })).Replace("œ", "oe").ToLower()
      $sujet = ($sujet -replace '[^a-z0-9]+', '-').Trim('-'); if ($sujet.Length -gt 40) { $sujet = $sujet.Substring(0, 40).Trim('-') }
      if (-not $sujet) { $sujet = "modification" }
      $nouvelle = "$type/$sujet"
      git switch -q -c $nouvelle; git branch -q -f $branche "origin/$branche"; git push -q -u origin $nouvelle
      gh pr create --fill --base $branche --head $nouvelle | Out-Null
      "Demande de relecture ouverte : " + (gh pr view --json url --jq .url)
    } else { Write-Host "Envoi refusé par GitHub :" -ForegroundColor Red; $sortie }
  } finally { Pop-Location }
}

switch ($args[0]) {
  { $_ -in "etat", "état", "status" } { Etat }
  { $_ -in "maj", "update" } { Maj }
  { $_ -in "publier", "publish" } { Publier @($args | Select-Object -Skip 1) }
  default { "bsr etat | bsr maj | bsr publier [dépôt] `"phrase`"" }
}
