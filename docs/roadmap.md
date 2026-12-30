# McGen — Roadmap

| | |
|---|---|
| Document | Roadmap et livrables |
| Version | 0.1 |
| Date | 28 décembre 2026 |
| Références | [Spécifications fonctionnelles](specs-fonctionnelles.md) · [Spécifications détaillées](specs-detaillees.md) |

Chaque livrable est **une version de McGen utilisable et testée**, qui fonctionne sur de vraies bases Gramps 6. Pour qu'un livrable soit accepté, ses tests unitaires doivent passer et ses critères d'acceptation être vérifiés sur une copie d'une base réelle.

Taille indicative : **S** (quelques jours), **M** (1 à 2 semaines), **L** (3 semaines ou plus), pour un développeur.

---

## Vue d'ensemble

```
V0 — POC lecture seule
  L0.1 Socle Gramps ─► L0.2 Bases & verrou ─► L0.3 Fiche personne ─► L0.4 Actes
                                                    │
                                                    └─► L0.5 Liste & recherche ─► L0.6 Arbre ─► L0.7 Roue & carte de fiche
                                                                                                   │
V1 — Utilisable                                                                                    ▼
  L1.1 Moteur d'écriture ─► L1.2 Édition personnes & familles ─► L1.3 Faits & actes ─► L1.4 Sources, lieux, médias
                                                                                          │
                                                                          L1.5 Bases & préférences ─► L1.6 Carte ─► L1.7 Finition V1
V2 — Confort (ordre libre)
  L2.1 GEDCOM   L2.2 Graphiques   L2.3 Frise historique   L2.4 Doublons   L2.5 Livre   L2.6 iCloud   L2.7 Outils
```

---

## V0 — POC en lecture seule

Objectif : montrer qu'une application Mac native peut lire une base Gramps 6 et naviguer dedans, avec l'interface cible, sans aucun risque pour les données.

### L0.1 — Socle Gramps (M)

**Contenu**
- Projet Xcode (application + framework `McGenCore` + cibles de tests), cible macOS 12.7, intégration continue (`xcodebuild test`).
- `MGGrampsDatabase` en lecture : ouverture de SQLite, contrôle du schéma (21), lecture de tous les types d'objets et des métadonnées.
- Modèle objet qui enveloppe le JSON d'origine, `MGDate` (décodage, `sortval`, calendriers), énumérations Gramps.
- `MGGrampsConfig` en lecture (`gramps.ini`).
- Fixtures : script de génération de bases de test avec le Python de Gramps.app.

**Critères d'acceptation**
- Toutes les bases de test et des copies de bases réelles se lisent sans erreur.
- Aller-retour JSON → objet → JSON identique sur 100 % des objets.
- `sortval` identique à Gramps sur le jeu de dates de test.

### L0.2 — Bases, verrou et fenêtre principale (M)

**Contenu**
- Fenêtre de choix des bases (liste du répertoire des bases de Gramps, « Ouvrir un autre dossier… », bases récentes).
- Réouverture automatique de la dernière base au lancement.
- `MGGrampsLock` : pose et retrait du verrou comme Gramps ; dialogue **Forcer / Lecture seule / Annuler** ; signalement d'un verrou posé depuis une autre machine.
- `MGCloudStatus` : détection des bases iCloud, téléchargement complet avant ouverture, signalement des copies de conflit.
- Fenêtre principale à deux panneaux, séparateur déplaçable et mémorisé.
- Barre d'outils, navigation (personne active, Précédent / Suivant ⌘[ ⌘], Accueil).

**Critères d'acceptation**
- Une base ouverte dans McGen apparaît verrouillée dans Gramps, et inversement.
- Le fichier `lock` écrit par McGen est identique (au caractère près) à celui de Gramps.
- Le verrou est retiré à la fermeture, et n'est jamais retiré s'il n'a pas été posé par McGen.
- Une base iCloud non téléchargée n'est jamais ouverte avant la fin du téléchargement ; une base avec des copies de conflit est signalée.

### L0.3 — Fiche personne (M)

**Contenu**
- `MGFactService` : aplatissement des indirections (événements personnels, familiaux, participations, sources).
- Panneau de droite : en-tête, famille (parents, frères et sœurs, conjoints, enfants), détails, chronologie.
- Noms cliquables et navigation.
- `MGDisplayFormatter` : noms, dates, lieux selon les préférences Gramps.

**Critères d'acceptation**
- Le mariage apparaît dans la fiche du mari comme dans celle de la femme.
- Chaque fait affiche date, lieu, source et cote sans navigation intermédiaire.
- Contrôle visuel : sur dix personnes d'une base réelle, la fiche concorde avec ce qu'affiche Gramps.

### L0.4 — Actes : transcriptions et images (S)

**Contenu**
- Indicateurs transcription, image et source sur chaque fait.
- Aperçu au survol (popover), avec prise en compte du recadrage (`rect`).
- Visionneuse au clic : zoom, image entière ou zone, transcription en vis-à-vis.
- Résolution des chemins des médias (absolus, relatifs, `media-path`), média introuvable signalé.

**Critères d'acceptation**
- Tous les actes d'une base réelle (médias, transcriptions) s'affichent correctement.

### L0.5 — Liste et recherche (S)

**Contenu**
- Onglet Liste du panneau de gauche : index groupé par patronyme.
- Recherche incrémentale (nom, prénom, identifiant, année), insensible à la casse et aux accents.

**Critères d'acceptation**
- La recherche répond en moins de 100 ms sur une base de test de 50 000 personnes.

### L0.6 — Vue Arbre (L)

**Contenu**
- `MGTreeLayout` : ancêtres et descendants, réduction progressive, limite automatique des générations.
- `MGTreeView` : rendu, survol, clic, recadrage animé.

**Critères d'acceptation**
- L'animation est fluide (60 images/s) sur une base de 50 000 personnes.
- Le texte reste lisible jusqu'à la dernière génération affichée.
- Tests unitaires du layout : positions, limites, cas des unions multiples et des parents inconnus.

### L0.7 — Roue et carte de la fiche — **fin de la V0** (M)

**Contenu**
- `MGFanLayout` / `MGFanView` : roue des ancêtres, clic et animation.
- Petite carte MapKit dans la fiche.
- Campagne de tests de performance et de compatibilité.

**Critères d'acceptation de la V0**
- Toutes les fonctions V0 des specs fonctionnelles (§ 14) sont présentes.
- Aucune écriture dans la base : empreinte de `sqlite.db` identique avant et après une session.
- Démonstration sur une copie de chaque base réelle de l'utilisateur.

---

## V1 — Utilisable

Objectif : saisir et modifier ses données au quotidien dans McGen, en gardant une base que Gramps relit sans aucune anomalie.

### L1.1 — Moteur d'écriture (L)

**Contenu**
- Transactions d'écriture conformes à Gramps : `json_data`, colonnes secondaires, table `reference`, `gender_stats`, métadonnées.
- Génération des handles et des identifiants (préfixes, `*map_index`).
- Suppression avec retrait des références.
- `NSUndoManager` illimité (un groupe = une transaction).
- Sauvegarde avant la première écriture.
- Écritures coordonnées avec iCloud (`NSFileCoordinator` / `NSFilePresenter`), avertissement à la première écriture sur une base iCloud.
- Banc de compatibilité : comparaison avec des bases produites par Gramps pour les mêmes actions, puis vérification par Gramps.

**Critères d'acceptation**
- Pour chaque action, la base produite est identique à celle de Gramps (hors handles et horodatages).
- La vérification de Gramps ne signale aucune anomalie.
- Après une séquence d'actions annulée en totalité, la base est identique à l'état initial.

### L1.2 — Édition des personnes et des familles (M)

**Contenu**
- Créer, modifier et supprimer des personnes et des noms (y compris les noms alternatifs).
- Actions rapides depuis la fiche et l'arbre : ajouter un père, une mère, un conjoint, un enfant, un frère ou une sœur.
- Unions, liens parents-enfants (types de filiation).
- Personne de référence.

### L1.3 — Faits et actes (M)

**Contenu**
- Saisie orientée fait : type, date (exacte, approximative, intervalle, calendriers), lieu, description, rôle.
- Acte du fait : source, cote, transcription, image (glisser-déposer, recadrage) en une seule saisie.
- Participants (témoins, parrains, déclarants).

**Critères d'acceptation**
- Un acte de mariage complet se saisit en moins d'une minute.
- Les objets créés sont conformes à la table de correspondance (specs détaillées § 4.4).

### L1.4 — Sources, lieux, médias, notes, étiquettes (M)

**Contenu**
- Vues dédiées dans le panneau de gauche : Sources (avec dépôts), Lieux (hiérarchie, coordonnées), Médias.
- Édition de ces objets, des notes et des étiquettes.
- Filtres simples de la liste des personnes (étiquette, sexe, vivant ou décédé).

### L1.5 — Gestion des bases et préférences (S)

**Contenu**
- Créer et renommer une base ; une base créée par McGen s'ouvre dans Gramps.
- Écriture des préférences partagées : `gramps.ini` (seule la ligne concernée est modifiée) et métadonnées de la base.
- Fenêtre Préférences de McGen.

### L1.6 — Vue Carte (M) — fait

**Contenu**
- Onglet Carte du panneau de gauche (MapKit) : toute la base ou filtrée (ancêtres, descendants, étiquettes).
- Regroupement des points, carte cliquable (événements, personnes).
- Roue des descendants.

### L1.7 — Finition — **fin de la V1** (M) — fait (reste : un mois d'usage réel)

**Contenu**
- Accessibilité (VoiceOver), mode sombre, plein écran, menus et raccourcis complets.
- Surveillance du verrou et de la base : bascule en lecture seule si un autre programme force le verrou ou si une nouvelle version arrive d'un autre Mac.
- Préparation de la localisation.

**Critères d'acceptation de la V1**
- Un mois d'usage réel sur une copie d'une base, en alternant McGen et Gramps, sans anomalie signalée par la vérification de Gramps.

---

## V2 — Confort

Fonctions dont on peut se passer, puisque Gramps les offre déjà. Elles sont indépendantes les unes des autres : l'ordre est à choisir selon les besoins.

| Livrable | Contenu | Taille |
|---|---|:-:|
| **L2.1 GEDCOM** | Import et export GEDCOM 5.5.1, tests aller-retour avec Gramps | L |
| **L2.2 Graphiques** | Roues des ascendants et des descendants, arbres (ascendant, descendant, sablier) ; aperçu ; export PDF, PNG, SVG ; impression | M |
| **L2.3 Frise historique** | Gestion des événements historiques par pays (stockés hors de la base Gramps) ; frise dans la fiche | M |
| **L2.4 Doublons** | Détection et fusion de personnes, lieux et sources | L |
| **L2.5 Livre** | Génération mécanique d'un livre généalogique (format à définir avant de commencer) | L |
| **L2.6 iCloud** | Synchronisation sûre : copie de travail locale, publication contrôlée vers iCloud à la fermeture, résolution des conflits sans perte silencieuse | L |
| **L2.7 Outils** | Impression de fiches, calculateur de parenté, statistiques, rapports, protection des personnes vivantes dans les sorties, suppression de base | M |

---

## Jalons de décision

| Jalon | Décision |
|---|---|
| Fin de L0.1 | Valider l'approche « JSON d'origine conservé » et la vitesse de lecture SQLite. |
| Fin de la V0 | Valider l'ergonomie (arbre, roue, fiche) avant d'investir dans l'édition. |
| Fin de L1.1 | Valider la compatibilité en écriture : c'est le principal risque du projet. |
| Avant L2.5 | Définir le format, la structure et le contenu du livre. |
| Avant L2.6 | Choisir une stratégie de synchronisation (copie locale, verrou distribué…). |

## Risques principaux

| Risque | Mesure |
|---|---|
| Écriture non conforme à Gramps (référence manquante, statistique oubliée) | Banc de compatibilité dès L1.1, comparaison avec des bases produites par Gramps |
| Évolution du format dans une version 6.x de Gramps | Contrôle du schéma à l'ouverture, tests relancés à chaque nouvelle version de Gramps |
| Bases sur iCloud Drive (verrou non fiable entre plusieurs Mac, Gramps sans protection) | Détection et téléchargement complet en V0 (L0.2), accès coordonné en V1 (L1.1, L1.7), synchronisation sûre en L2.6 ; en attendant : une base ouverte sur un seul Mac à la fois |
| Performance de l'arbre animé sur de grosses bases | Base de test de 50 000 personnes dès L0.5, mesures en L0.6 |
