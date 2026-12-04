# Installation d'un poste Blue Smart Robotics (Windows 10 ou 11).
#
#   Dans PowerShell :  irm https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.ps1 | iex
#
# Même rôle que installer.sh sur Mac : outils (git, Python, gh) par winget, connexion à GitHub, clonage des
# dépôts accessibles dans %USERPROFILE%\dev\Blue-Smart-Robotics, environnements des outils, commande « bsr ».
# Relançable sans risque : il complète et met à jour, il n'efface rien.

$ErrorActionPreference = "Continue"
$Org  = if ($env:BSR_ORG)  { $env:BSR_ORG }  else { "Blue-Smart-Robotics" }
$Root = if ($env:BSR_ROOT) { $env:BSR_ROOT } else { Join-Path $env:USERPROFILE "dev\Blue-Smart-Robotics" }
$KitUrl = "https://raw.githubusercontent.com/$Org/.github/main/poste"

function Titre($t)  { Write-Host "`n== $t" -ForegroundColor White }
function Info($t)   { Write-Host "   $t" }
function Alerte($t) { Write-Host "   ! $t" -ForegroundColor Yellow }
function Stop-Installation($t) { Write-Host "`nArrêt : $t" -ForegroundColor Red; exit 1 }
function Rafraichir-Path {
  $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}
function Installer($id, $nom) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Stop-Installation "$nom manque et winget est absent : installer « App Installer » depuis le Microsoft Store, puis relancer."
  }
  Info "$nom manque : installation…"
  winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
  Rafraichir-Path
}

# ----------------------------------------------------------------------------- 1. outils
Titre "1/5 Outils du poste"
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Installer "Git.Git" "git" }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Stop-Installation "git non installé." }
Info ("git : " + (git --version))

function Python-Valide($exe) {
  try { & $exe -c "import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)" 2>$null; return ($LASTEXITCODE -eq 0) } catch { return $false }
}
$Python = $null
foreach ($c in @("py -3.12", "py -3.11", "py -3.10", "python")) {
  $parts = $c.Split(" ")
  if (Get-Command $parts[0] -ErrorAction SilentlyContinue) {
    $exe = (& $parts[0] @($parts[1..9] | Where-Object { $_ }) -c "import sys; print(sys.executable)" 2>$null)
    if ($exe -and (Test-Path $exe) -and (Python-Valide $exe)) { $Python = $exe; break }
  }
}
if (-not $Python) {
  Installer "Python.Python.3.12" "Python 3.12"
  $exe = (& py -3.12 -c "import sys; print(sys.executable)" 2>$null)
  if ($exe -and (Test-Path $exe)) { $Python = $exe }
}
if (-not $Python) { Stop-Installation "Python 3.10 ou plus récent introuvable. L'installer depuis python.org, puis relancer." }
Info ("Python : " + (& $Python --version) + " ($Python)")

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Installer "GitHub.cli" "l'outil GitHub (gh)" }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Stop-Installation "gh non installé : https://cli.github.com" }
Info ("gh : " + ((gh --version) | Select-Object -First 1))

# ----------------------------------------------------------------------------- 2. connexion GitHub
Titre "2/5 Connexion à GitHub"
gh auth status 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  Info "Une page GitHub va s'ouvrir : se connecter avec son compte, puis saisir le code affiché ici."
  gh auth login --hostname github.com --git-protocol https --web
  if ($LASTEXITCODE -ne 0) { Stop-Installation "connexion à GitHub non faite." }
}
gh auth setup-git 2>$null | Out-Null
$Compte = gh api user --jq .login 2>$null
if (-not $Compte) { Stop-Installation "le compte GitHub ne répond pas (gh auth status)." }
Info "connecté en tant que $Compte"
if (-not (git config --global user.name)) {
  $nom = gh api user --jq '.name // empty' 2>$null
  if (-not $nom) { $nom = Read-Host "   Votre nom, tel qu'il apparaîtra dans l'historique" }
  if ($nom) { git config --global user.name "$nom" }
}
if (-not (git config --global user.email)) {
  $id = gh api user --jq .id 2>$null
  if ($id) { git config --global user.email "$id+$Compte@users.noreply.github.com" }
}
git config --global pull.rebase true
git config --global init.defaultBranch main
git config --global core.autocrlf input
Info ("signature des envois : " + (git config --global user.name) + " <" + (git config --global user.email) + ">")

# ----------------------------------------------------------------------------- 3. dépôts
Titre "3/5 Dépôts de $Org"
New-Item -ItemType Directory -Force -Path $Root | Out-Null
$Depots = gh repo list $Org --limit 300 --no-archived --json name --jq '.[].name' 2>$null | Sort-Object
if (-not $Depots) { Stop-Installation "aucun dépôt visible pour $Compte dans $Org : demander à un propriétaire de l'ajouter à une équipe." }
$clones = 0; $maj = 0; $laisses = @()
foreach ($d in $Depots) {
  $cible = Join-Path $Root $d
  if (Test-Path (Join-Path $cible ".git")) {
    if (git -C $cible status --porcelain) { $laisses += "$d (modifications non publiées)" }
    else { git -C $cible pull --ff-only -q 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) { $maj++ } else { $laisses += "$d (mise à jour impossible sans fusion)" } }
  } elseif (Test-Path $cible) {
    $laisses += "$d (un dossier du même nom existe déjà et n'est pas un dépôt git)"
  } else {
    gh repo clone "$Org/$d" $cible -- -q 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $clones++; Info "cloné : $d" } else { $laisses += "$d (clonage impossible)" }
  }
}
Info "$clones dépôt(s) cloné(s), $maj déjà présent(s) remis à jour, dans $Root"
foreach ($m in $laisses) { Alerte "laissé tel quel : $m" }

# ----------------------------------------------------------------------------- 4. environnements
Titre "4/5 Environnements des outils"
foreach ($dir in Get-ChildItem -Directory $Root) {
  $cible = $dir.FullName; $d = $dir.Name
  if (-not (Test-Path (Join-Path $cible ".git"))) { continue }
  $exclude = Join-Path $cible ".git\info\exclude"
  foreach ($motif in @(".venv/", "*.egg-info/", "__pycache__/", "node_modules/", ".pytest_cache/")) {
    if (-not ((Test-Path $exclude) -and (Select-String -Path $exclude -SimpleMatch -Pattern $motif -Quiet))) { Add-Content -Path $exclude -Value $motif }
  }
  $pyproject = Join-Path $cible "pyproject.toml"; $req = Join-Path $cible "requirements.txt"
  if ((Test-Path $pyproject) -or (Test-Path $req)) {
    $venvPy = Join-Path $cible ".venv\Scripts\python.exe"
    if (-not (Test-Path $venvPy)) { & $Python -m venv (Join-Path $cible ".venv") 2>$null | Out-Null }
    if (-not (Test-Path $venvPy)) { Alerte "$d : environnement Python non créé"; continue }
    & $venvPy -m pip install -q --upgrade pip 2>$null | Out-Null
    Push-Location $cible
    if (Test-Path $pyproject) {
      & $venvPy -m pip install -q -e ".[dev]" 2>$null | Out-Null
      if ($LASTEXITCODE -ne 0) { & $venvPy -m pip install -q -e . 2>$null | Out-Null }
    } else { & $venvPy -m pip install -q -r requirements.txt 2>$null | Out-Null }
    if ($LASTEXITCODE -eq 0) { Info "$d : prêt (Python)" } else { Alerte "$d : dépendances Python non installées (voir son LISEZMOI)" }
    Pop-Location
  } elseif (Test-Path (Join-Path $cible "package.json")) {
    if (Get-Command npm -ErrorAction SilentlyContinue) {
      Push-Location $cible; npm install --silent 2>$null | Out-Null; Pop-Location; Info "$d : prêt (Node)"
    } else { Alerte "$d : demande Node.js (https://nodejs.org), non installé sur ce poste" }
  }
}

# ----------------------------------------------------------------------------- 5. commande bsr
Titre "5/5 Commande bsr"
$Bin = Join-Path $Root "bin"
New-Item -ItemType Directory -Force -Path $Bin | Out-Null
$source = Join-Path $Root ".github\poste\bsr.ps1"
if (Test-Path $source) { Copy-Item $source (Join-Path $Bin "bsr.ps1") -Force }
else { Invoke-WebRequest "$KitUrl/bsr.ps1" -OutFile (Join-Path $Bin "bsr.ps1") -UseBasicParsing }
Set-Content -Path (Join-Path $Bin "bsr.cmd") -Encoding ASCII -Value "@powershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0bsr.ps1`" %*"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$Bin*") { [Environment]::SetEnvironmentVariable("Path", "$userPath;$Bin", "User") }
Info "installée dans $Bin (active dans tout nouveau terminal)"

Titre "Poste prêt"
Write-Host @"
   Les dépôts sont dans $Root.

   Dans un nouveau terminal :
     bsr etat                          ce qui est modifié, en avance ou en retard, dépôt par dépôt
     bsr maj                           récupère les dernières versions de tous les dépôts
     bsr publier <dépôt> "phrase"      envoie ses modifications sur GitHub (la phrase entre dans la feuille de route)
"@
