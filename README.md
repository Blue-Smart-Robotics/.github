# .github — réglages communs de Blue Smart Robotics

Ce dépôt sert l'organisation entière. Il doit rester public pour que GitHub l'applique.

| Fichier ou dossier | Rôle |
| --- | --- |
| `profile/README.md` | Page d'accueil publique de l'organisation |
| `CONTRIBUTING.md` | Règles de contribution, affichées dans tout dépôt qui n'a pas les siennes |
| `SECURITY.md` | Comment signaler une faille de sécurité |
| `.github/PULL_REQUEST_TEMPLATE.md` | Modèle de description des pull requests |
| `.github/ISSUE_TEMPLATE/` | Formulaires « Anomalie » et « Évolution » |
| `workflow-templates/` | Modèles d'intégration continue : Python, KiCad, Zephyr, Cloudflare Worker |
| `.github/workflows/feuille-de-route.yml`, `scripts/` | Mise à jour automatique de la feuille de route (voir plus bas) |
| `poste/` | Installation d'un poste de membre et commande `bsr` (voir plus bas) |

Un dépôt qui a ses propres fichiers du même nom les utilise à la place de ceux-ci.

Rien de confidentiel ici : pas de nom de client, de prix, de schéma ni de secret. La page d'accueil réservée aux membres et la carte des dépôts sont dans `.github-private`.

## Installer un poste

Un membre de l'organisation installe son poste en une ligne, et la relance plus tard sans risque :

- Mac (Terminal) : `curl -fsSL https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.sh | bash`
- Windows (PowerShell) : `irm https://raw.githubusercontent.com/Blue-Smart-Robotics/.github/main/poste/installer.ps1 | iex`

L'installateur ajoute git, Python et l'outil GitHub `gh` s'ils manquent, connecte le poste au compte GitHub
du membre, clone dans `~/dev/Blue-Smart-Robotics` les dépôts auxquels ce compte a accès, prépare les outils,
et installe la commande `bsr` (`bsr etat`, `bsr maj`, `bsr publier`). Mode d'emploi : [`poste/LISEZMOI.md`](poste/LISEZMOI.md).

Ces scripts sont publics comme le reste de ce dépôt : ils ne contiennent ni secret ni nom de dépôt. La liste
des dépôts vient du compte de la personne, au moment où elle installe.

## Feuille de route automatique

Toutes les 15 minutes, l'action « Feuille de route » met à jour le projet n° 1 de l'organisation :

- chaque dépôt non archivé y a une carte, créée dans **Todo** ;
- au premier envoi sur la branche `main` d'un dépôt en **Todo**, sa carte passe en **In Progress** ;
- chaque envoi s'ajoute à l'historique de la carte (section « Évolutions » : date, auteur, message),
  et la colonne « Dernière évolution » reprend le plus récent ;
- une carte déplacée à la main en **Done** garde sa colonne.

Le message d'envoi est donc ce que l'équipe lira : une phrase courte sur ce qui a changé depuis la
version précédente. La commande `bsr publier` des postes de travail la demande à chaque publication.

Mise en place (une fois, par un propriétaire de l'organisation) :

1. Créer un jeton à grain fin (*Settings* > *Developer settings* > *Fine-grained tokens*) avec pour
   propriétaire l'organisation, l'accès à tous les dépôts, *Contents* et *Metadata* en lecture, et
   *Projects* en lecture et écriture dans les permissions de l'organisation.
2. L'enregistrer dans ce dépôt comme secret d'action nommé `FEUILLE_DE_ROUTE_TOKEN`.
3. Lancer une première fois l'action à la main (onglet *Actions* > *Feuille de route* > *Run workflow*).

Le journal de l'action est public, comme ce dépôt : il n'affiche que des totaux, jamais le nom
d'un dépôt ni un message d'envoi. Le projet, lui, reste privé.
