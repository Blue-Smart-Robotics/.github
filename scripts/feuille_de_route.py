#!/usr/bin/env python3
"""Met à jour la feuille de route de l'organisation (projet GitHub) à partir des envois sur les dépôts.

Règles :
- chaque dépôt non archivé de l'organisation a une carte dans le projet, créée dans « Todo » ;
- dès qu'un nouvel envoi (commit) arrive sur la branche principale d'un dépôt en « Todo »,
  sa carte passe en « In Progress » ;
- chaque nouvel envoi est ajouté à l'historique de la carte (« ## Évolutions »), avec sa date,
  son auteur et son message ; la colonne « Dernière évolution » reprend le plus récent ;
- une carte placée à la main en « Done » ou « In Progress » garde sa colonne.

Le dépôt qui héberge ce script est public : rien de propre aux dépôts (noms, messages) n'est
écrit dans le journal des actions, seulement des totaux.

Variables d'environnement : GH_TOKEN (jeton avec accès en lecture aux dépôts et en écriture au
projet), ORGANISATION, PROJET (numéro du projet), EXCLUS (dépôts ignorés, séparés par des virgules).
"""
from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://api.github.com"
EN_TETE_HISTORIQUE = "## Évolutions"
HISTORIQUE_MAX = 60
PAUSE_MUTATION = 0.8
CHAMPS = {"Dépôt": "TEXT", "Dernier envoi": "DATE", "Dernière évolution": "TEXT", "Dernier commit": "TEXT"}
COLONNES = {"todo": ("todo", "à faire", "a faire"),
            "en_cours": ("in progress", "en cours"),
            "fini": ("done", "terminé", "termine", "fait")}


class ErreurGitHub(Exception):
    """Erreur d'appel à GitHub ; son message ne contient jamais de nom de dépôt."""


# ---------------------------------------------------------------- accès à GitHub
class GitHub:
    def __init__(self, jeton: str):
        self.jeton = jeton

    def _appel(self, methode: str, chemin: str, corps=None):
        for essai in range(4):
            code, reponse, entetes = self._appel_unique(methode, chemin, corps)
            if code not in (403, 429) or essai == 3:
                return code, reponse, entetes
            attente = int((entetes or {}).get("Retry-After") or 0) or 20 * (essai + 1)
            if code == 403 and not (entetes or {}).get("Retry-After") and (entetes or {}).get("X-RateLimit-Remaining") != "0":
                return code, reponse, entetes             # vrai refus de droits : inutile d'insister
            time.sleep(min(attente, 90))
        return code, reponse, entetes

    def _appel_unique(self, methode: str, chemin: str, corps=None):
        requete = urllib.request.Request(
            API + chemin, method=methode,
            data=json.dumps(corps).encode("utf-8") if corps is not None else None,
            headers={"Authorization": f"Bearer {self.jeton}", "Accept": "application/vnd.github+json",
                     "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "bsr-feuille-de-route"})
        try:
            with urllib.request.urlopen(requete, timeout=30) as reponse:
                return reponse.status, json.loads(reponse.read() or b"null"), reponse.headers
        except urllib.error.HTTPError as erreur:
            return erreur.code, None, erreur.headers

    def rest(self, chemin: str):
        code, corps, entetes = self._appel("GET", chemin)
        return code, corps, entetes

    def graphql(self, requete: str, **variables) -> dict:
        if requete.lstrip().startswith("mutation"):
            time.sleep(PAUSE_MUTATION)              # limites secondaires de GitHub sur les écritures
        code, corps, _ = self._appel("POST", "/graphql", {"query": requete, "variables": variables})
        if code != 200 or not corps:
            raise ErreurGitHub(f"appel GraphQL refusé (HTTP {code})")
        if corps.get("errors"):
            types = sorted({e.get("type") or "inconnu" for e in corps["errors"]})
            raise ErreurGitHub(f"erreur GraphQL ({', '.join(types)})")
        return corps["data"]

    def depots(self, organisation: str) -> list:
        depots, page = [], 1
        while True:
            code, corps, _ = self.rest(f"/orgs/{organisation}/repos?type=all&per_page=100&page={page}")
            if code != 200:
                raise ErreurGitHub(f"liste des dépôts refusée (HTTP {code})")
            depots += corps
            if len(corps) < 100:
                return depots
            page += 1

    def commits(self, organisation: str, depot: str, branche: str) -> list:
        """Les 30 derniers commits de la branche, du plus récent au plus ancien ([] si le dépôt est vide)."""
        code, corps, _ = self.rest(f"/repos/{organisation}/{depot}/commits?sha={branche}&per_page=30")
        if code in (404, 409):
            return []
        if code != 200:
            raise ErreurGitHub(f"lecture des commits refusée (HTTP {code})")
        return corps


# ---------------------------------------------------------------- projet
REQUETE_PROJET = """
query($org: String!, $numero: Int!, $apres: String) {
  organization(login: $org) {
    projectV2(number: $numero) {
      id
      fields(first: 50) { nodes {
        ... on ProjectV2FieldCommon { id name dataType }
        ... on ProjectV2SingleSelectField { id name dataType options { id name } }
      } }
      items(first: 100, after: $apres) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id isArchived
          content { __typename ... on DraftIssue { id title body } }
          fieldValues(first: 30) { nodes {
            ... on ProjectV2ItemFieldTextValue { text field { ... on ProjectV2FieldCommon { name } } }
            ... on ProjectV2ItemFieldDateValue { date field { ... on ProjectV2FieldCommon { name } } }
            ... on ProjectV2ItemFieldSingleSelectValue { name field { ... on ProjectV2FieldCommon { name } } }
          } }
        }
      }
    }
  }
}"""


def lire_projet(gh: GitHub, organisation: str, numero: int) -> dict:
    projet, items, apres = None, [], None
    while True:
        donnees = gh.graphql(REQUETE_PROJET, org=organisation, numero=numero, apres=apres)
        brut = (donnees.get("organization") or {}).get("projectV2")
        if not brut:
            raise ErreurGitHub("projet introuvable ou inaccessible avec ce jeton")
        projet = projet or {"id": brut["id"], "champs": {c["name"]: c for c in brut["fields"]["nodes"] if c}}
        for noeud in brut["items"]["nodes"]:
            if noeud["isArchived"] or not noeud["content"] or noeud["content"]["__typename"] != "DraftIssue":
                continue
            valeurs = {}
            for valeur in noeud["fieldValues"]["nodes"]:
                if valeur and valeur.get("field"):
                    valeurs[valeur["field"]["name"]] = valeur.get("text") or valeur.get("date") or valeur.get("name")
            items.append({"id": noeud["id"], "brouillon": noeud["content"]["id"],
                          "titre": noeud["content"]["title"], "corps": noeud["content"]["body"] or "", "valeurs": valeurs})
        if not brut["items"]["pageInfo"]["hasNextPage"]:
            projet["items"] = items
            return projet
        apres = brut["items"]["pageInfo"]["endCursor"]


def preparer_champs(gh: GitHub, projet: dict) -> dict:
    """Crée les colonnes de suivi manquantes ; renvoie {nom: id} et les options de « Status »."""
    for nom, type_champ in CHAMPS.items():
        if nom not in projet["champs"]:
            cree = gh.graphql("""mutation($projet: ID!, $nom: String!, $type: ProjectV2CustomFieldType!) {
                createProjectV2Field(input: {projectId: $projet, name: $nom, dataType: $type}) {
                  projectV2Field { ... on ProjectV2FieldCommon { id name dataType } } } }""",
                              projet=projet["id"], nom=nom, type=type_champ)
            projet["champs"][nom] = cree["createProjectV2Field"]["projectV2Field"]
    statut = projet["champs"].get("Status") or projet["champs"].get("Statut")
    if not statut or not statut.get("options"):
        raise ErreurGitHub("colonne « Status » absente du projet")
    options = {}
    for cle, noms in COLONNES.items():
        options[cle] = next((o["id"] for o in statut["options"] if o["name"].strip().lower() in noms), None)
    if not options["todo"] or not options["en_cours"]:
        raise ErreurGitHub("options « Todo » et « In Progress » introuvables dans « Status »")
    return {"statut": statut["id"], "nom_statut": statut["name"], "options": options,
            "noms_options": {o["id"]: o["name"] for o in statut["options"]}}


def ecrire(gh: GitHub, projet_id: str, item_id: str, champ_id: str, valeur: dict):
    gh.graphql("""mutation($projet: ID!, $item: ID!, $champ: ID!, $valeur: ProjectV2FieldValue!) {
        updateProjectV2ItemFieldValue(input: {projectId: $projet, itemId: $item, fieldId: $champ, value: $valeur}) {
          projectV2Item { id } } }""", projet=projet_id, item=item_id, champ=champ_id, valeur=valeur)


# ---------------------------------------------------------------- historique
def premiere_ligne(message: str, longueur: int = 200) -> str:
    ligne = (message or "").strip().splitlines()[0] if (message or "").strip() else "(sans message)"
    return ligne if len(ligne) <= longueur else ligne[:longueur - 1] + "…"


def date_commit(commit: dict) -> str:
    return ((commit.get("commit") or {}).get("committer") or {}).get("date", "")[:10]


def ligne_historique(commit: dict) -> str:
    auteur = (commit.get("author") or {}).get("login") or ((commit.get("commit") or {}).get("author") or {}).get("name") or "?"
    jour = date_commit(commit)
    jour = f"{jour[8:10]}/{jour[5:7]}/{jour[:4]}" if len(jour) == 10 else jour
    return f"- {jour} · {auteur} · {premiere_ligne(commit['commit']['message'])} ({commit['sha'][:7]})"


def nouveaux_commits(commits: list, dernier: str) -> list:
    """Commits plus récents que `dernier`, sans les fusions de branches."""
    nouveaux = []
    for commit in commits:
        if commit["sha"] == dernier:
            break
        if len(commit.get("parents") or []) > 1:
            continue
        nouveaux.append(commit)
    return nouveaux


def corps_avec_historique(corps: str, lignes: list) -> str:
    if EN_TETE_HISTORIQUE in corps:
        avant, _, apres = corps.partition(EN_TETE_HISTORIQUE)
        anciennes = [l for l in apres.strip().splitlines() if l.startswith("- ")]
    else:
        avant, anciennes = corps.rstrip() + "\n\n", []
    historique = (lignes + anciennes)[:HISTORIQUE_MAX]
    return avant.rstrip() + "\n\n" + EN_TETE_HISTORIQUE + "\n" + "\n".join(historique) + "\n"


# ---------------------------------------------------------------- synchronisation
def synchroniser(gh: GitHub, organisation: str, numero: int, exclus: set) -> dict:
    projet = lire_projet(gh, organisation, numero)
    reglages = preparer_champs(gh, projet)
    champs = {nom: projet["champs"][nom]["id"] for nom in CHAMPS}
    par_titre = {item["titre"].strip().lower(): item for item in projet["items"]}
    bilan = {"cartes_creees": 0, "passees_en_cours": 0, "envois_ajoutes": 0, "depots": 0}

    for depot in sorted(gh.depots(organisation), key=lambda d: d["name"].lower()):
        if depot.get("archived") or depot["name"] in exclus:
            continue
        bilan["depots"] += 1
        commits = gh.commits(organisation, depot["name"], depot.get("default_branch") or "main")
        tete = commits[0] if commits else None
        item = par_titre.get(depot["name"].lower())

        if not item:                                  # nouvelle carte, en « Todo », sans historique
            corps = ((depot.get("description") or "").strip() + f"\n\nDépôt : {depot['html_url']}").strip()
            corps = corps_avec_historique(corps, [])
            cree = gh.graphql("""mutation($projet: ID!, $titre: String!, $corps: String!) {
                addProjectV2DraftIssue(input: {projectId: $projet, title: $titre, body: $corps}) {
                  projectItem { id } } }""", projet=projet["id"], titre=depot["name"], corps=corps)
            item_id = cree["addProjectV2DraftIssue"]["projectItem"]["id"]
            ecrire(gh, projet["id"], item_id, reglages["statut"], {"singleSelectOptionId": reglages["options"]["todo"]})
            ecrire(gh, projet["id"], item_id, champs["Dépôt"], {"text": depot["html_url"]})
            if tete:
                ecrire(gh, projet["id"], item_id, champs["Dernier commit"], {"text": tete["sha"]})
                ecrire(gh, projet["id"], item_id, champs["Dernier envoi"], {"date": date_commit(tete)})
            bilan["cartes_creees"] += 1
            continue

        dernier = item["valeurs"].get("Dernier commit") or ""
        if not tete or tete["sha"] == dernier:
            continue
        if not dernier:                                # carte créée à la main : on prend l'état actuel comme point de départ
            ecrire(gh, projet["id"], item["id"], champs["Dernier commit"], {"text": tete["sha"]})
            continue

        nouveaux = nouveaux_commits(commits, dernier)
        if nouveaux:
            corps = corps_avec_historique(item["corps"], [ligne_historique(c) for c in nouveaux])
            gh.graphql("""mutation($brouillon: ID!, $corps: String!) {
                updateProjectV2DraftIssue(input: {draftIssueId: $brouillon, body: $corps}) { draftIssue { id } } }""",
                       brouillon=item["brouillon"], corps=corps)
            ecrire(gh, projet["id"], item["id"], champs["Dernière évolution"],
                   {"text": premiere_ligne(nouveaux[0]["commit"]["message"])})
            bilan["envois_ajoutes"] += len(nouveaux)
        statut = (item["valeurs"].get(reglages["nom_statut"]) or "").strip().lower()
        if not statut or statut in COLONNES["todo"]:
            ecrire(gh, projet["id"], item["id"], reglages["statut"], {"singleSelectOptionId": reglages["options"]["en_cours"]})
            bilan["passees_en_cours"] += 1
        ecrire(gh, projet["id"], item["id"], champs["Dernier commit"], {"text": tete["sha"]})
        ecrire(gh, projet["id"], item["id"], champs["Dernier envoi"], {"date": date_commit(tete)})
    return bilan


def main() -> int:
    jeton = os.environ.get("GH_TOKEN", "").strip()
    if not jeton:
        print("Jeton absent : ajoutez le secret FEUILLE_DE_ROUTE_TOKEN au dépôt (voir le README).")
        return 1
    organisation = os.environ.get("ORGANISATION", "Blue-Smart-Robotics")
    numero = int(os.environ.get("PROJET", "1"))
    exclus = {e.strip() for e in os.environ.get("EXCLUS", ".github").split(",") if e.strip()}
    try:
        bilan = synchroniser(GitHub(jeton), organisation, numero, exclus)
    except ErreurGitHub as erreur:
        print(f"Échec de la mise à jour de la feuille de route : {erreur}.")
        return 1
    except Exception as erreur:                      # pas de détail : le journal de ce dépôt est public
        print(f"Échec inattendu ({type(erreur).__name__}).")
        return 1
    print(f"Feuille de route à jour : {bilan['depots']} dépôts suivis, {bilan['cartes_creees']} carte(s) créée(s), "
          f"{bilan['passees_en_cours']} passée(s) en cours, {bilan['envois_ajoutes']} envoi(s) ajouté(s) à l'historique.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
