# Installer son poste Blue Smart Robotics

Une commande, une fois. Elle installe ce qui manque, connecte l'ordinateur à votre compte GitHub, récupère tous les dépôts de l'organisation auxquels vous avez accès et prépare chaque outil. Elle se relance sans risque : elle complète et met à jour, elle n'efface rien.

Il faut un compte GitHub membre de l'organisation Blue-Smart-Robotics. Vous ne recevez que les dépôts de vos équipes.

## Mac

Ouvrir l'application **Terminal**, coller cette ligne, appuyer sur Entrée :

```
curl -fsSL https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.sh | bash
```

Si une fenêtre d'Apple propose d'installer les outils de développement, accepter, attendre la fin, puis recoller la même ligne.

## Windows

Ouvrir **PowerShell**, coller cette ligne, appuyer sur Entrée :

```
irm https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.ps1 | iex
```

## Ce qui se passe

1. Installation de ce qui manque : git, Python 3.10 ou plus récent, l'outil GitHub (`gh`).
2. Connexion à GitHub : une page s'ouvre dans le navigateur, on s'y connecte et on saisit le code affiché dans le terminal. Aucun mot de passe n'est écrit sur le disque.
3. Les dépôts arrivent dans `~/dev/Blue-Smart-Robotics` (sur Windows : `%USERPROFILE%\dev\Blue-Smart-Robotics`).
4. Chaque outil reçoit son environnement Python (`.venv` dans son dossier).
5. La commande `bsr` est installée.

## Au quotidien

Dans un nouveau terminal :

| Commande | Effet |
|---|---|
| `bsr etat` | Pour chaque dépôt : fichiers modifiés, envois à publier, nouveautés à récupérer |
| `bsr maj` | Récupère les dernières versions de tous les dépôts et met à jour les outils |
| `bsr publier <dépôt> "phrase"` | Enregistre et envoie vos modifications sur GitHub. La phrase décrit ce qui change ; elle apparaît dans la feuille de route |

Exemple : `bsr publier mon-outil "Corrige le calcul du délai d'arrêt"`. Depuis le dossier d'un dépôt, le nom peut être omis : `bsr publier "phrase"`. La phrase suit la règle de [CONTRIBUTING.md](../CONTRIBUTING.md) : à l'impératif, 72 caractères au plus.

`bsr publier` refuse d'envoyer un fichier `.env`, une clé privée ou un texte qui ressemble à une clé d'accès (Google, OpenAI, Anthropic, GitHub, AWS). Si cela arrive : retirer le fichier ou la clé, et faire révoquer la clé si elle a déjà circulé.

Si la branche `main` d'un dépôt est protégée, `bsr publier` envoie la modification sur une branche nommée selon la règle `type/sujet-court` (par exemple `fix/corrige-le-calcul-du-delai-d-arret`) et ouvre une pull request à faire relire.

## En cas de souci

- **« aucun dépôt visible »** : votre compte n'est encore dans aucune équipe. Demander à un propriétaire de l'organisation.
- **« laissé tel quel : … (modifications non publiées) »** : vous avez du travail en cours dans ce dépôt ; il n'est pas mis à jour pour ne rien écraser. Publier, puis `bsr maj`.
- **« Quelqu'un a modifié les mêmes lignes »** : votre travail est enregistré sur le poste, rien n'est perdu ; il faut fusionner à la main. Demander de l'aide.
- **Un outil n'est pas prêt** : son propre LISEZMOI dit ce qu'il demande en plus (un logiciel à installer, par exemple).
