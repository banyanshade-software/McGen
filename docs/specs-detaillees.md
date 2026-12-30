# McGen — Spécifications détaillées

| | |
|---|---|
| Document | Spécifications détaillées |
| Version | 0.1 (brouillon) |
| Date | 28 décembre 2026 |
| Référence | [Spécifications fonctionnelles](specs-fonctionnelles.md) |
| Gramps de référence | **6.0.8** (sources de `/Applications/Gramps.app`), schéma de base **21** |

Les éléments relevés sur le code de Gramps 6.0.8 et sur une base réelle sont signalés **[vérifié]**. Les choix de conception non tranchés par les specs fonctionnelles sont signalés **[Défaut]**.

---

## 1. Architecture

### 1.1 Couches

```
┌──────────────────────────────────────────────────────────────┐
│ UI (AppKit)                                                  │
│  MGBaseChooserWindowController   MGMainWindowController      │
│  MGTreeView  MGFanView  MGPersonListView  MGMapView (MapKit) │
│  MGPersonSheetView (fiche)  MGActPreviewPopover              │
├──────────────────────────────────────────────────────────────┤
│ Présentation / services (indépendants de l'UI, testables)    │
│  MGNavigationController (personne active, historique)        │
│  MGFactService (aplatissement des indirections)              │
│  MGTreeLayout  MGFanLayout  MGTimelineBuilder                │
│  MGDisplayFormatter (noms, dates, lieux selon prefs Gramps)  │
│  MGEditService (V1 : saisie orientée fait, undo)             │
├──────────────────────────────────────────────────────────────┤
│ Modèle Gramps                                                │
│  MGPerson MGFamily MGEvent MGPlace MGCitation MGSource       │
│  MGMedia MGNote MGRepository MGTag  + objets secondaires     │
│  MGDate (calendriers, sortval)                               │
├──────────────────────────────────────────────────────────────┤
│ Accès Gramps                                                 │
│  MGGrampsDatabase (SQLite3 C API)   MGGrampsLock             │
│  MGGrampsMetadata   MGGrampsConfig (gramps.ini)              │
│  MGDatabaseDirectory (répertoire des bases)                  │
└──────────────────────────────────────────────────────────────┘
```

- Langage : Objective-C (ARC), AppKit. Pas de dépendance Python.
- Cible de déploiement : **macOS 12.7** (`MACOSX_DEPLOYMENT_TARGET = 12.7`). Aucune API postérieure à macOS 12 sans test de disponibilité (`@available`) et solution de repli.
- SQLite : `libsqlite3` système, API C directe, encapsulée dans `MGGrampsDatabase`.
- JSON : `NSJSONSerialization`.
- Carte : MapKit.
- Rendu arbre / roue : vues personnalisées dessinées en Core Graphics, animations Core Animation.
- Tests : XCTest.

### 1.2 Principes

1. **Aucune modification du schéma SQLite.** McGen ne crée ni table, ni colonne, ni index dans une base Gramps.
2. **Préservation des données inconnues** : chaque objet du modèle conserve le dictionnaire JSON d'origine complet ; McGen ne modifie que les clés qu'il gère et réécrit tout le reste à l'identique.
3. **Écritures conformes à Gramps** : chaque écriture met à jour, dans la même transaction, tout ce que Gramps mettrait à jour (colonnes secondaires, table `reference`, métadonnées, statistiques), cf. [§ 4](#4-écriture-v1).
4. **Le modèle ne connaît pas l'UI**, les services ne connaissent pas AppKit : tout ce qui est sous la couche UI est testable unitairement.

### 1.3 Arborescence du projet [Défaut]

```
McGen.xcodeproj
McGen/              App, UI (contrôleurs, vues, xib/storyboard)
McGenCore/          Framework : accès Gramps, modèle, services
McGenCoreTests/     Tests unitaires du framework
McGenTests/         Tests unitaires UI-logique (layouts, formatters)
McGenUITests/       Tests d'interface (scénarios principaux)
Fixtures/           Bases Gramps de test (+ script de génération)
docs/
```

---

## 2. Format de base Gramps 6 [vérifié]

### 2.1 Répertoire d'un arbre

Un arbre est un **répertoire** (nom = identifiant hexadécimal, ex. `5f3a91c2`) placé dans le répertoire des bases :

| Fichier | Contenu |
|---|---|
| `sqlite.db` | la base SQLite |
| `name.txt` | nom affiché de l'arbre (UTF-8, ex. `Famille`) |
| `database.txt` | moteur : `sqlite` |
| `lock` | présent si la base est ouverte en écriture : `utilisateur@machine` |
| `meta_data.db` | fichier hérité (vide), à ignorer et ne pas supprimer |

D'autres fichiers peuvent exister (sauvegardes manuelles, etc.) : McGen les ignore.

### 2.2 Tables

```sql
person     (handle PK, given_name, surname, json_data, gramps_id, gender,
            death_ref_index, birth_ref_index, change, private)
family     (handle PK, json_data, gramps_id, father_handle, mother_handle, change, private)
source     (handle PK, json_data, gramps_id, title, author, pubinfo, abbrev, change, private)
citation   (handle PK, json_data, gramps_id, page, confidence, source_handle, change, private)
event      (handle PK, json_data, gramps_id, description, place, change, private)
media      (handle PK, json_data, gramps_id, path, mime, desc, checksum, change, private)
place      (handle PK, enclosed_by, json_data, gramps_id, title, long, lat, code, change, private)
repository (handle PK, json_data, gramps_id, name, change, private)
note       (handle PK, json_data, gramps_id, format, change, private)
tag        (handle PK, json_data, name, color, priority, change)
reference  (obj_handle, obj_class, ref_handle, ref_class)
name_group (name PK, grouping)
metadata   (setting PK, json_data, value BLOB)
gender_stats (given_name, female, male, unknown)
```

- **`json_data`** est la donnée de référence ; les autres colonnes sont des **colonnes secondaires** dérivées, servant aux recherches et aux index.
- Colonnes dérivées particulières :
  - `person.given_name` = `primary_name.first_name` ; `person.surname` = `primary_name.surname_list[0].surname` (chaîne vide sinon).
  - `place.enclosed_by` = `placeref_list[0].ref` (handle du lieu englobant, ou NULL).
  - les autres colonnes secondaires reprennent la propriété JSON de même nom (booléens convertis en 0/1).
- **`reference`** : une ligne par lien « l'objet `obj_handle` (de classe `obj_class`) référence `ref_handle` (de classe `ref_class`) », pour **tous** les handles référencés récursivement (y compris via citations, médias, notes, étiquettes, objets secondaires). Classes : `Person`, `Family`, `Event`, `Place`, `Citation`, `Source`, `Media`, `Note`, `Repository`, `Tag`.

### 2.3 Objets JSON

Chaque objet porte `_class`, `handle`, `gramps_id` (sauf `Tag`), `change` (horodatage Unix, secondes), `private`, `tag_list`. Les types énumérés sont des objets `{"_class": "<Type>", "value": <int>, "string": "<libellé personnalisé>"}` ; la valeur `0` (`CUSTOM`) utilise `string`.

Exemples relevés (abrégés) :

```json
// Person
{"_class":"Person","handle":"…","gramps_id":"I0000","gender":2,
 "primary_name":{"_class":"Name","first_name":"Anatole",
   "surname_list":[{"_class":"Surname","surname":"Testard","primary":true,
                    "origintype":{"_class":"NameOriginType","value":1,"string":""}, …}],
   "type":{"_class":"NameType","value":2,"string":""}, "date":{…}, …},
 "event_ref_list":[{"_class":"EventRef","ref":"<event>","role":{"_class":"EventRoleType","value":1,"string":""}, …}],
 "birth_ref_index":-1,"death_ref_index":-1,
 "family_list":[],"parent_family_list":["<family>"],
 "alternate_names":[],"person_ref_list":[],"attribute_list":[],"media_list":[],
 "citation_list":[],"note_list":[],"address_list":[],"urls":[],"lds_ord_list":[], …}

// Family
{"_class":"Family","father_handle":"…","mother_handle":"…",
 "child_ref_list":[{"_class":"ChildRef","ref":"<person>",
   "frel":{"_class":"ChildRefType","value":1,…},"mrel":{…}}],
 "type":{"_class":"FamilyRelType","value":3,…},"event_ref_list":[…], …}

// Event
{"_class":"Event","type":{"_class":"EventType","value":12,…},
 "date":{"_class":"Date","calendar":0,"modifier":0,"quality":0,
         "dateval":[14,5,1907,false],"text":"","sortval":2417710,"newyear":0,"format":null},
 "place":"<place>","description":"…","citation_list":["<citation>"], …}

// Citation
{"_class":"Citation","source_handle":"<source>","page":"Naissances 1907, cote …, acte n° 9",
 "confidence":3,"date":{…},"note_list":["<note>"],
 "media_list":[{"_class":"MediaRef","ref":"<media>","rect":null, …}], …}

// Media
{"_class":"Media","path":"/…/acte9.jpg","mime":"image/jpeg","desc":"…","checksum":"", …}

// Note
{"_class":"Note","text":{"_class":"StyledText","string":"…","tags":[]},
 "format":0,"type":{"_class":"NoteType","value":3,…}, …}
```

### 2.4 Énumérations utiles (valeurs Gramps 6.0.8)

| Énumération | Valeurs principales |
|---|---|
| `gender` | 0 femme, 1 homme, 2 inconnu, 3 autre |
| `EventType` | -1 inconnu, 0 personnalisé, 1 mariage, 4 contrat de mariage, 7 divorce, 12 naissance, 13 décès, 14 baptême d'adulte, 15 baptême, 19 inhumation, 20 cause du décès, 21 recensement, 22 baptême (christening), 37 profession, 42 résidence, 45 mort-né… |
| `EventRoleType` | 1 principal, 2 clergé, 3 célébrant, 4 aide, 5 mariée, 6 marié, 7 témoin, 8 famille, 9 déclarant, 10 parrain/marraine, 11 père, 12 mère, 13 parent, 14 enfant, 15 multiple, 16 ami, 17 voisin, 18 officiant |
| `NoteType` | 1 générale, 2 recherche, **3 transcription**, 10 événement, 11 référence d'événement, 12 source, 13 citation… |
| `FamilyRelType` | 0 mariés, 1 non mariés, 2 union civile, 3 inconnu, 4 personnalisé |
| `ChildRefType` | 0 aucun, 1 naissance, 2 adopté, 3 beau-fils/belle-fille, 4 parrainé, 5 accueilli, 6 inconnu, 7 personnalisé |
| `NameType` | 1 aussi connu sous, 2 nom de naissance, 3 nom marital |
| `Date.modifier` | 0 aucun, 1 avant, 2 après, 3 vers, 4 entre, 5 de… à…, 6 texte seul, 7 depuis, 8 jusqu'à |
| `Date.quality` | 0 normale, 1 estimée, 2 calculée |
| `Date.calendar` | 0 grégorien, 1 julien, 2 hébreu, 3 républicain, 4 persan, 5 islamique, 6 suédois |

La liste exhaustive (avec libellés français) est générée à partir des sources Gramps dans `MGGrampsEnums` et vérifiée par test.

### 2.5 Dates

- `dateval` = `[jour, mois, année, approximatif]` ; pour les intervalles (`modifier` 4 ou 5) : 8 éléments `[j1, m1, a1, approx1, j2, m2, a2, approx2]`. 0 = composante inconnue.
- `sortval` = numéro de jour julien de la date (calendrier converti), 0 si date vide. Sert au tri (chronologie, index).
- `text` = texte saisi (utilisé seul si `modifier` = 6).
- `MGDate` implémente : décodage, affichage selon le format de date de Gramps, calcul de `sortval` (conversions calendaires identiques à `gramps/gen/lib/calendar.py`), comparaison.

### 2.6 Métadonnées (`metadata`)

- Lecture et écriture **uniquement via `json_data`** (colonne utilisée par Gramps 6 ; la colonne `value` est héritée et ignorée).
- Format : `{"type": "<type python>", "value": <valeur>}` avec `type` ∈ `str`, `int`, `list`, `set`, `tuple`, `Researcher`, etc. Les `set` et `tuple` sont sérialisés en listes.
- Clés exploitées :

| Clé | Usage McGen |
|---|---|
| `version` | `"21"` attendu : contrôle de compatibilité à l'ouverture |
| `default-person-handle` | personne de référence (Accueil) |
| `media-path` | chemin de base des médias (absente = non défini) |
| `researcher` | informations du chercheur |
| `name_formats` | formats de noms personnalisés |
| `pmap_index`, `fmap_index`, `emap_index`, `lmap_index` (lieux), `smap_index`, `cmap_index`, `omap_index` (médias), `rmap_index`, `nmap_index` | compteurs d'identifiants Gramps (V1) |
| `event_names`, `pattr_names`, `fattr_names`, `name_types`, `note_types`, `event_roles`, `place_types`, … | types personnalisés déjà utilisés (proposés en saisie, mis à jour en V1) |
| `bookmarks`, `*_bookmarks` | signets Gramps (affichage éventuel, préservés) |

---

## 3. Lecture (V0)

### 3.1 Ouverture d'une base

Séquence `MGGrampsDatabase -openAtPath:mode:error:` :

1. Vérifier que le répertoire contient `database.txt` = `sqlite` et `sqlite.db`. Sinon : erreur « Base non SQLite / non Gramps ».
2. Gérer le verrou ([§ 5](#5-verrouillage)).
3. Ouvrir SQLite avec `sqlite3_open_v2` (`SQLITE_OPEN_READWRITE` ; `SQLITE_OPEN_READONLY` si lecture seule demandée par l'utilisateur ou en V0 **[Défaut]**).
4. Ne modifier **aucun PRAGMA persistant** (pas de changement de `journal_mode`, pas de WAL : Gramps utilise le mode par défaut ; un passage en WAL laisserait des fichiers `-wal`/`-shm` et changerait le comportement pour Gramps).
5. Enregistrer la fonction SQL `regexp(pattern, text)` (Gramps en crée une sur sa connexion ; utile si McGen réutilise des requêtes équivalentes) **[Défaut]**.
6. Lire `metadata.version` : si ≠ `21` → refus, message « Cette base a été créée par une version de Gramps non supportée (schéma n). Ouvrez-la avec Gramps 6 pour la mettre à niveau. » Si > 21 : « …plus récente… ».
7. Charger les métadonnées utiles, la configuration Gramps ([§ 7](#7-préférences)), construire les caches.

### 3.2 Cache et chargement

- **Index en mémoire chargé à l'ouverture** [Défaut] : pour chaque personne, `handle`, `gramps_id`, `given_name`, `surname`, `gender`, et les dates de naissance et décès (via `birth_ref_index` / `death_ref_index` et l'événement correspondant). Requête unique `SELECT … FROM person`, puis événements associés.
- Les objets complets sont chargés **à la demande** (`SELECT json_data FROM <table> WHERE handle = ?`, requête préparée réutilisée) et conservés dans un `NSCache` par table.
- Le graphe familial (parents, enfants, conjoints) est résolu à partir de `parent_family_list`, `family_list`, `father_handle`, `mother_handle`, `child_ref_list`. Il est mis en cache pour l'arbre et la roue.
- Liens inverses (« qui référence cet objet ? ») : table `reference` (`WHERE ref_handle = ?`), par exemple pour trouver les personnes participant à un événement.
- Objectif : ouverture < 2 s et changement de personne active < 100 ms pour 50 000 personnes **[Défaut]**.

### 3.3 Modèle objet

- Classe de base `MGGrampsObject` : `handle`, `grampsID`, `change`, `isPrivate`, `tagHandles`, et `NSMutableDictionary *json` (dictionnaire d'origine complet).
- Les accesseurs typés lisent et écrivent dans `json` (pas de copie parallèle) : la préservation des clés inconnues est donc garantie par construction.
- Objets secondaires (`MGEventRef`, `MGChildRef`, `MGName`, `MGSurname`, `MGMediaRef`, `MGDate`, `MGAttribute`, `MGPersonRef`…) : même principe, ils enveloppent un sous-dictionnaire.
- Types énumérés : `MGGrampsType` (`value`, `string`, `localizedName`).

### 3.4 Résolution des médias

Identique à `gramps/gen/utils/file.py` :

1. Si `path` commence par `http://` ou `https://` → URL distante (affichage via chargement asynchrone).
2. Si `path` est absolu → utilisé tel quel.
3. Sinon : `base = metadata["media-path"]` ; si absent → répertoire Images de l'utilisateur (`~/Pictures`) ; variables d'environnement et `~` développés ; si `base` est relatif, il est relatif au **répertoire de la base** ; résultat = `base/path`.

Fichier introuvable → l'indicateur d'image de l'acte est affiché « barré », avec une infobulle indiquant le chemin attendu.

**Recadrage** : `MediaRef.rect` = `[x1, y1, x2, y2]` en **pourcentages** (0–100) de l'image, ou `null` (image entière). L'aperçu de l'acte n'affiche que cette zone (avec possibilité d'afficher l'image entière dans la visionneuse).

---

## 4. Écriture (V1)

### 4.1 Transaction d'écriture

Toute action utilisateur produit **une transaction SQLite** (`BEGIN TRANSACTION` … `COMMIT`), qui, pour chaque objet primaire créé ou modifié :

1. Met à jour `change` = horodatage courant (secondes Unix, entier).
2. Écrit `json_data` (`INSERT INTO t (handle, json_data)` ou `UPDATE t SET json_data = ? WHERE handle = ?`).
3. Met à jour **toutes les colonnes secondaires** de la table, y compris les dérivées (`given_name`, `surname`, `enclosed_by`) ([§ 2.2](#22-tables)).
4. Met à jour **`reference`** : supprimer les lignes `WHERE obj_handle = ?` puis insérer l'ensemble des handles référencés récursivement par l'objet (même algorithme que `get_referenced_handles_recursively` de Gramps, implémenté et testé par classe).
5. Met à jour les statistiques et listes Gramps :
   - `gender_stats` : décompte du prénom de la personne (retirer l'ancien, ajouter le nouveau), comme `GenderStats.count_person` / `uncount_person` ;
   - `name_group` : inchangé sauf action explicite ;
   - types personnalisés utilisés (`event_names`, etc.) dans `metadata` ;
   - compteurs `*map_index` ([§ 4.3](#43-identifiants)).

Suppression d'un objet : `DELETE` de la ligne, des lignes `reference` où il est `obj_handle`, et **retrait de toutes les références vers lui** dans les autres objets (qui sont alors réécrits selon la même procédure). C'est le comportement de Gramps (`remove_person` et équivalents) : par exemple, supprimer une personne la retire des familles, met à jour `birth_ref_index`/`death_ref_index`, etc.

Encodage JSON : UTF-8, sans échappement des caractères non ASCII. L'ordre des clés n'est pas significatif pour Gramps (lecture par `json.loads`) ; McGen conserve néanmoins l'ordre d'origine quand il le peut **[Défaut]**.

### 4.2 Handles

Format Gramps : `"%08x%08x" % (int(time.time() * 10000), random(0, sys.maxsize))`, soit une chaîne hexadécimale minuscule (longueur variable, au plus 50 caractères). McGen génère des handles **au même format** (`NSDate` × 10 000 et `arc4random_buf` sur 63 bits), avec contrôle d'unicité.

### 4.3 Identifiants

- Préfixes lus dans `gramps.ini` (`preferences.iprefix`… défaut `I%04d`, `F%04d`, `E%04d`, `P%04d`, `S%04d`, `C%04d`, `O%04d`, `R%04d`, `N%04d`).
- Algorithme identique à `_find_next_gramps_id` : partir de `map_index` (lu dans `metadata`), formater, incrémenter tant que l'identifiant existe (`SELECT 1 FROM t WHERE gramps_id = ?`), puis `map_index + 1`.
- Gramps garde ces compteurs en mémoire et ne les écrit dans `metadata` qu'à la fermeture. McGen les écrit **dans la transaction** qui les consomme (le verrou exclut l'accès concurrent).

### 4.4 Correspondances de la saisie orientée fait

| Action McGen | Objets Gramps créés ou modifiés |
|---|---|
| Ajouter un événement individuel (naissance, décès, profession…) | `Event` + `EventRef` (rôle *principal*) dans `person.event_ref_list` ; pour naissance/décès : mise à jour de `birth_ref_index` / `death_ref_index` si non défini |
| Ajouter un mariage à un couple | `Event` (type mariage) + `EventRef` (rôle *famille*) dans `family.event_ref_list` ; création de la `Family` si elle n'existe pas (avec `family_list` des deux époux) |
| Ajouter un participant (témoin, parrain, déclarant) | `EventRef` (rôle correspondant) dans `person.event_ref_list` du participant |
| Renseigner l'acte (source, cote) | `Citation` (`page` = cote/page, `source_handle`) ajoutée à `event.citation_list` ; `Source` choisie ou créée (avec `RepoRef` vers le `Repository` = dépôt d'archives) |
| Joindre l'image de l'acte | `Media` (chemin relatif au `media-path` si l'image est dessous, sinon absolu **[Défaut]** ; `mime` ; `checksum` MD5 comme Gramps) + `MediaRef` (avec `rect` éventuel) dans `citation.media_list` |
| Joindre la transcription | `Note` de type *transcription* (3) dans `citation.note_list` |
| Ajouter un parent | `Family` (existante ou nouvelle) avec `father_handle`/`mother_handle` ; `ChildRef` (frel/mrel = naissance) ; `parent_family_list` de l'enfant ; `family_list` du parent |
| Ajouter un enfant | `ChildRef` dans `child_ref_list` + `parent_family_list` de l'enfant |
| Ajouter un conjoint | `Family` + `family_list` des deux personnes |

Les mêmes structures sont **lues** de manière tolérante (citation directement sur l'`EventRef`, image sur l'événement plutôt que sur la citation, etc.) : cf. [§ 6.4](#64-aplatissement-des-indirections-mgfactservice).

### 4.5 Annulation / rétablissement

- Un `NSUndoManager` par fenêtre de base, **sans limite** (`levelsOfUndo = 0`).
- Chaque action utilisateur = un groupe d'annulation = une transaction ([§ 4.1](#41-transaction-décriture)).
- L'enregistrement d'annulation conserve, pour chaque objet touché, l'**état JSON avant** (ou « inexistant ») et l'**état après**. Annuler = appliquer les états « avant » dans une nouvelle transaction complète (colonnes secondaires, `reference`, statistiques) ; rétablir = appliquer les états « après ».
- Les compteurs `*map_index` ne sont pas décrémentés à l'annulation (comportement Gramps : un identifiant consommé n'est pas réutilisé, sauf trou détecté par l'algorithme).
- L'historique d'annulation est vidé à la fermeture de la base.

### 4.5 bis Réalisation [fait en L1.1]

- `MGGrampsSchema` : colonnes secondaires et références dérivées du JSON, vérifiées contre toutes les données écrites par Gramps dans les bases de test.
- `MGGrampsJSON` : JSON identique octet pour octet à celui de Gramps (orjson : compact, UTF-8, ordre des clés de chaque classe). L'ordre des clés et les objets vides de chaque classe sont exportés par Gramps lui-même (`Fixtures/make-templates.sh` → `MGGrampsTemplatesData.m`).
- `MGDatabaseWriter` / `MGEditSession` : transactions, handles et identifiants, statistiques des prénoms, types personnalisés, suppression avec retrait des références, annulation illimitée, sauvegarde, coordination iCloud.
- Particularité reproduite : Gramps range les hommes dans la colonne `female` de `gender_stats` et les femmes dans `male` (`save_gender_stats` écrit le tuple (hommes, femmes, inconnus) dans les colonnes (female, male, unknown)). Il ne décompte pas une personne supprimée. Les statistiques, les types personnalisés et les compteurs, que Gramps n'écrit qu'à la fermeture, sont écrits par McGen dans la transaction.
- Banc de compatibilité : `Fixtures/make-bench.sh` fait exécuter par Gramps les actions de `Fixtures/bench/actions.json` (référence `Fixtures/bench/gramps`) ; le test `MGCompatibilityBenchTests` exige le même résultat de McGen ; l'outil « Vérifier et réparer » de Gramps examine ensuite la base de McGen.

### 4.5 ter Saisie des faits [fait en L1.3]

- **Dates** (`MGDateParser`) : le texte saisi est analysé comme le fait l'analyseur français de Gramps et conservé dans `text` (comme l'éditeur de Gramps). La référence `Fixtures/dates/gramps-fr.json` est produite par Gramps lui-même (`Fixtures/make-bench.sh`) ; McGen la reproduit à l'identique, avec quelques extensions documentées (« 1er », « depuis », « jusqu'à », « estimé », dates républicaines « an IV » sans mention du calendrier). Texte non reconnu : date « texte seul », comme Gramps.
- **Objets** (`MGFactActions`) : ceux du tableau du § 4.4. Les index de naissance et de décès sont recalculés comme à l'enregistrement d'une personne dans Gramps (`set_birth_death_index` : premier événement naissance ou décès au rôle principal). Supprimer un fait supprime l'événement (et ses références) ; retirer un participant ne supprime que sa référence.
- **Image de l'acte** : chemin relatif au répertoire des médias si le fichier est dessous, absolu sinon ; type MIME d'après l'extension ; somme MD5 et description (nom du fichier) comme `AddMedia` ; recadrage en pourcentages entiers (`rect`). Le fichier n'est pas copié.
- **Banc** : 20 actions de saisie de faits (lieu, événements individuels et familial, participants et rôles, dépôt, source, citation, transcription, image, recadrage, modifications) donnent une base identique à celle de Gramps.
- **Interface** : feuille `MGFactEditorController` (fait, acte, participants, une seule action annulable), ouverte depuis la section « Faits » du mode édition ou par Personne › Ajouter un fait… (⌥⌘F).

### 4.5 quater Sources, lieux, médias, notes, étiquettes [fait en L1.4]

- **Vue « Sources »** (5ᵉ vue du panneau de gauche, ⌘5) : un menu choisit Sources, Dépôts, Lieux (en hiérarchie, d'après le premier lieu englobant), Médias, Notes ou Étiquettes ; recherche insensible à la casse et aux accents. La fiche de l'objet remplace celle de la personne à droite ; elle est enregistrée en une action annulable, et automatiquement si l'on change d'objet ou de vue.
- **Objets** (`MGObjectActions`), comme les éditeurs de Gramps : lieu (nom, type, lieu englobant, latitude et longitude en texte, code ; un lieu ne peut pas être englobé par lui-même ou par un de ses sous-lieux), source (titre, auteur, publication, abréviation, dépôts et cotes ; le type de support d'une référence conservée est gardé), dépôt (nom, type), média (chemin, description, date ; type MIME et somme MD5 recalculés si le fichier est trouvé), note (texte, type ; la mise en forme de Gramps est abandonnée si le texte change), étiquette (nom, couleur « #rrggbb », priorité = nombre d'étiquettes).
- **Notes d'un objet** : modifiables dans sa fiche ; une note ajoutée prend le type de l'objet (note sur la source, le lieu, le dépôt, le média) ; une note vidée est retirée, et supprimée si rien d'autre ne l'utilise.
- **« Utilisé par »** : nombre d'objets par type, et personnes concernées (directement ou par leurs événements, familles et citations), pour y aller.
- **Création** : sources, dépôts, lieux et étiquettes par le bouton « + » ; les médias s'ajoutent depuis un fait (image de l'acte), les notes depuis l'objet concerné.
- **Étiquettes d'une personne** : dans le mode édition.
- **Filtres de la liste des personnes** : sexe, vivants ou décédés, étiquette. « Décédé » : un événement de décès, ou une naissance il y a plus de 110 ans (âge maximal par défaut de Gramps) ; sans aucune date, la personne compte comme vivante.
- **Banc** : 20 actions de plus (lieux, sources, dépôts, médias, notes, étiquettes), base identique à celle de Gramps.

### 4.5 quinquies Bases et préférences [fait en L1.5]

- **Nouvelle base** (fenêtre de choix des bases, « Nouvelle… ») : comme Gramps (`create_new_db_cli`), un répertoire nommé d'après l'heure en hexadécimal dans le répertoire des bases, `name.txt` et `database.txt` (« sqlite ») sans fin de ligne ; McGen y crée aussitôt `sqlite.db`, identique à celui que Gramps écrit à la première ouverture (schéma 21 et métadonnées d'une base neuve ; référence `Fixtures/newdb/gramps-empty.json`, produite par Gramps). Nom proposé : « Arbre familial 1 », « 2 »… comme Gramps.
- **Renommer** : `name.txt` (comme `rename_database`) ; refusé dans la fenêtre de choix si la base est verrouillée ; la base ouverte se renomme depuis Réglages › Base ouverte.
- **Réglages** (⌘,) :
  - *McGen* : rouvrir la dernière base au lancement (`MGReopenLastDatabase`, oui par défaut).
  - *Gramps* (`gramps.ini`) : répertoire des bases, format des noms, format des dates, ajout d'images (chemins relatifs, dossier proposé). Écriture d'**une seule ligne** : la ligne existante (commentée ou non) est remplacée, ou ajoutée à sa place alphabétique (section créée au besoin) ; une valeur égale à la valeur par défaut est écrite « ;; », comme Gramps ; littéral au format `repr` de Python (référence `Fixtures/config/repr.json`) ; le fichier est relu juste avant l'écriture et remplacé de façon atomique. Gramps ouvert réécrit ses préférences en quittant : la fenêtre le signale.
  - *Base ouverte* (métadonnées, annulables) : nom, répertoire des médias (`media-path`, vide = aucun), chercheur (`researcher`), avec « Reprendre celui des préférences de Gramps » (`researcher.*`, comme l'éditeur du propriétaire de Gramps).
- **Chemins des médias** : comme `AddMedia` de Gramps, relatifs au répertoire des médias (`relative_path`, avec « .. ») seulement si `behavior.addmedia-relative-path` est coché, absolus sinon.
- **Banc** : `Fixtures/make-bench.sh` vérifie aussi, avec Gramps, une base vide créée par McGen, et un `gramps.ini` écrit par Gramps puis modifié par McGen (valeurs relues par Gramps identiques) ; le répertoire des médias et le chercheur font partie des actions comparées.

### 4.6 Sauvegarde [Défaut]

Avant la première écriture de la session : copie de `sqlite.db` via l'API de sauvegarde SQLite (`sqlite3_backup_*`) vers `<répertoire de sauvegarde Gramps>/<nom de l'arbre>-<date-heure>.db`. Le répertoire est lu dans `database.backup-path`.

---

## 5. Verrouillage

### 5.1 Comportement de Gramps [vérifié]

- Fichier `<répertoire de la base>/lock` (`DBLOCKFN = "lock"`).
- Contenu : `utilisateur@machine`, avec `utilisateur` = `os.getlogin()` (à défaut `$USER`) et `machine` = `os.uname()[1]` ; UTF-8, sans fin de ligne.
- Gramps considère la base comme verrouillée si le fichier `lock` existe ; il affiche son contenu, puis propose de forcer le verrou ou d'ouvrir en lecture seule.
- Le fichier est supprimé à la fermeture (`clear_lock_file`). En cas de plantage, il reste : c'est un verrou « périmé ».
- Constaté sur macOS : pour une application lancée depuis le Finder, `getlogin()` renvoie `root`, et `uname().nodename` est le nom réseau du Mac, qui change avec le réseau (`Host-001.lan`, `Host-003.lan`…). Gramps écrit donc des verrous du type `root@Host-003.lan`. Un nom de machine différent ne prouve pas qu'un verrou vient d'un autre Mac.

### 5.2 Implémentation McGen (`MGGrampsLock`), dès la V0

- **Écriture** : `getlogin()` (à défaut `NSUserName()`) + `@` + `uname().nodename` ; écriture atomique.
- **Ouverture** :
  - pas de fichier `lock` → l'écrire, puis ouvrir ;
  - fichier présent → dialogue : « Cette base est utilisée par *contenu du fichier*. » Boutons : **Forcer le verrou** (réécrit le fichier), **Lecture seule** (n'écrit pas le fichier), **Annuler**.
  - Si le contenu correspond à l'utilisateur et à la machine courants, le dialogue précise « Il s'agit peut-être d'un verrou laissé par une session interrompue (Gramps ou McGen). »
- **Fermeture** (fermeture de la fenêtre, fin de l'application, `applicationWillTerminate:`) : suppression du fichier, **uniquement si McGen l'a posé**.
- **Lecture seule** : aucun fichier `lock` créé ni supprimé.
- **Surveillance** (V1) : si le fichier `lock` est remplacé ou modifié pendant la session (verrou forcé par Gramps ou arrivé par iCloud depuis un autre Mac), McGen passe en lecture seule et l'indique (surveillance par `NSFilePresenter` sur le répertoire de la base).
  [fait en L1.7] Contrôle toutes les 2 s et au retour dans McGen (minuterie plutôt que `NSFilePresenter`, qui ne voit pas les écritures SQLite de Gramps) :
  - **verrou** : intact s'il a le même contenu *et* est le même fichier (inode, date) qu'à sa pose — Gramps qui force le verrou sur le même Mac écrit le même « root@machine », mais un nouveau fichier (`break_lock` puis `write_lock_file`) ; un verrou qui n'est plus intact n'est jamais retiré par McGen ;
  - **base** : écriture par un autre programme (`PRAGMA data_version`, qui ignore les écritures de McGen) ou fichier `sqlite.db` remplacé (nouvelle version arrivée d'iCloud) ;
  - verrou perdu, ou base modifiée ailleurs alors que McGen l'a en écriture : **lecture seule** (édition en cours et historique d'annulation abandonnés, sous-titre « Lecture seule », alerte avec la raison) ; la base modifiée est **relue** (vues rechargées), en lecture seule comme en écriture ;
  - « Reprendre la modification » (alerte, menu Fichier) quand la base n'est plus verrouillée : McGen repose le verrou, relit la base et rétablit l'édition ;
  - vérifié avec Gramps lui-même : `Gramps -u -O base` force le verrou et ajoute une personne pendant que McGen l'a ouverte ; McGen passe en lecture seule et affiche la nouvelle personne.
- **Verrou d'une autre machine** : si la partie `machine` du contenu diffère de la machine courante, le dialogue l'indique explicitement (« posé depuis la machine *x* ») et, pour une base iCloud, précise que ce verrou peut être actif même s'il paraît ancien.

Limite : la séquence « vérifier l'absence, puis écrire » de Gramps n'est pas atomique, et un fichier sur iCloud ne protège pas contre un autre Mac tant qu'il n'est pas synchronisé. Le verrou garantit l'exclusion **sur une même machine** seulement ; d'où les mesures du [§ 5.3](#53-bases-sur-icloud-drive).

### 5.3 Bases sur iCloud Drive

#### Constat [vérifié]

Gramps n'a aucun traitement propre à iCloud : verrou en simple fichier, SQLite en mode de journal par défaut (`sqlite.db-journal` temporaire), aucune coordination de fichiers. Risques : ouverture simultanée sur deux Mac, base synchronisée au milieu d'une transaction ou sans son journal, copies de conflit ou écrasement, ouverture d'un fichier pas encore téléchargé.

#### Détection (V0, `MGCloudStatus`)

- Base iCloud si la valeur de ressource `NSURLIsUbiquitousItemKey` vaut YES pour `sqlite.db` (ou si le chemin est sous `~/Library/Mobile Documents/`).
- État de téléchargement : `NSURLUbiquitousItemDownloadingStatusKey`. Si l'état n'est pas `…StatusCurrent` : `-[NSFileManager startDownloadingUbiquitousItemAtURL:error:]` sur `sqlite.db`, `name.txt`, `database.txt` et `lock`, attente avec progression (`NSMetadataQuery`) et bouton Annuler. **Aucune ouverture SQLite** tant que `sqlite.db` n'est pas à jour.
- Conflits : `NSURLUbiquitousItemHasUnresolvedConflictsKey` sur `sqlite.db`, et recherche de fichiers de conflit dans le répertoire (motif `sqlite <n>.db`, `lock <n>`…). S'il y en a : avertissement listant les fichiers, ouverture en **lecture seule** proposée par défaut. McGen ne résout pas les conflits lui-même (V2).
- Indicateur « iCloud » dans la fenêtre de choix des bases (colonne d'état) et dans la barre d'outils de la fenêtre principale.

#### Accès coordonné (V1)

- `MGGrampsDatabase` s'enregistre comme `NSFilePresenter` du répertoire de la base.
- Chaque transaction d'écriture est encadrée par `-[NSFileCoordinator coordinateWritingItemAtURL:options:error:byAccessor:]` sur `sqlite.db` : le démon iCloud ne prend pas le fichier pendant l'écriture et le synchronise après.
- Pose et retrait du verrou : écriture coordonnée de `lock`.
- Notification `presentedSubitemDidChangeAtURL:` sur `sqlite.db` alors que McGen n'a rien écrit (version arrivée d'un autre Mac) : passage immédiat en lecture seule, message invitant à rouvrir la base.
- Avertissement à la première écriture de la session sur une base iCloud (case « Ne plus afficher pour cette base »).

#### Synchronisation sûre (V2, à spécifier)

Principe : copie de travail locale (`~/Library/Application Support/McGen/Working/<id>/`), ouverte par McGen ; à la fermeture, publication coordonnée vers iCloud si la version iCloud (date de modification et empreinte relevées à l'ouverture) n'a pas changé ; sinon, choix proposé à l'utilisateur (garder la mienne, garder celle d'iCloud, garder les deux), sans perte silencieuse. Pendant la session, le verrou Gramps reste posé dans le répertoire iCloud pour que Gramps et les autres Mac le voient.

---

## 6. Interface

### 6.1 Fenêtre de choix des bases (`MGBaseChooserWindowController`)

- Source : répertoire des bases = `database.path` de `gramps.ini` (défaut Gramps si absent). Énumération des sous-répertoires contenant `database.txt`.
- Colonnes : nom (`name.txt`), dernière modification (date de `sqlite.db`), état (verrouillée par *x* / libre), chemin.
- Actions : Ouvrir, Ouvrir un autre dossier…, (V1) Nouvelle, Renommer ; (V2) Supprimer.
- Lancement : ouverture automatique de la dernière base (`NSUserDefaults` `MGLastDatabasePath`) ; si elle est absente ou si l'ouverture échoue, cette fenêtre s'affiche.
- Menu Fichier > Bases récentes : `NSDocumentController`-like maintenu par McGen [Défaut].

### 6.2 Fenêtre principale (`MGMainWindowController`)

- `NSSplitViewController` à deux éléments : gauche (navigation), droite (fiche).
  - Largeurs minimales : gauche 280 pt, droite 360 pt **[Défaut]**.
  - Position mémorisée via `autosaveName` (`MGMainSplit`).
- Barre d'outils : ◀︎ ▶︎ (Précédent / Suivant), ⌂ (Accueil), sélecteur de vue de gauche (segmenté : Arbre | Roue | Liste | Carte), champ de recherche, indicateur « Lecture seule ».
- Le panneau de gauche est un `NSTabViewController` (style sans onglets, piloté par le sélecteur) ; l'onglet actif est mémorisé.

### 6.3 Navigation (`MGNavigationController`)

- `activePerson` (handle), observable (KVO / notification `MGActivePersonDidChange`).
- Historique : pile `back`, pile `forward` ; `goToPerson:` empile la personne courante sur `back` et vide `forward`. Pas de doublon consécutif. Taille illimitée pour la session.
- Commandes : `goBack:` (⌘[), `goForward:` (⌘]), `goHome:` (⇧⌘H) **[Défaut]**, avec validation des éléments de menu.
- Personne initiale : `default-person-handle` → dernière personne active de cette base (`NSUserDefaults`, clé par chemin de base) → première personne de l'index.

### 6.4 Aplatissement des indirections (`MGFactService`)

Produit, pour une personne, une liste de **faits** (`MGFact`) indépendants de la structure Gramps :

```
MGFact
  event          MGEvent         (objet sous-jacent, partagé)
  role           MGGrampsType    (rôle de la personne)
  origin         Personnel | Familial(famille, conjoint) | Participant
  date, place, type, description
  sources        [MGFactSource]  (source, dépôt, cote/page, confiance, date)
  transcriptions [MGNote]        (notes de type transcription, ou toute note de citation [Défaut])
  images         [MGFactImage]   (MGMedia + rect)
  relatedPersons [(personne, rôle)]   ex. conjoint, témoins
```

Règles de collecte :

1. Événements de `person.event_ref_list` (rôle de l'`EventRef`).
2. Pour chaque famille de `person.family_list` : événements de `family.event_ref_list` → origine *Familial*, conjoint = l'autre parent de la famille. **C'est ainsi que le mariage apparaît chez le mari comme chez la femme.**
3. Option d'affichage [Défaut : activée] : naissance et décès des enfants, décès des parents et des conjoints (faits « de contexte », style atténué).
4. Sources de l'acte : citations de l'`Event` **et** de l'`EventRef`, dédoublonnées.
5. Images : `MediaRef` des citations, puis de l'événement, puis de l'`EventRef`. Transcriptions : notes de type 3 (transcription) des citations, de l'événement et de l'`EventRef`.
6. Participants : `SELECT obj_handle FROM reference WHERE ref_handle = ? AND obj_class = 'Person'` sur l'événement, puis lecture de leur rôle dans leur `event_ref_list`.
7. Tri : par `date.sortval`, faits sans date à la fin dans l'ordre logique (naissance, baptême, …, décès, inhumation).

`MGFactService` est purement fonctionnel (entrée : base + handle ; sortie : faits) et couvert par des tests sur des bases de référence.

### 6.5 Vue Arbre (`MGTreeView` + `MGTreeLayout`)

- **Layout** (pur, testable) : la personne active au centre, les ancêtres vers le haut et les descendants vers le bas **[Défaut : orientation verticale]**. Les conjoints de la personne active sont placés à côté d'elle, et les descendants regroupés par union.
- **Échelle** : facteur `s(g) = max(s_min, r^|g|)` pour la génération relative `g` (`r = 0,82`, `s_min = 0,45`, police de base 15 pt **[Défaut]** ; les valeurs initiales 0,75 / 0,35 faisaient passer le texte sous 8 pt dès les grands-parents), appliqué à la taille des cases et du texte. À la dernière génération de descendants affichée, une fratrie trop large passe à la ligne pour tenir dans la largeur de la vue [fait en L0.6].
- **Limite** : on ajoute des générations tant que (a) l'échelle reste ≥ `s_min`, (b) la largeur de la génération tient dans la vue avec une taille de police ≥ 8 pt, (c) `|g| ≤ 6` **[Défaut]**. Une génération tronquée est signalée par un repère « … » cliquable (recentre sur la branche).
- **Case** : nom en capitales, prénom usuel, années « 1882–1956 », couleur selon le sexe (couleurs Gramps de `gramps.ini` `[colors]` **[Défaut]**), repère si la personne a d'autres unions.
- **Interaction** : survol = surbrillance + infobulle (dates et lieux complets) ; clic = `goToPerson:` ; double-clic (V1) = édition.
- **Animation** : au changement de personne active, calcul du nouveau layout ; les cases communes aux deux layouts sont animées de leur ancienne à leur nouvelle position et taille (Core Animation, 0,35 s, ease-in-out) ; les cases sortantes s'estompent, les entrantes apparaissent. Respect de « Réduire les animations » (accessibilité).
- Zoom (pincement, ⌘+ / ⌘−) et défilement manuels autorisés ; un recentrage les réinitialise.

### 6.6 Vue Roue (`MGFanView` + `MGFanLayout`)

- Roue des ancêtres : la personne au centre, génération `g` sur l'anneau `g`, demi-angles répartis père / mère. Ouverture **360°** **[Défaut]** (option 180°/270° possible ultérieurement).
- Nombre de générations limité de sorte que la largeur angulaire d'un secteur reste ≥ la taille minimale lisible (texte ≥ 7 pt, orienté radialement au-delà de la 4ᵉ génération) ; plafond 8 **[Défaut]**.
- Couleurs : par branche (paternelle / maternelle) ou par sexe **[Défaut : sexe]**.
- Clic sur un secteur → `goToPerson:` ; animation de rotation et de redistribution des secteurs.
- Roue des descendants : V1. [fait en L1.6] Choix « Ancêtres | Descendants » en haut de la roue (mémorisé). Anneau `g` = descendants de la génération `g`, enfants de toutes les unions dans l'ordre de Gramps ; l'angle d'une personne est proportionnel au nombre de feuilles de sa descendance affichée ; une personne déjà placée (mariage entre cousins) n'est pas répétée ; trait extérieur si la descendance continue au-delà ; nombre de générations ajusté comme pour les ancêtres (arc et épaisseur minimales).
- [fait en L0.7] Père à gauche, mère à droite (comme l'arbre). Comme pour l'arbre, la roue va au-delà du texte lisible : texte le long de l'anneau pour les secteurs larges, selon le rayon ensuite, puis secteurs colorés seuls (infobulle au survol) tant qu'ils restent visibles (arc ≥ 1,2 pt, anneau ≥ 4 pt), jusqu'à 16 générations. Transition : fondu enchaîné.

### 6.7 Vue Liste (`MGPersonListView`)

- `NSOutlineView` : groupes par patronyme (`surname`, tri selon la collation de la locale), puis personnes (prénoms, naissance, décès, `gramps_id`).
- Recherche incrémentale (champ de la barre d'outils) : sur l'index en mémoire, insensible à la casse et aux accents, par patronyme, prénoms, identifiant et année ; syntaxe libre « Testard Anatole 1907 ».
- Sélection → `goToPerson:` ; la personne active est sélectionnée et rendue visible quand elle change ailleurs.

### 6.8 Vue Carte (V1, `MGMapView`)

- `MKMapView` ; annotations = lieux avec coordonnées (`place.lat`, `place.long`, chaînes à convertir : décimales, ou formats DMS acceptés par Gramps).
- Lieux sans coordonnées : coordonnées du premier lieu englobant qui en a (repère « approximatif ») **[Défaut]**.
- Regroupement natif (`clusteringIdentifier`).
- Filtres : toute la base | ancêtres de la personne active | descendants | ancêtres et descendants | étiquette(s) ; option « personne active seulement ».
- Clic sur une annotation → popover listant les événements (date, type, personnes cliquables).
- [fait en L1.6] `MGMapViewController` (cœur : `MGMapIndex`) :
  - Événements placés de la base, avec leurs personnes : rôle principal (ou non précisé) ; pour un événement familial, le père et la mère. Regroupés par lieu localisé (`MGPlaceLocator`) ; les événements dont le lieu n'a de coordonnées ni lui ni ses lieux englobants sont comptés dans la ligne d'état (« 53 sans coordonnées »).
  - Filtre de personnes : toute la base, la personne active, ses ancêtres, ses descendants (toutes unions), ancêtres et descendants, ou une étiquette ; il suit la personne active. Filtre de catégories : naissances (et baptêmes), unions (événements familiaux), décès (et inhumations), résidences (et recensements), autres. Choix mémorisés.
  - Repère coloré selon la catégorie la plus fréquente du lieu, pâle pour une position approximative, avec le nombre d'événements ; regroupement MapKit (`clusteringIdentifier`). Clic sur un groupe étendu : zoom ; sur un groupe serré ou un lieu : popover (lieux, puis événements par date ; personnes cliquables).
  - Cadrage sur les lieux affichés (2 % des points extrêmes écartés) quand le filtre ou la personne change.
  - Clic sur la petite carte de la fiche : vue Carte sur la personne active.

### 6.9 Fiche personne (`MGPersonSheetView`)

`NSScrollView` verticale contenant des sections repliables (état mémorisé) :

1. **En-tête** : photo (premier `MediaRef` image de la personne), nom complet formaté (`name-format` de Gramps), sexe, naissance et décès (date, lieu), âge.
2. **Petite carte** : `MKMapView` non interactive (clic = bascule vers la vue Carte de gauche filtrée sur la personne, en V1), avec les lieux des faits. Masquée si aucun lieu n'a de coordonnées. [fait en L0.7] Image `MKMapSnapshotter` (section repliable « Lieux », avant la chronologie), un repère par lieu coloré selon le fait (naissance, mariage, décès, autre), repère creux pour une position empruntée au lieu englobant ; coordonnées lues comme `conv_lat_lon` de Gramps.
3. **Famille** : parents (par famille parentale, avec le type de filiation si différent de « naissance »), frères et sœurs (y compris demi-frères et demi-sœurs, signalés), conjoints (avec date et lieu du mariage), puis les enfants de chaque union.
4. **Détails** : noms alternatifs, attributs, associations (`person_ref_list`), étiquettes, notes de la personne.
5. **Chronologie** : faits de `MGFactService`, une ligne par fait : date | type (et rôle si non principal) | lieu | description | indicateurs d'actes | personnes liées.

**Noms cliquables** : tout nom de personne est rendu comme un lien (`NSTextView` avec attribut lien, ou bouton sans bordure) ; curseur main ; clic → `goToPerson:`.

**Indicateurs d'actes** : icône « texte » (transcription présente), icône « image » (image présente), icône « source » (citation sans image ni transcription).

- Survol (délai 0,4 s) → `NSPopover` non modal :
  - image : zone `rect` de l'image, ajustée à 480 × 360 pt maximum ;
  - transcription : 15 premières lignes, police à chasse fixe facultative ;
  - en-tête : source, cote, date.
- Clic → fenêtre de visionneuse (`MGActViewerWindowController`) : image avec zoom et défilement, bascule zone / image entière, transcription complète en vis-à-vis, navigation entre les images d'un même acte.

### 6.10 Formatage (`MGDisplayFormatter`)

- **Noms** : implémentation des formats de nom de Gramps (`preferences.name-format` et formats personnalisés de `metadata.name_formats`), au minimum « Nom, Prénom » et « Prénom Nom ».
- **Dates** : `preferences.date-format` (formats Gramps) ; modificateurs et qualités affichés en français (« vers 1750 », « avant le 3 mars 1802 », « entre 1700 et 1710 », « estimé ») ; calendrier mentionné s'il n'est pas grégorien (« 12 floréal an IV (républicain) »).
- **Lieux** : titre hiérarchique construit en remontant `placeref_list` (ex. « Montfleury, Valbrune, Haute-Vallée, France »), réglable (nombre de niveaux).

---


### 6.11 Finition (L1.7) [fait]

- **Menus** : Fichier (bases, ouvrir, récentes, afficher la base dans le Finder, reprendre la modification, fermer), Édition, Personne, Présentation (vues ⌘1…⌘5, agrandir ⌘+, réduire ⌘−, taille ajustée ⌘0 pour l'arbre et la carte, barre d'outils ⌥⌘T, plein écran ⌃⌘F), Aller, Fenêtre (tout ramener au premier plan), Aide (aide de McGen : README ; site de Gramps).
- **VoiceOver** : dans l'arbre et la roue, chaque personne est un bouton (« Anatole Gédéon TESTARD, 1907–1975, père ») ; l'activer en fait la personne active. Ordre : personne active, conjoints, ancêtres puis descendants, génération par génération. Carte : repères MapKit (titre = lieu).
- **Localisation** (préparation) : langue de développement française ; catalogue `McGen/Localizable.xcstrings` (source « fr ») ; les textes passent par `NSLocalizedString(texte français, commentaire)` — fait pour les menus, à étendre au reste de l'interface avant une traduction ; `xcodebuild -exportLocalizations -project McGen.xcodeproj -localizationPath … -exportLanguage en` extrait les textes (XLIFF) et met à jour le catalogue.

## 7. Préférences

### 7.1 `gramps.ini` [vérifié]

- Emplacement macOS : `~/Library/Application Support/gramps/gramps60/gramps.ini` (répertoire `gramps<majeur><mineur>` ; McGen recherche `gramps60`, puis le plus récent `gramps6*`). La variable `GRAMPSHOME`, si elle est définie, est respectée comme dans Gramps.
- Format : fichier de type INI, sections `[behavior]`, `[database]`, `[preferences]`, `[researcher]`, `[colors]`… Valeurs au format **littéral Python** (`'texte'`, `0`, `['a', 'b']`). Une ligne préfixée `;;` est une **valeur par défaut commentée**, donc non modifiée par l'utilisateur.
- `MGGrampsConfig` :
  - lit les valeurs effectives (lignes non commentées), sinon applique les défauts de Gramps 6 (table embarquée dans McGen) ;
  - (V1) écrit en modifiant **uniquement la ligne concernée** (décommentée), sans réordonner ni reformater le reste du fichier ; écriture atomique ;
  - relit le fichier s'il est modifié pendant la session (Gramps ouvert en parallèle sur une autre base).

### 7.2 Clés partagées

| Clé | Usage |
|---|---|
| `database.path` | répertoire des bases |
| `database.backup-path` | répertoire des sauvegardes |
| `preferences.name-format` | format d'affichage des noms |
| `preferences.date-format` | format des dates |
| `preferences.iprefix` … `nprefix` | préfixes des identifiants |
| `preferences.place-auto`, `preferences.place-format` | format d'affichage des lieux |
| `behavior.addmedia-image-dir`, `behavior.addmedia-relative-path` | ajout de médias (V1) |
| `researcher.*` | chercheur (défaut pour les nouvelles bases) |
| `colors.*` | couleurs par sexe dans les arbres **[Défaut]** |

Dans la base : `media-path`, `default-person-handle`, `researcher`, `name_formats`.

### 7.3 Préférences propres (`NSUserDefaults`, domaine de l'application)

`MGLastDatabasePath`, `MGRecentDatabases`, `MGLastActivePerson.<chemin>`, `MGLeftPaneTab`, `MGTreeMaxGenerations` (plafond optionnel), `MGFactsShowContext`, autosave du split et des fenêtres.

---

## 8. Événements historiques (V2)

- Stockage : `~/Library/Application Support/McGen/historical-events.json` **[Défaut]** (hors base Gramps).
- Structure :

```json
{ "version": 1,
  "events": [
    { "id": "uuid", "label": "Révolution française",
      "start": "1789-05-05", "end": "1799-11-09",
      "countries": ["FR"], "category": "politique", "note": "" } ] }
```

- Pays : codes ISO 3166-1 alpha-2. Le pays d'un lieu Gramps est déterminé en remontant la hiérarchie jusqu'au lieu de type *Pays* (`PlaceType` = pays), puis par correspondance de son nom avec la liste ISO (table de correspondance éditable).
- Écran de gestion : tableau (libellé, période, pays, catégorie), ajout, modification, suppression, import et export JSON.
- Frise : axe horizontal de la naissance au décès (± marge) ; une piste « vie » (faits de la personne) et une piste « histoire » (événements des pays de la personne, périodes en barres, dates ponctuelles en repères).

---

## 9. Sorties (V2)

- **GEDCOM 5.5.1** : import (création d'objets Gramps conformes à [§ 4](#4-écriture-v1)) et export, alignés sur le comportement de Gramps (`gramps/plugins/export/exportgedcom.py`, `gramps/plugins/lib/libgedcom.py`) ; jeu de tests aller-retour McGen ↔ Gramps.
- **Graphiques** : réutilisation de `MGTreeLayout` / `MGFanLayout` sans limite de lisibilité (nombre de générations choisi), rendu vectoriel via `CGPDFContext` (PDF), `NSBitmapImageRep` (PNG), générateur SVG ; impression via `NSPrintOperation`.
- **Livre** : spécification à venir.

---

## 10. Gestion des erreurs

| Situation | Comportement |
|---|---|
| Répertoire absent ou illisible | message, retour à la fenêtre de choix |
| `sqlite.db` corrompu (`SQLITE_CORRUPT`, `SQLITE_NOTADB`) | message, aucune écriture, suggestion « Vérifier et réparer » dans Gramps |
| Schéma ≠ 21 | refus ([§ 3.1](#31-ouverture-dune-base)) |
| JSON illisible pour un objet | objet affiché comme « illisible » (identifiant et handle), journalisé, **jamais réécrit** |
| Base occupée (`SQLITE_BUSY`) | nouvelles tentatives (`sqlite3_busy_timeout` 5 s), puis message |
| Échec d'une transaction | `ROLLBACK`, message, l'état en mémoire est rechargé depuis la base |
| Média introuvable | indicateur barré, chemin attendu affiché |
| Base sur iCloud Drive non téléchargée | téléchargement demandé et attendu avant ouverture ([§ 5.3](#53-bases-sur-icloud-drive)) |
| Copies de conflit iCloud présentes | avertissement, lecture seule proposée par défaut |
| Base modifiée depuis un autre Mac pendant la session | passage en lecture seule, invitation à rouvrir |

Journalisation : `os_log`, sous-système `fr.mcgen` **[Défaut]**, catégories `db`, `lock`, `ui`, `edit`.

---

## 11. Tests

### 11.1 Unitaires (tout le projet)

- **Accès Gramps** : ouverture, contrôle de version, lecture de chaque type d'objet, métadonnées (tous les types `str`/`int`/`list`/`set`/`Researcher`), résolution des médias (absolu, relatif, `media-path` relatif, URL).
- **Verrou** : contenu identique à celui de Gramps, dialogue (logique), retrait uniquement si posé, lecture seule sans fichier, détection d'un verrou d'une autre machine.
- **iCloud** : `MGCloudStatus` testé derrière une interface simulable (états de téléchargement, conflits, fichiers de conflit dans le répertoire) ; test manuel documenté sur deux Mac partageant un compte iCloud.
- **Modèle** : aller-retour JSON → objet → JSON **identique** (y compris clés inconnues ajoutées artificiellement), sur toutes les classes.
- **Dates** : `sortval` identique à Gramps sur un jeu de dates (tous modificateurs et calendriers) ; formatage.
- **Écriture** (V1) : pour chaque action de [§ 4.4](#44-correspondances-de-la-saisie-orientée-fait), comparaison de la base résultante (JSON, colonnes secondaires, `reference`, `gender_stats`, `metadata`) avec une **base attendue produite par Gramps** pour la même action.
- **Undo** : séquences aléatoires d'actions puis annulation totale → base identique à l'état initial.
- **Services** : `MGFactService` (mariage visible chez les deux époux, participants, sources aplaties), `MGTreeLayout` / `MGFanLayout` (positions, limites de générations), historique de navigation, formatage des noms et des lieux.
- Objectif de couverture : ≥ 80 % sur `McGenCore` **[Défaut]**.

### 11.2 Compatibilité avec Gramps

- **Fixtures** : bases générées par un script Python exécuté avec le Python de Gramps.app (`gramps.gen` importable), couvrant tous les types d'objets, des dates exotiques, des médias relatifs et absolus, des objets à clés inconnues ; plus une copie anonymisée d'une base réelle.
- **Aller-retour** : base modifiée par McGen → contrôle par Gramps en ligne de commande (outil « Vérifier et réparer » : `GRAMPSHOME=<répertoire> /Applications/Gramps.app/Contents/MacOS/Gramps -y -O <arbre> -a tool -p name=check` **[vérifié]** ; Gramps répond « Aucune erreur trouvée… » ; un `GRAMPSHOME` temporaire isole la configuration de l'utilisateur) → aucune correction attendue. Contrôle complémentaire : export XML Gramps de la base avant et après une modification nulle → identique.
- **Concurrence** : base ouverte dans Gramps → McGen détecte le verrou ; et inversement.
- **Affichage** **[fait en L0.3]** : `Fixtures/make-expected.sh` installe dans un `GRAMPSHOME` temporaire un petit outil Gramps en ligne de commande (`tools/gramps-oracle`), qui écrit dans `Fixtures/expected/<base>.json` ce que Gramps affiche en français : chaque date dans les 9 formats, chaque nom dans tous les formats (y compris personnalisés), chaque lieu. `MGDisplayFormatterTests` compare `MGDisplayFormatter` à ces textes (plus de 50 000 sur la base d'exemple) : aucun écart toléré.

### 11.3 Intégration continue

`xcodebuild test` sur chaque commit ; les tests de compatibilité Gramps s'exécutent si Gramps.app est présent sur la machine **[Défaut]**.

---

## 12. Plan de réalisation V0

1. `McGenCore` : `MGGrampsDatabase` (lecture), `MGGrampsLock`, `MGGrampsConfig` (lecture), modèle, `MGDate` + tests.
2. Fenêtre de choix des bases, réouverture de la dernière base.
3. Fenêtre principale, split, navigation et historique.
4. `MGFactService` + fiche personne (sans carte) + noms cliquables.
5. Indicateurs d'actes, popover, visionneuse.
6. Vue Liste et recherche.
7. Vue Arbre (layout, rendu, animation).
8. Vue Roue.
9. Petite carte de la fiche (MapKit).
10. Tests de compatibilité et de performance sur une base réelle.

---

## 13. Points ouverts

1. Synchronisation iCloud sûre (V2) : choix définitif entre copie locale avec publication contrôlée et verrou renforcé ([§ 5.3](#53-bases-sur-icloud-drive)).
2. Format du livre (V2).
