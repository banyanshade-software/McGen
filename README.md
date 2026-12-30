# McGen

Application de généalogie **native macOS** (Objective-C, AppKit, macOS 12.7+) qui travaille **directement sur les bases [Gramps](https://gramps-project.org) 6** (SQLite).

Une même base peut être ouverte et modifiée indifféremment par McGen ou par Gramps : pas d'import ni d'export, même verrou, mêmes préférences.

- Consultation : arbre ascendant et descendant animé, roue des ancêtres et des descendants, liste des personnes avec filtres, carte des lieux, fiche de la personne avec chronologie, sources et actes (transcriptions et images).
- Édition : personnes, familles, faits et actes, sources, lieux, médias, notes et étiquettes, avec annulation ; création et renommage des bases ; préférences partagées avec Gramps (`gramps.ini`).
- Cohabitation : même verrou que Gramps ; si Gramps force le verrou ou modifie la base, McGen passe en lecture seule et la relit.
- État : **V1** terminée (consultation et édition), en période d'usage réel avant la V2.

![Arbre et fiche de la personne](docs/images/arbre-et-fiche.png)

| Roue des ancêtres | Carte des lieux |
| --- | --- |
| ![Roue des ancêtres](docs/images/roue.png) | ![Carte des lieux](docs/images/carte.png) |

*Captures réalisées sur une base réelle : les noms des générations récentes sont floutés.*

Documentation : [specs fonctionnelles](docs/specs-fonctionnelles.md) · [specs détaillées](docs/specs-detaillees.md) · [roadmap](docs/roadmap.md)

## Développement

- Ouvrir `McGen.xcodeproj` (Xcode 16 ou plus récent ; cible macOS 12.7). Les dossiers `McGen/`, `McGenCore/` et `McGenCoreTests/` sont synchronisés : un fichier ajouté est pris en compte automatiquement.
- Tests : `xcodebuild test -project McGen.xcodeproj -scheme McGen -destination 'platform=macOS'`.
- Bases de test (`Fixtures/db`) : générées par Gramps lui-même avec `Fixtures/make-fixtures.sh`, à partir de données fictives (`Fixtures/sources/cases.gramps` et les arbres d'exemple de Gramps) ; textes d'affichage de référence produits par Gramps avec `Fixtures/make-expected.sh`, modèles JSON des classes Gramps avec `Fixtures/make-templates.sh`, banc de compatibilité de l'écriture avec `Fixtures/make-bench.sh`.
- Vérifier de vraies bases sans les modifier (elles sont copiées avant ouverture) : `MCGEN_TEST_DATABASES=/chemin/base1:/chemin/base2` dans l'environnement des tests.
