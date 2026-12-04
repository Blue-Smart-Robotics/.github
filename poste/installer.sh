#!/usr/bin/env bash
# Installation d'un poste Blue Smart Robotics (Mac, ou Linux).
#
#   curl -fsSL https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.sh | bash
#
# Le script peut être relancé autant de fois qu'on veut : il complète et met à jour, il n'efface rien.
#   1. vérifie git, Python 3.10 ou plus récent et l'outil GitHub (gh), et installe ce qui manque quand il le peut ;
#   2. connecte le poste au compte GitHub de la personne (fenêtre du navigateur) ;
#   3. clone dans ~/dev/Blue-Smart-Robotics tous les dépôts de l'organisation auxquels ce compte a accès,
#      ou met à jour ceux qui y sont déjà ;
#   4. prépare l'environnement Python de chaque outil qui en a un ;
#   5. installe la commande « bsr » (bsr etat, bsr maj, bsr publier).
#
# Aucun mot de passe ni jeton n'est écrit par ce script : la connexion à GitHub est gardée par gh, dans le
# trousseau du système.

set -uo pipefail

ORG="${BSR_ORG:-Blue-Smart-Robotics}"
ROOT="${BSR_ROOT:-$HOME/dev/Blue-Smart-Robotics}"
KIT_URL="${BSR_KIT_URL:-https://raw.githubusercontent.com/$ORG/.github/main/poste}"
PY_MIN_MINOR=10

titre() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
info()  { printf '   %s\n' "$*"; }
alerte(){ printf '   \033[33m! %s\033[0m\n' "$*"; }
stop()  { printf '\n\033[31mArrêt : %s\033[0m\n' "$*"; exit 1; }

# Lecture au clavier même quand le script arrive par « curl … | bash » (l'entrée standard est alors le script).
demander() {
  local question="$1" reponse=""
  if [ -r /dev/tty ]; then
    printf '   %s ' "$question" > /dev/tty
    IFS= read -r reponse < /dev/tty || true
  fi
  printf '%s' "$reponse"
}

systeme="$(uname -s)"

# ----------------------------------------------------------------------------- 1. outils
titre "1/5 Outils du poste"

if [ "$systeme" = "Darwin" ] && ! xcode-select -p >/dev/null 2>&1; then
  alerte "Les outils de développement d'Apple (dont git) ne sont pas installés."
  xcode-select --install >/dev/null 2>&1 || true
  stop "une fenêtre d'installation d'Apple vient de s'ouvrir : terminer l'installation, puis relancer la même commande."
fi
command -v git >/dev/null 2>&1 || stop "git est introuvable. Sur Linux : installer le paquet git, puis relancer."
info "git : $(git --version | awk '{print $3}')"

brew_ok=false
command -v brew >/dev/null 2>&1 && brew_ok=true
for candidat in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if ! $brew_ok && [ -x "$candidat" ]; then eval "$("$candidat" shellenv)"; brew_ok=true; fi
done

python_ok() { "$1" -c "import sys; sys.exit(0 if sys.version_info >= (3, $PY_MIN_MINOR) else 1)" >/dev/null 2>&1; }
PYTHON=""
for candidat in python3.13 python3.12 python3.11 python3.10 python3; do
  chemin="$(command -v "$candidat" 2>/dev/null || true)"
  if [ -n "$chemin" ] && python_ok "$chemin"; then PYTHON="$chemin"; break; fi
done
for candidat in /Library/Frameworks/Python.framework/Versions/3.1[0-9]/bin/python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
  if [ -z "$PYTHON" ] && [ -x "$candidat" ] && python_ok "$candidat"; then PYTHON="$candidat"; fi
done
if [ -z "$PYTHON" ] && $brew_ok; then
  info "Python 3.$PY_MIN_MINOR ou plus récent manque : installation par Homebrew…"
  brew install python@3.12 >/dev/null && PYTHON="$(brew --prefix)/bin/python3.12"
fi
if [ -z "$PYTHON" ]; then
  [ "$systeme" = "Darwin" ] && open "https://www.python.org/downloads/macos/" >/dev/null 2>&1
  stop "il faut Python 3.$PY_MIN_MINOR ou plus récent. Installer la dernière version depuis python.org (page ouverte), puis relancer."
fi
info "Python : $("$PYTHON" --version 2>&1 | awk '{print $2}') ($PYTHON)"

installer_gh_sans_brew() {
  # Version officielle publiée par GitHub, rangée dans ~/.local/bin : pas besoin de droits d'administrateur.
  local systeme_gh archi version archive dossier
  case "$systeme" in Darwin) systeme_gh="macOS";; Linux) systeme_gh="linux";; *) return 1;; esac
  case "$(uname -m)" in arm64|aarch64) archi="arm64";; x86_64) archi="amd64";; *) return 1;; esac
  version="$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | "$PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["tag_name"].lstrip("v"))')" || return 1
  dossier="$(mktemp -d)"
  if [ "$systeme_gh" = "macOS" ]; then
    archive="gh_${version}_macOS_${archi}.zip"
    curl -fsSL -o "$dossier/$archive" "https://github.com/cli/cli/releases/download/v${version}/$archive" || return 1
    (cd "$dossier" && unzip -q "$archive") || return 1
  else
    archive="gh_${version}_linux_${archi}.tar.gz"
    curl -fsSL -o "$dossier/$archive" "https://github.com/cli/cli/releases/download/v${version}/$archive" || return 1
    tar -xzf "$dossier/$archive" -C "$dossier" || return 1
  fi
  mkdir -p "$HOME/.local/bin"
  cp "$dossier"/gh_*/bin/gh "$HOME/.local/bin/gh" && chmod +x "$HOME/.local/bin/gh"
  rm -rf "$dossier"
}

export PATH="$HOME/.local/bin:$PATH"
if ! command -v gh >/dev/null 2>&1; then
  info "L'outil GitHub (gh) manque : installation…"
  if $brew_ok; then brew install gh >/dev/null; else installer_gh_sans_brew; fi
  command -v gh >/dev/null 2>&1 || stop "impossible d'installer gh. L'installer depuis https://cli.github.com puis relancer."
fi
info "gh : $(gh --version | head -1 | awk '{print $3}')"

# ----------------------------------------------------------------------------- 2. connexion GitHub
titre "2/5 Connexion à GitHub"
if ! gh auth status >/dev/null 2>&1; then
  info "Une page GitHub va s'ouvrir : se connecter avec son compte, puis saisir le code affiché ici."
  gh auth login --hostname github.com --git-protocol https --web < /dev/tty || stop "connexion à GitHub non faite."
fi
gh auth setup-git >/dev/null 2>&1 || true   # git passe par gh pour envoyer : aucun mot de passe à retenir
compte="$(gh api user --jq .login 2>/dev/null || true)"
[ -n "$compte" ] || stop "le compte GitHub ne répond pas. Relancer, ou vérifier la connexion avec « gh auth status »."
info "connecté en tant que $compte"

if [ -z "$(git config --global user.name || true)" ]; then
  nom="$(gh api user --jq '.name // empty' 2>/dev/null || true)"
  [ -n "$nom" ] || nom="$(demander "Votre nom, tel qu'il apparaîtra dans l'historique :")"
  [ -n "$nom" ] && git config --global user.name "$nom"
fi
if [ -z "$(git config --global user.email || true)" ]; then
  identifiant="$(gh api user --jq .id 2>/dev/null || true)"
  # Adresse « noreply » fournie par GitHub : l'adresse personnelle n'est pas publiée dans les dépôts.
  [ -n "$identifiant" ] && git config --global user.email "${identifiant}+${compte}@users.noreply.github.com"
fi
git config --global pull.rebase true
git config --global init.defaultBranch main
info "signature des envois : $(git config --global user.name) <$(git config --global user.email)>"

# ----------------------------------------------------------------------------- 3. dépôts
titre "3/5 Dépôts de $ORG"
mkdir -p "$ROOT"
depots="$(gh repo list "$ORG" --limit 300 --no-archived --json name --jq '.[].name' 2>/dev/null | sort)" \
  || stop "la liste des dépôts de $ORG est inaccessible. Le compte $compte est-il membre de l'organisation ?"
[ -n "$depots" ] || stop "aucun dépôt visible pour $compte dans $ORG : demander à un propriétaire de l'ajouter à une équipe."

clones=0; maj=0; laisses=()
while IFS= read -r depot; do
  [ -n "$depot" ] || continue
  cible="$ROOT/$depot"
  if [ -d "$cible/.git" ]; then
    if [ -n "$(git -C "$cible" status --porcelain 2>/dev/null)" ]; then
      laisses+=("$depot (modifications non publiées)")
    elif git -C "$cible" pull --ff-only -q >/dev/null 2>&1; then
      maj=$((maj + 1))
    else
      laisses+=("$depot (mise à jour impossible sans fusion)")
    fi
  elif [ -e "$cible" ]; then
    laisses+=("$depot (un dossier du même nom existe déjà et n'est pas un dépôt git)")
  else
    if gh repo clone "$ORG/$depot" "$cible" -- -q >/dev/null 2>&1; then
      clones=$((clones + 1)); info "cloné : $depot"
    else
      laisses+=("$depot (clonage impossible)")
    fi
  fi
done <<< "$depots"
info "$clones dépôt(s) cloné(s), $maj déjà présent(s) remis à jour, dans $ROOT"
for message in "${laisses[@]+"${laisses[@]}"}"; do alerte "laissé tel quel : $message"; done

# ----------------------------------------------------------------------------- 4. environnements des outils
titre "4/5 Environnements des outils"
for cible in "$ROOT"/*/; do
  cible="${cible%/}"; depot="$(basename "$cible")"
  [ -d "$cible/.git" ] || continue
  # Ce que l'installation fabrique dans le dépôt ne doit jamais partir sur GitHub (exclusion propre au poste,
  # sans toucher au .gitignore du dépôt).
  for motif in ".venv/" "*.egg-info/" "__pycache__/" "node_modules/" ".pytest_cache/" ".DS_Store"; do
    grep -qxF "$motif" "$cible/.git/info/exclude" 2>/dev/null || printf '%s\n' "$motif" >> "$cible/.git/info/exclude"
  done
  if [ -f "$cible/pyproject.toml" ] || [ -f "$cible/requirements.txt" ]; then
    [ -x "$cible/.venv/bin/python" ] || "$PYTHON" -m venv "$cible/.venv" >/dev/null 2>&1 \
      || { alerte "$depot : environnement Python non créé"; continue; }
    pip="$cible/.venv/bin/python -m pip"
    $pip install -q --upgrade pip >/dev/null 2>&1 || true
    if [ -f "$cible/pyproject.toml" ]; then
      (cd "$cible" && $pip install -q -e ".[dev]" >/dev/null 2>&1 || $pip install -q -e . >/dev/null 2>&1) \
        && info "$depot : prêt (Python)" || alerte "$depot : dépendances Python non installées (voir son LISEZMOI)"
    else
      $pip install -q -r "$cible/requirements.txt" >/dev/null 2>&1 \
        && info "$depot : prêt (Python)" || alerte "$depot : dépendances Python non installées (voir son LISEZMOI)"
    fi
  elif [ -f "$cible/package.json" ]; then
    if command -v npm >/dev/null 2>&1; then
      (cd "$cible" && npm install --silent >/dev/null 2>&1) && info "$depot : prêt (Node)" \
        || alerte "$depot : dépendances Node non installées"
    else
      alerte "$depot : demande Node.js (https://nodejs.org), non installé sur ce poste"
    fi
  fi
done

# ----------------------------------------------------------------------------- 5. commande bsr
titre "5/5 Commande bsr"
mkdir -p "$ROOT/bin"
source_bsr=""
[ -f "$ROOT/.github/poste/bsr" ] && source_bsr="$ROOT/.github/poste/bsr"
if [ -n "$source_bsr" ]; then
  cp "$source_bsr" "$ROOT/bin/bsr"
else
  curl -fsSL "$KIT_URL/bsr" -o "$ROOT/bin/bsr" || stop "commande bsr introuvable."
fi
chmod +x "$ROOT/bin/bsr"
ligne="export PATH=\"$ROOT/bin:\$HOME/.local/bin:\$PATH\"  # Blue Smart Robotics"
for profil in "$HOME/.zshrc" "$HOME/.bashrc"; do
  if [ "$profil" = "$HOME/.zshrc" ] || [ -f "$profil" ]; then
    grep -qF "# Blue Smart Robotics" "$profil" 2>/dev/null || printf '\n%s\n' "$ligne" >> "$profil"
  fi
done
info "installée dans $ROOT/bin (active dans tout nouveau terminal)"

titre "Poste prêt"
cat <<FIN
   Les dépôts sont dans $ROOT.

   Dans un nouveau terminal :
     bsr etat                          ce qui est modifié, en avance ou en retard, dépôt par dépôt
     bsr maj                           récupère les dernières versions de tous les dépôts
     bsr publier <dépôt> "phrase"      envoie ses modifications sur GitHub (la phrase entre dans la feuille de route)
FIN
