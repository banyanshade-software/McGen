# McGen — Spécifications fonctionnelles

| | |
|---|---|
| Document | Spécifications fonctionnelles |
| Version | 0.1 (brouillon) |
| Date | 28 décembre 2026 |
| Suite | [Spécifications détaillées](specs-detaillees.md) · [Roadmap](roadmap.md) |

Les points marqués **[Défaut]** n'ont pas été tranchés explicitement : ce sont des choix par défaut proposés, à valider.

---

## 1. Présentation

### 1.1 Objet

McGen est une application de généalogie **native macOS**, écrite en **Objective-C**, qui travaille **directement sur les bases de données Gramps**.

### 1.2 Principe fondateur : compatibilité totale avec Gramps

- McGen utilise **exactement la même base** que Gramps : aucune conversion, aucun import/export, aucune base propre.
- Une base peut être **indifféremment ouverte et modifiée** par McGen ou par Gramps, et reste lisible et correcte pour l'autre.
- Versions visées : **Gramps 6.x**, moteur **SQLite uniquement** (schéma de base n° 21, objets stockés en JSON).
- McGen **ne modifie jamais la structure** (le schéma) de la base et n'y écrit rien que Gramps ne sache relire.
- McGen **conserve intactes** toutes les données qu'il ne gère pas ou ne connaît pas.

### 1.3 Positionnement

McGen n'a pas vocation à remplacer Gramps fonctionnellement. Il offre une **interface Mac moderne, visuelle et rapide** pour consulter et saisir l'essentiel. Les fonctions avancées ou rares restent accessibles via Gramps sur la même base.

### 1.4 Utilisateurs

Généalogistes amateurs sous macOS utilisant (ou ayant utilisé) Gramps, qui saisissent des actes d'état civil et paroissiaux (avec images et transcriptions).

---

## 2. Découpage en lots

| Lot | Nom | Objectif |
|---|---|---|
| **V0** | POC | Démontrer la faisabilité : consultation **en lecture seule** d'une base Gramps réelle, avec l'interface cible. |
| **V1** | Utilisable | Usage quotidien : **édition** complète des données courantes, carte, préférences partagées en écriture. |
| **V2** | Confort | Fonctions dont on peut se passer **parce que Gramps les offre déjà** (GEDCOM, graphiques, livre, frise historique, doublons…). |

Récapitulatif par fonction : voir [§ 14](#14-récapitulatif-des-fonctions-par-lot).

---

## 3. Principe d'interface : masquer les indirections de Gramps

Dans Gramps, l'information est fortement indirecte : une personne référence un événement (avec un rôle), un mariage est rattaché à la *famille* et non aux époux, la date et la cote d'un acte sont dans une *citation* qui référence une *source*, l'image de l'acte est un *média* référencé par la citation, la transcription une *note* rattachée à la citation…

**McGen présente des faits directement rattachés à la personne** :

- **Événements partagés** : un mariage apparaît dans la fiche **du mari comme de la femme**, comme une information propre à chacun. De même pour tout événement auquel une personne participe (témoin, parrain, déclarant, recensement…), avec mention de son rôle.
- **Citations aplaties** : date, lieu, source, cote/page, transcription et image de l'acte sont affichés **avec l'événement**, sans navigation intermédiaire.
- **Un seul objet sous-jacent** : modifier le mariage depuis la fiche du mari le modifie pour la femme (c'est le même événement en base).
- **Création transparente** (V1) : en saisissant un fait (« mariage le … à …, acte n° …, avec son scan »), McGen crée lui-même événement, référence, citation, source, média et note nécessaires, d'une manière conforme à ce que produirait Gramps.
- Les objets intermédiaires restent accessibles aux utilisateurs avancés via des vues dédiées (sources, lieux, médias) **[Défaut : V1]**, sans être imposés.

---

## 4. Gestion des bases

### 4.1 Ouverture (V0)

- Fenêtre de choix des bases **similaire au gestionnaire de bases de Gramps** : liste des arbres présents dans le répertoire des bases de Gramps (nom de l'arbre, date de dernière modification, état de verrouillage).
- Possibilité d'ouvrir un répertoire de base situé ailleurs (« Ouvrir… »).
- Menu « Bases récentes ».
- **Au lancement, McGen rouvre automatiquement la dernière base ouverte** (si elle est toujours disponible ; sinon, affichage de la fenêtre de choix).
- Une base d'une version de schéma non supportée (plus ancienne ou plus récente que Gramps 6) est **refusée** avec un message explicite **[Défaut]** (la mise à niveau doit être faite par Gramps).

### 4.2 Création, renommage, suppression (V1)

- Création d'une nouvelle base vide, immédiatement ouvrable par Gramps.
- Renommage d'un arbre (comme dans Gramps).
- Suppression (avec confirmation) **[Défaut : V2]**.

### 4.3 Verrouillage (V0)

McGen utilise **le même système de verrou que Gramps**, **dès la V0**, même en lecture seule :

- À l'ouverture, McGen pose le verrou de Gramps (fichier `lock` contenant `utilisateur@machine`) ; il le retire à la fermeture.
- Si la base est déjà verrouillée (par Gramps ou par une autre instance de McGen), McGen affiche qui la détient et propose : **Forcer le verrou**, **Ouvrir en lecture seule**, **Annuler**.
- Gramps voit une base ouverte par McGen comme verrouillée, et inversement.

### 4.4 Lecture seule

- En V0, McGen est toujours en lecture seule (mais verrouille).
- À partir de V1, la lecture seule est le mode choisi lorsqu'une base verrouillée est ouverte sans forcer le verrou. Toute commande de modification est alors désactivée et un indicateur visible le signale.

### 4.5 Sauvegarde (V1)

- Copie de sauvegarde de la base avant la première modification de la session **[Défaut]**.
- Respect des réglages de sauvegarde de Gramps lorsque pertinent (répertoire de sauvegarde).

### 4.6 Bases stockées sur iCloud Drive

Gramps ne prend **aucune précaution** pour iCloud : son verrou est un simple fichier, propagé avec retard d'un Mac à l'autre, et iCloud synchronise le fichier SQLite entier sans tenir compte des transactions. Deux Mac peuvent donc modifier la même base en même temps : on risque alors une base incohérente, des copies de conflit ou des saisies perdues sans avertissement. McGen ajoute ses propres protections, sans rien changer pour Gramps :

- **V0** :
  - McGen détecte qu'une base est sur iCloud Drive et l'indique (dans la fenêtre de choix et dans la fenêtre principale) ;
  - il vérifie que la base est **entièrement téléchargée** avant de l'ouvrir (téléchargement demandé et attendu, avec progression) ;
  - il signale les **copies de conflit** iCloud présentes dans le répertoire de la base (ex. `sqlite 2.db`) ;
  - il signale un verrou posé depuis **une autre machine**, avec une mise en garde : il est peut-être encore actif, même s'il paraît ancien.
- **V1** :
  - lectures et écritures **coordonnées avec iCloud** ;
  - **avertissement** à la première écriture de la session sur une base iCloud, en rappelant de n'ouvrir la base que sur un seul Mac à la fois ;
  - **surveillance du verrou** pendant la session : si un autre programme le remplace, McGen passe en lecture seule.
- **V2** : synchronisation sûre (cf. [§ 12](#12-autres-fonctions-v2)).

---

## 5. Fenêtre principale

### 5.1 Structure

- Deux panneaux côte à côte :
  - **à gauche** : la navigation (arbre, roue, listes, carte) ;
  - **à droite** : la fiche de la personne active.
- La **séparation est déplaçable** horizontalement pour redimensionner les deux panneaux. Chaque panneau a une largeur minimale. La position est **mémorisée** entre deux lancements.
- Une barre d'outils contient au minimum : Précédent / Suivant, Accueil (personne de référence), recherche.

### 5.2 Personne active

- Toute l'interface est centrée sur une **personne active**.
- Au premier affichage d'une base : la **personne de référence** de Gramps (« personne par défaut ») ; à défaut la dernière personne active connue pour cette base ; à défaut la première personne de l'index.
- Changer de personne active met à jour **les deux panneaux**.

### 5.3 Navigation et historique (V0)

- Clic sur une personne dans l'arbre, la roue, une liste, la carte ou **n'importe quel nom cliquable** de la fiche → elle devient la personne active.
- **Historique de navigation** avec **Précédent / Suivant** (boutons de la barre d'outils, raccourcis **⌘[** et **⌘]**, menu Aller).
- Bouton/raccourci **Accueil** pour revenir à la personne de référence.

---

## 6. Panneau de gauche : navigation

Le panneau de gauche propose plusieurs **vues**, sélectionnées par des **onglets**. Sa fonction première est de montrer **où l'on se trouve** dans l'arbre.

### 6.1 Vue Arbre (V0)

- Affiche **les ancêtres et les descendants** de la personne active, centrée sur elle.
- La **taille des personnes diminue** à mesure que l'on s'éloigne de la personne active (les générations lointaines sont plus petites).
- Le **nombre de générations affichées est limité automatiquement** pour rester lisible (en fonction de la taille du panneau et de la réduction).
- Chaque case indique au minimum le nom, les prénoms et les années de naissance et de décès.
- **Clic** sur une personne → elle devient active, et **la vue se recadre avec une animation**.
- Les conjoints de la personne active sont visibles **[Défaut]**.

### 6.2 Vue Roue des ancêtres (V0)

- Roue (éventail circulaire) des ancêtres de la personne active, la personne au centre.
- Même logique de lisibilité (générations limitées) et même comportement au clic (personne active + recadrage animé).
- Roue des descendants **[Défaut : V1]**.

### 6.3 Vue Listes (V0)

- **Index des personnes** : liste alphabétique (nom, prénoms, dates, lieu), groupée par patronyme, avec recherche incrémentale.
- **Recherche** sur nom, prénom, dates, lieux.
- Filtres simples (étiquette, sexe, vivant/décédé) **[Défaut : V1]**.
- Clic → personne active.

### 6.4 Vue Carte (V1)

- Carte (MapKit) des lieux ayant des coordonnées.
- Portée : **toute la base**, ou **filtrée** (à partir d'un individu : ses ancêtres et/ou descendants ; par étiquette ; etc.).
- Points regroupés lorsqu'ils sont nombreux. **Pas de trajectoires.**
- **Carte cliquable** : un clic sur un lieu affiche les personnes et événements liés ; clic sur une personne → personne active.

---

## 7. Panneau de droite : fiche de la personne

### 7.1 Contenu (V0)

1. **En-tête** : nom complet, sexe, dates et lieux de naissance et de décès, âge au décès, photo principale si présente.
2. **Petite carte** situant les lieux des événements de la personne.
3. **Détails** :
   - noms alternatifs, surnoms, attributs (profession…) ;
   - **parents**, **frères et sœurs**, **conjoints** (avec le mariage), **enfants** ;
   - autres personnes associées (témoins, parrains…) ;
   - notes générales.
4. **Chronologie des événements** : tous les événements de la personne, **y compris ceux qu'elle partage** (mariage, naissance de ses enfants **[Défaut]**, événements où elle a un rôle), triés par date, avec date, type, lieu, rôle, description et source.

### 7.2 Noms cliquables (V0)

**Tous les noms de personnes** de la fiche (parents, frères et sœurs, conjoints, enfants, témoins…) sont **cliquables** et permettent de naviguer (la personne devient active, l'arbre se recadre).

### 7.3 Actes : transcription et image (V0)

- Pour chaque événement, un **indicateur** signale si l'**acte** est disponible :
  - **en transcription** (texte) ;
  - **en image** (scan, photo, éventuellement une zone recadrée de l'image).
- Au **survol** du pointeur, l'acte s'affiche dans un aperçu (bulle).
- Au **clic**, l'acte s'affiche en grand (visionneuse d'image avec zoom ; texte complet de la transcription) **[Défaut]**.

### 7.4 Frise historique (V2)

- Frise horizontale mettant en parallèle :
  - les **événements de la vie** de la personne (naissance, mariage(s), naissances des enfants, décès…) ;
  - les **événements historiques** majeurs (règnes, révolutions, guerres, épidémies…).
- Les événements historiques affichés sont ceux des **pays où la personne a vécu** (déduits des lieux de ses événements).
- Voir [§ 10](#10-événements-historiques-v2).

---

## 8. Édition (V1)

### 8.1 Périmètre

- Création, modification, suppression : **personnes**, **noms**, **familles / unions**, **liens parents-enfants**, **événements**, **lieux** (avec hiérarchie et coordonnées), **sources**, **citations**, **dépôts**, **médias** (y compris recadrage d'une zone), **notes** (dont transcriptions), **étiquettes**.
- Saisie « orientée fait » (cf. [§ 3](#3-principe-dinterface--masquer-les-indirections-de-gramps)) : ajouter un fait à la personne, avec son acte (cote, transcription, image) en une seule fois.
- Actions rapides : ajouter un père, une mère, un conjoint, un enfant, un frère ou une sœur depuis la fiche ou l'arbre.
- Glisser-déposer d'une image d'acte sur un événement pour l'y rattacher.
- Définir la personne de référence.
- Dates au format Gramps : exactes, approximatives (vers, avant, après, entre, de… à…), calendriers (grégorien, julien, républicain, hébreu…) : **affichage dès V0, saisie en V1** **[Défaut]**.

### 8.2 Annulation

- **Annuler / Rétablir illimités** (⌘Z / ⇧⌘Z) sur toutes les modifications de la session, via `NSUndoManager`.

### 8.3 Cohérence

- Toute modification laisse la base dans un état **valide pour Gramps** (l'outil « Vérifier et réparer la base » de Gramps ne doit signaler aucune anomalie causée par McGen).
- Identifiants Gramps (I0001, F0001…) attribués selon les mêmes règles et préfixes que Gramps.

---

## 9. Préférences

### 9.1 Préférences partagées avec Gramps

Les préférences communes aux deux applications sont **les mêmes** : McGen les lit à l'endroit où Gramps les stocke et, s'il les modifie, les écrit au même endroit.

- **Dans la base** : chemin de base des médias (les chemins relatifs des images en dépendent), personne de référence, informations du chercheur…
- **Dans la configuration utilisateur de Gramps** : répertoire des bases, format d'affichage des noms, format des dates, préfixes des identifiants, chercheur, répertoire de sauvegarde…

Lecture en **V0**, écriture en **V1**.

### 9.2 Préférences propres à McGen

Position du séparateur, onglet actif du panneau de gauche, taille des fenêtres, dernière base ouverte, dernière personne active par base, etc. Elles sont stockées **à part** (préférences macOS) et n'affectent jamais Gramps.

---

## 10. Événements historiques (V2)

- McGen gère sa propre liste d'**événements historiques** (ex. : « Révolution française », « Règne de Louis XIV », « Guerre de 1914-1918 »), saisis par l'utilisateur **dans l'application** (écran de gestion : ajout, modification, suppression).
- Chaque événement a un libellé, une date ou une période, et est rattaché à **un ou plusieurs pays**.
- Ces données sont stockées **hors de la base Gramps** (communes à tous les arbres, invisibles pour Gramps).
- Elles alimentent la frise historique ([§ 7.4](#74-frise-historique-v2)).

---

## 11. Sorties (V2)

### 11.1 GEDCOM

- Import et export **GEDCOM 5.5.1** **[Défaut]** (format le plus répandu et celui géré nativement par Gramps).

### 11.2 Graphiques

- Génération de graphiques : **roue des ascendants**, **roue des descendants**, **arbre** (ascendant, descendant, sablier), etc.
- Aperçu, export **PDF, PNG, SVG** **[Défaut]** et impression.

### 11.3 Livre

- Génération **mécanique** (à partir de modèles, sans rédaction libre) d'un **livre** généalogique à partir des données de la base.
- **Format, structure et contenu : à définir ultérieurement.**

---

## 12. Autres fonctions V2

- Fusion de **doublons** (personnes, lieux, sources…).
- **Synchronisation iCloud sûre** : McGen travaille sur une **copie locale** de la base et la publie sur iCloud à la fermeture, après avoir vérifié que la version iCloud n'a pas été modifiée entre-temps (sinon : choix de la version à garder, sans perte silencieuse). Variante possible : un verrou renforcé (identifiant de session et horodatage, vérifié après synchronisation). Ces protections ne valent que pour McGen ; Gramps continue à ouvrir la base directement.
- Impression de fiches, calculateur de parenté, statistiques, rapports, protection des personnes vivantes dans les sorties **[Défaut : V2]**.

---

## 13. Exigences non fonctionnelles

| Domaine | Exigence |
|---|---|
| Plateforme | macOS native, Objective-C, AppKit. Version minimale : **macOS 12.7 (Monterey)**. Binaire universel Apple Silicon et Intel **[Défaut]**. |
| Compatibilité | Gramps 6.x / SQLite / schéma 21. Aucune altération du schéma. Préservation des données inconnues. |
| Concurrence | Verrou Gramps respecté dès la V0. |
| Qualité | **Tests unitaires sur l'ensemble du projet.** Tests de compatibilité aller-retour avec Gramps (base modifiée par McGen → vérifiée par Gramps, et inversement). |
| Performance | Ouverture et navigation fluides (animation du recadrage sans saccade) sur des bases de plusieurs dizaines de milliers de personnes **[Défaut : objectif 50 000]**. |
| Langue | Interface en français **[Défaut]**, préparée pour la localisation. |
| Ergonomie | Conventions macOS : menus, raccourcis, mode sombre, plein écran, accessibilité (VoiceOver). |
| Carte | MapKit. |

---

## 14. Récapitulatif des fonctions par lot

| Fonction | V0 | V1 | V2 |
|---|:-:|:-:|:-:|
| Ouverture des bases (comme Gramps), dernière base rouverte au lancement | ● | | |
| Verrou Gramps (forcer / lecture seule / annuler) | ● | | |
| Fenêtre à 2 panneaux, séparateur déplaçable et mémorisé | ● | | |
| Vue Arbre ancêtres + descendants, réduction, recadrage animé | ● | | |
| Vue Roue des ancêtres | ● | | |
| Vue Listes / index / recherche | ● | | |
| Fiche : en-tête, petite carte, détails, chronologie | ● | | |
| Noms cliquables, Précédent / Suivant | ● | | |
| Indicateurs d'actes (transcription / image), aperçu au survol | ● | | |
| Lecture des préférences partagées | ● | | |
| iCloud : détection, téléchargement complet, copies de conflit, verrou d'une autre machine | ● | | |
| iCloud : accès coordonné, avertissement à l'écriture, surveillance du verrou | | ● | |
| Indirections masquées (affichage) | ● | | |
| Édition complète, saisie orientée fait | | ● | |
| Annuler / Rétablir illimités | | ● | |
| Création / renommage de base, sauvegarde | | ● | |
| Écriture des préférences partagées | | ● | |
| Vue Carte (toute la base / filtrée, cliquable) | | ● | |
| Vues sources, lieux, médias **[Défaut]** | | ● | |
| Roue des descendants **[Défaut]** | | ● | |
| Import / export GEDCOM | | | ● |
| Frise historique + gestion des événements historiques par pays | | | ● |
| Graphiques (roues, arbres) exportables / imprimables | | | ● |
| Génération de livre | | | ● |
| Fusion de doublons | | | ● |
| Synchronisation iCloud sûre (copie locale + publication contrôlée) | | | ● |

---

## 15. Points ouverts

1. Format et contenu du **livre** (V2).
2. Validation des choix marqués **[Défaut]**.
3. Volumétrie cible exacte.
4. Bases actuellement stockées sur **iCloud Drive**, avec des verrous posés depuis d'autres machines : en attendant la V2, recommandation d'usage = une base ouverte sur un seul Mac à la fois, synchronisation terminée avant de changer de machine (ou bases en local, et seulement des sauvegardes sur iCloud).
