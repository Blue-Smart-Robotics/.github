"""Tests de la synchronisation de la feuille de route, avec un faux GitHub en mémoire."""
import re
import unittest

import feuille_de_route as fdr

fdr.PAUSE_MUTATION = 0


def commit(sha, message, jour="2026-12-04", parents=1, login="WerberAlex"):
    return {"sha": sha, "author": {"login": login}, "parents": [{}] * parents,
            "commit": {"message": message, "author": {"name": login}, "committer": {"date": f"{jour}T10:00:00Z"}}}


class FauxGitHub:
    def __init__(self):
        self.champs = {"Status": {"id": "f_statut", "name": "Status", "dataType": "SINGLE_SELECT",
                                  "options": [{"id": "o_todo", "name": "Todo"}, {"id": "o_cours", "name": "In Progress"},
                                              {"id": "o_fini", "name": "Done"}]},
                       "Title": {"id": "f_titre", "name": "Title", "dataType": "TITLE"}}
        self.items = {}
        self.depots_ = [{"name": "tool-atlas", "description": "Carte du secteur", "html_url": "https://github.com/o/tool-atlas", "default_branch": "main"},
                        {"name": "tool-vide", "description": "", "html_url": "https://github.com/o/tool-vide", "default_branch": "main"},
                        {"name": "ancien", "archived": True, "html_url": "x", "default_branch": "main"},
                        {"name": ".github", "html_url": "x", "default_branch": "main"}]
        self.historique = {"tool-atlas": [commit("a1", "Importe Atlas 1.0.0", "2026-11-11")], "tool-vide": []}
        self.mutations = 0

    def depots(self, organisation):
        return self.depots_

    def commits(self, organisation, depot, branche):
        return list(self.historique.get(depot, []))

    def graphql(self, requete, **v):
        if requete.lstrip().startswith("mutation"):
            self.mutations += 1
        if "projectV2(number" in requete:
            noeuds = []
            for i, item in self.items.items():
                valeurs = [{"text": val, "field": {"name": nom}} if nom != "Status" else {"name": val, "field": {"name": nom}}
                           for nom, val in item["valeurs"].items()]
                noeuds.append({"id": i, "isArchived": False, "content": {"__typename": "DraftIssue", "id": "d" + i,
                               "title": item["titre"], "body": item["corps"]}, "fieldValues": {"nodes": valeurs}})
            return {"organization": {"projectV2": {"id": "P", "fields": {"nodes": list(self.champs.values())},
                    "items": {"pageInfo": {"hasNextPage": False, "endCursor": None}, "nodes": noeuds}}}}
        if "createProjectV2Field" in requete:
            champ = {"id": "f_" + v["nom"], "name": v["nom"], "dataType": v["type"]}
            self.champs[v["nom"]] = champ
            return {"createProjectV2Field": {"projectV2Field": champ}}
        if "addProjectV2DraftIssue" in requete:
            i = f"i{len(self.items) + 1}"
            self.items[i] = {"titre": v["titre"], "corps": v["corps"], "valeurs": {}}
            return {"addProjectV2DraftIssue": {"projectItem": {"id": i}}}
        if "updateProjectV2ItemFieldValue" in requete:
            item = self.items[v["item"]]
            nom = next(n for n, c in self.champs.items() if c["id"] == v["champ"])
            valeur = v["valeur"]
            if "singleSelectOptionId" in valeur:
                valeur = {"o_todo": "Todo", "o_cours": "In Progress", "o_fini": "Done"}[valeur["singleSelectOptionId"]]
            else:
                valeur = valeur.get("text") or valeur.get("date")
            item["valeurs"][nom] = valeur
            return {}
        if "updateProjectV2DraftIssue" in requete:
            self.items[v["brouillon"][1:]]["corps"] = v["corps"]
            return {}
        raise AssertionError(requete)


class TestFeuilleDeRoute(unittest.TestCase):
    def setUp(self):
        self.gh = FauxGitHub()

    def lancer(self):
        return fdr.synchroniser(self.gh, "o", 1, {".github"})

    def carte(self, titre):
        return next(i for i in self.gh.items.values() if i["titre"] == titre)

    def test_parcours(self):
        bilan = self.lancer()
        self.assertEqual((bilan["depots"], bilan["cartes_creees"]), (2, 2))
        self.assertTrue({"Dépôt", "Dernier envoi", "Dernière évolution", "Dernier commit"} <= set(self.gh.champs))
        atlas = self.carte("tool-atlas")
        self.assertEqual((atlas["valeurs"]["Status"], atlas["valeurs"]["Dernier commit"]), ("Todo", "a1"))
        self.assertTrue(atlas["corps"].startswith("Carte du secteur\n\nDépôt : https://github.com/o/tool-atlas"))
        self.assertNotIn("Importe Atlas", atlas["corps"])            # l'état initial n'est pas un envoi
        self.assertEqual(self.carte("tool-vide")["valeurs"]["Status"], "Todo")

        # rien de nouveau : aucune écriture
        avant = self.gh.mutations
        self.assertEqual(self.lancer()["passees_en_cours"], 0)
        self.assertEqual(self.gh.mutations, avant)

        # premier envoi : la carte passe en cours, l'envoi entre dans l'historique
        self.gh.historique["tool-atlas"].insert(0, commit("b2", "Corrige les certificats https"))
        bilan = self.lancer()
        self.assertEqual((bilan["passees_en_cours"], bilan["envois_ajoutes"]), (1, 1))
        atlas = self.carte("tool-atlas")
        self.assertEqual(atlas["valeurs"]["Status"], "In Progress")
        self.assertEqual(atlas["valeurs"]["Dernière évolution"], "Corrige les certificats https")
        self.assertIn("- 04/12/2026 · WerberAlex · Corrige les certificats https (b2)", atlas["corps"])

        # envois suivants (dont une fusion, ignorée) : historique du plus récent au plus ancien
        self.gh.historique["tool-atlas"][:0] = [commit("d4", "Atlas 1.1.0 : onglet Citations", "2026-12-05"),
                                                 commit("c3", "Merge branch 'x'", parents=2)]
        bilan = self.lancer()
        self.assertEqual((bilan["passees_en_cours"], bilan["envois_ajoutes"]), (0, 1))
        lignes = [l for l in self.carte("tool-atlas")["corps"].splitlines() if l.startswith("- ")]
        self.assertEqual(len(lignes), 2)
        self.assertIn("Atlas 1.1.0", lignes[0])
        self.assertEqual(self.carte("tool-atlas")["valeurs"]["Dernier envoi"], "2026-12-05")

    def test_carte_terminee_reste_terminee(self):
        self.lancer()
        self.carte("tool-atlas")["valeurs"]["Status"] = "Done"
        self.gh.historique["tool-atlas"].insert(0, commit("e5", "Petite retouche"))
        self.lancer()
        self.assertEqual(self.carte("tool-atlas")["valeurs"]["Status"], "Done")
        self.assertIn("Petite retouche", self.carte("tool-atlas")["corps"])

    def test_historique_borne(self):
        corps = fdr.corps_avec_historique("Texte", [f"- ligne {i}" for i in range(80)])
        self.assertEqual(len(re.findall(r"^- ", corps, re.M)), fdr.HISTORIQUE_MAX)

    def test_message_long(self):
        self.assertEqual(len(fdr.premiere_ligne("x" * 500)), 200)
        self.assertEqual(fdr.premiere_ligne("Titre\n\nDétails"), "Titre")


if __name__ == "__main__":
    unittest.main()
