---
sidebar_position: 4
title: Captures d'écran et aperçus
---

# Captures d'écran et aperçus d'application

## Télécharger

```bash
ascelerate apps media download <bundle-id>
ascelerate apps media download <bundle-id> --folder my-media/ --version 2.1.0
ascelerate apps media download <bundle-id> --locale en-US,tr
ascelerate apps media download <bundle-id> --folder my-media/ --clean
```

Le téléchargement se fait par défaut dans `<bundle-id>-media/`, en utilisant la même structure de dossiers attendue par le téléversement.

`--locale` limite le téléchargement aux localisations indiquées (par ex. `--locale en-US,tr`). Les captures iPhone Duo et les images d'en-tête et de résultats de recherche sont aussi enregistrées.

Si le dossier contient déjà des fichiers, la commande demande d'abord quoi faire : fusionner (les fichiers étrangers au téléchargement restent), nettoyer le dossier, en utiliser un autre ou annuler. Le nettoyage (`--clean`) supprime ces autres fichiers, après les avoir listés et avoir demandé confirmation, et seulement une fois que tout est téléchargé. Avec `--yes`, la commande fusionne et ne nettoie qu'avec `--clean`. Le dossier de départ, le dossier courant et les dépôts Git ne sont jamais nettoyés.

## Téléverser

```bash
# Téléverser depuis un dossier
ascelerate apps media upload <bundle-id> media/

# Téléverser depuis une archive (zip, tar, tar.gz supportés)
ascelerate apps media upload <bundle-id> screenshots.zip

# Téléverser vers une version spécifique (ajoutez --platform pour les applications en achat universel)
ascelerate apps media upload <bundle-id> media/ --version 2.1.0
ascelerate apps media upload <bundle-id> media/ --version 2.1.0 --platform macos

# Remplacer les médias existants dans les ensembles correspondants avant le téléversement
ascelerate apps media upload <bundle-id> media/ --replace

# Mode interactif : choisir un dossier ou une archive depuis le répertoire courant
ascelerate apps media upload <bundle-id>
```

Lorsque l'argument dossier est omis, la commande liste tous les sous-répertoires et fichiers d'archive du répertoire courant sous forme de sélecteur numéroté. Les archives (zip, tar, tar.gz) sont extraites automatiquement avant le téléversement.

Chaque ligne de fichier commence par sa position dans l'exécution (`[57/203]`). Dans un terminal, la ligne indique aussi la part du fichier déjà téléversée pendant l'envoi.

## Structure des dossiers

Organisez votre dossier de médias avec des sous-dossiers par langue et type d'affichage :

```
media/
├── en-US/
│   ├── APP_IPHONE_67/
│   │   ├── 01_home.png
│   │   ├── 02_settings.png
│   │   └── preview.mp4
│   └── APP_IPAD_PRO_3GEN_129/
│       └── 01_home.png
└── de-DE/
    └── APP_IPHONE_67/
        ├── 01_home.png
        └── 02_settings.png
```

- **Niveau 1 :** Langue (par ex. `en-US`, `de-DE`, `ja`)
- **Niveau 2 :** Nom du dossier de type d'affichage (voir le tableau ci-dessous)
- **Niveau 3 :** Fichiers médias -- les images (`.png`, `.jpg`, `.jpeg`) deviennent des captures d'écran, les vidéos (`.mp4`, `.mov`) deviennent des aperçus d'application
- Les fichiers sont téléversés dans l'ordre alphabétique par nom de fichier
- Les fichiers non pris en charge sont ignorés avec un avertissement

## Types d'affichage

App Store Connect exige des captures d'écran **`APP_IPHONE_67`** pour les applications iPhone et **`APP_IPAD_PRO_3GEN_129`** pour les applications iPad. Tous les autres types d'affichage sont facultatifs.

| Nom du dossier | Appareil | Captures d'écran | Aperçus |
|---|---|---|---|
| `APP_IPHONE_67` | iPhone 6.7" (iPhone 17 Pro Max, 16 Pro Max, 15 Pro Max) | **Requis** | Oui |
| `APP_IPAD_PRO_3GEN_129` | iPad Pro 12.9" (3e génération+) | **Requis** | Oui |

<details>
<summary>Tous les types d'affichage facultatifs</summary>

| Nom du dossier | Appareil | Captures d'écran | Aperçus |
|---|---|---|---|
| `APP_IPHONE_61` | iPhone 6.1" (iPhone 17 Pro, 16 Pro, 15 Pro) | Oui | Oui |
| `APP_IPHONE_65` | iPhone 6.5" (iPhone 11 Pro Max, XS Max) | Oui | Oui |
| `APP_IPHONE_58` | iPhone 5.8" (iPhone 11 Pro, X, XS) | Oui | Oui |
| `APP_IPHONE_55` | iPhone 5.5" (iPhone 8 Plus, 7 Plus, 6s Plus) | Oui | Oui |
| `APP_IPHONE_47` | iPhone 4.7" (iPhone SE 3e gén., 8, 7, 6s) | Oui | Oui |
| `APP_IPHONE_40` | iPhone 4" (iPhone SE 1re gén., 5s, 5c) | Oui | Oui |
| `APP_IPHONE_35` | iPhone 3.5" (iPhone 4s et antérieurs) | Oui | Oui |
| `APP_IPHONE_DUO` | iPhone Duo (voir [ci-dessous](#iphone-duo)) | Oui | Non |
| `PRODUCT_PAGE_HEADER` | En-tête de la page produit (voir [ci-dessous](#header-and-search-results)) | Oui | Non |
| `APP_STORE_SEARCH_RESULTS` | Résultats de recherche de l'App Store (voir [ci-dessous](#header-and-search-results)) | Oui | Non |
| `APP_IPAD_PRO_3GEN_11` | iPad Pro 11" | Oui | Oui |
| `APP_IPAD_PRO_129` | iPad Pro 12.9" (1re/2e gén.) | Oui | Oui |
| `APP_IPAD_105` | iPad 10.5" (iPad Air 3e gén., iPad Pro 10.5") | Oui | Oui |
| `APP_IPAD_97` | iPad 9.7" (iPad 6e gén. et antérieurs) | Oui | Oui |
| `APP_DESKTOP` | Mac | Oui | Oui |
| `APP_APPLE_TV` | Apple TV | Oui | Oui |
| `APP_APPLE_VISION_PRO` | Apple Vision Pro | Oui | Oui |
| `APP_WATCH_ULTRA` | Apple Watch Ultra | Oui | Non |
| `APP_WATCH_SERIES_10` | Apple Watch Series 10 | Oui | Non |
| `APP_WATCH_SERIES_7` | Apple Watch Series 7 | Oui | Non |
| `APP_WATCH_SERIES_4` | Apple Watch Series 4 | Oui | Non |
| `APP_WATCH_SERIES_3` | Apple Watch Series 3 | Oui | Non |
| `IMESSAGE_APP_IPHONE_67` | iMessage iPhone 6.7" | Oui | Non |
| `IMESSAGE_APP_IPHONE_61` | iMessage iPhone 6.1" | Oui | Non |
| `IMESSAGE_APP_IPHONE_65` | iMessage iPhone 6.5" | Oui | Non |
| `IMESSAGE_APP_IPHONE_58` | iMessage iPhone 5.8" | Oui | Non |
| `IMESSAGE_APP_IPHONE_55` | iMessage iPhone 5.5" | Oui | Non |
| `IMESSAGE_APP_IPHONE_47` | iMessage iPhone 4.7" | Oui | Non |
| `IMESSAGE_APP_IPHONE_40` | iMessage iPhone 4" | Oui | Non |
| `IMESSAGE_APP_IPAD_PRO_3GEN_129` | iMessage iPad Pro 12.9" (3e gén.+) | Oui | Non |
| `IMESSAGE_APP_IPAD_PRO_3GEN_11` | iMessage iPad Pro 11" | Oui | Non |
| `IMESSAGE_APP_IPAD_PRO_129` | iMessage iPad Pro 12.9" (1re/2e gén.) | Oui | Non |
| `IMESSAGE_APP_IPAD_105` | iMessage iPad 10.5" | Oui | Non |
| `IMESSAGE_APP_IPAD_97` | iMessage iPad 9.7" | Oui | Non |

</details>

:::note
Les types d'affichage Watch et iMessage ne prennent en charge que les captures d'écran -- les fichiers vidéo dans ces dossiers sont ignorés avec un avertissement. Avec `--replace`, chaque ensemble correspondant contient ensuite exactement les fichiers du dossier : les captures d'écran et aperçus déjà téléversés restent tels quels (reconnus par leur somme de contrôle, quel que soit leur nom de fichier), les autres éléments de l'ensemble sont supprimés, seuls les fichiers nouveaux ou modifiés sont téléversés, et l'ensemble est remis dans l'ordre du dossier. Une nouvelle exécution sans changement ne téléverse rien, et renommer des fichiers pour les déplacer ne fait que réordonner l'ensemble. Les images iPhone Duo, d'en-tête et de résultats de recherche passent par la bibliothèque de ressources et sont remplacées entièrement.
:::

### iPhone Duo

App Store Connect ne propose pas d'ensemble de captures d'écran pour l'iPhone Duo. ascelerate téléverse les fichiers d'un dossier `APP_IPHONE_DUO` dans la bibliothèque de ressources de l'application, puis les place dans la localisation de la version, dans l'ordre des fichiers. Les tailles acceptées sont 2853×2007 ou 2007×2853 (écran intérieur, déplié) et 2034×1398 ou 1398×2034 (écran extérieur) ; les autres tailles sont refusées avant tout téléversement. Avec `--replace`, les captures iPhone Duo existantes de chaque locale sont d'abord supprimées.

Le dossier peut aussi contenir des aperçus de l'application pour l'iPhone Duo (`.mp4`, `.m4v` ou `.mov`) : 1920×886 ou 886×1920, de 15 à 30 secondes à 23–30 i/s, avec une piste audio. Ils sont ajoutés après les aperçus existants de la localisation ; avec `--replace`, ceux-ci sont d'abord supprimés. Les captures et les aperçus sont remplacés séparément, et seulement si le dossier contient des fichiers de ce type.

Si un fichier échoue encore après les nouvelles tentatives, `media upload` le retente une fois à la fin de l'exécution (il le replace s'il a été envoyé, sinon il l'envoie de nouveau), puis remet les captures ou aperçus iPhone Duo de cette localisation dans l'ordre des fichiers. `media verify` les liste avec leur nom de fichier et leur état de traitement ; avec le dossier de médias, il signale aussi les localisations dont les fichiers ou leur ordre diffèrent du dossier. Un ensemble qui contient les fichiers du dossier dans un autre ordre est remis dans l'ordre des fichiers après votre confirmation, sans rien téléverser de nouveau ; si les fichiers diffèrent, relancez `media upload` avec `--replace`. `media download` enregistre les captures sous leur propre nom de fichier, et `media prune` ne les supprime jamais.

### En-tête de la page produit et résultats de recherche {#header-and-search-results}

Deux autres dossiers sont téléversés via la bibliothèque de ressources. Chacun contient une image ou une vidéo par localisation, qui n'est liée à aucune classe d'appareil : la version l'affiche sur tous les appareils (iPhone, iPad, iPhone Duo), et les deux fonctionnent pour les versions de toutes les plateformes.

- `PRODUCT_PAGE_HEADER` : l'image ou la vidéo en haut de la page produit. Un PNG en 3840×1646 ou 5244×2950, ou une vidéo en 3840×1646 de 5 à 30 secondes à 30 ou 60 i/s.
- `APP_STORE_SEARCH_RESULTS` : affichée avec l'application dans les résultats de recherche de l'App Store. Un JPG ou PNG au format 3:2, de 1920×1280 à 3840×2560, ou un PNG en 5244×2950 ; ou une vidéo au format 3:2 dans la même plage de tailles, de 5 à 30 secondes à 30 ou 60 i/s.

Un téléversement remplace l'image ou la vidéo actuelle de la localisation, avec ou sans `--replace` ; l'ancienne n'est supprimée qu'une fois la nouvelle téléversée. Une nouvelle vidéo reste en traitement quelques minutes, ce que `media verify` indique. `media download` enregistre les images ; App Store Connect ne fournit pas de lien de téléchargement pour ces vidéos.

Les pages produit personnalisées acceptent les mêmes fichiers avec `product-pages media upload` et `--display-type PRODUCT_PAGE_HEADER`, `APP_STORE_SEARCH_RESULTS` ou `APP_IPHONE_DUO`.

## Concevoir les images App Store {#designing-app-store-images}

`ascelerate screenshot setup-prompt --design` affiche des instructions pour qu'un agent de codage IA construise un générateur de designs : une petite application web dans le dossier `app-store-screenshots/` du projet, qui transforme les captures encadrées (`ascelerate screenshot frame`) en images App Store de style publicitaire avec des titres dans chaque langue, et les exporte dans l'arborescence attendue par `media upload` :

```
export/en-US/APP_IPHONE_67/01_hero.png
export/en-US/APP_IPAD_PRO_3GEN_129/01_hero.png
export/de-DE/APP_IPHONE_67/01_hero.png
```

```bash
ascelerate apps media upload <bundle-id> export --platform ios --replace
```

Le skill [app-store-screenshots](https://github.com/keremerkan/ascelerate/tree/main/skills/app-store-screenshots) (`npx skills add keremerkan/ascelerate`) renvoie les agents vers les mêmes instructions.

## Vérifier et retenter les médias bloqués

Parfois, des captures d'écran ou des aperçus restent bloqués en « traitement » après le téléversement. Utilisez `media verify` pour vérifier le statut et éventuellement retenter les éléments bloqués :

```bash
# Vérifier le statut de toutes les captures d'écran et aperçus
ascelerate apps media verify <bundle-id>

# Vérifier une version spécifique
ascelerate apps media verify <bundle-id> --version 2.1.0

# Retenter les éléments bloqués en utilisant les fichiers locaux du dossier de médias
ascelerate apps media verify <bundle-id> media/
```

Sans argument dossier, la commande affiche un rapport de statut en lecture seule. Les ensembles dont tous les éléments sont complets affichent une ligne compacte ; les ensembles avec des éléments bloqués s'étendent pour montrer chaque fichier et son état. Avec un argument dossier, elle propose de retenter les éléments bloqués en les supprimant et en les re-téléversant depuis les fichiers locaux correspondants, en préservant l'ordre de position d'origine. Le fichier d'un élément bloqué est celui qui porte son nom (ou le nom donné par `media download`), ou celui qui se trouve à sa position si l'ensemble et le dossier contiennent autant de fichiers. Un élément sans correspondance claire est signalé et laissé tel quel.

Une capture compte aussi comme bloquée quand elle apparaît complète mais que son placement dans la bibliothèque de ressources est encore en traitement. App Review refuse une version dans cet état (« Asset is being processed »), et une nouvelle tentative avec le dossier téléverse de nouveau cette capture.

## Purger les ensembles obsolètes

`--replace` lors du téléversement ne modifie que les ensembles correspondant à un dossier local -- les ensembles côté serveur pour des tailles d'écran que vous ne fournissez plus conservent leurs captures d'écran obsolètes. `media prune` supprime les ensembles sans dossier local correspondant (locale/type d'affichage), après les avoir listés avec le nombre d'éléments et demandé confirmation :

```bash
ascelerate apps media prune <bundle-id> media/
ascelerate apps media prune <bundle-id> media/ --version 2.1.0 --platform ios
```

Les langues sans dossier local, ou sans dossier pour un type d'affichage de la plateforme de la version, sont entièrement ignorées : la commande ne nettoie que les langues que le dossier gère. Le dossier d'un type d'affichage compte même s'il est vide, donc un dossier vide conserve son jeu. Avec `--dry-run`, elle liste ce qu'elle supprimerait.

## Retirer des images de la bibliothèque de ressources

`media remove` retire de la version un type d'élément de la bibliothèque de ressources : l'image ou la vidéo `PRODUCT_PAGE_HEADER` ou `APP_STORE_SEARCH_RESULTS`, ou les captures `APP_IPHONE_DUO` (`--previews` pour ses aperçus). La commande agit sur les localisations indiquées avec `--locale` ou sur toutes, et liste ce qu'elle a trouvé avant de demander confirmation :

```bash
ascelerate apps media remove <bundle-id> PRODUCT_PAGE_HEADER --locale en-US
ascelerate apps media remove <bundle-id> APP_STORE_SEARCH_RESULTS
ascelerate apps media remove <bundle-id> APP_IPHONE_DUO --locale en-US,tr --version 2.1.0
ascelerate apps media remove <bundle-id> APP_IPHONE_DUO --previews --locale en-US
```

## Nettoyer la bibliothèque de ressources

Chaque application a une bibliothèque de ressources qui contient ses images et vidéos téléversées, et les versions les partagent : les captures d'une nouvelle version sont les images de la version précédente, et les anciennes versions conservent les leurs. Une image reste donc utilisée tant qu'une version (ancienne comprise), une page produit personnalisée ou un événement la place. Quand ascelerate retire un placement (`media remove`, `media upload --replace` ou le remplacement d'une image d'en-tête ou de résultats de recherche), il supprime aussi l'image ou la vidéo si plus rien ne l'utilise et qu'elle n'est jamais passée par l'App Review.

Des téléversements antérieurs peuvent malgré tout avoir laissé des images et vidéos inutilisées dans la bibliothèque. `media library` compte les images et vidéos et liste celles qui sont inutilisées ; avec `--delete-unused`, il les supprime après confirmation :

```bash
ascelerate apps media library <bundle-id>
ascelerate apps media library <bundle-id> --delete-unused
ascelerate apps media library <bundle-id> --only APP_IPHONE_DUO --delete-unused
```

`--only` limite la liste aux images qui correspondent aux types indiqués, d'après la spécification de la bibliothèque de ressources pour laquelle chaque image a été envoyée : `PRODUCT_PAGE_HEADER`, `APP_STORE_SEARCH_RESULTS`, `APP_IPHONE_DUO`, un type d'affichage de captures comme `APP_IPHONE_67` (les tailles viennent d'App Store Connect) ou `UNFINISHED_UPLOADS` pour les téléversements dont le fichier n'est jamais arrivé. La bibliothèque peut ainsi être nettoyée type d'appareil par type d'appareil. Les images de moins d'une heure sont toujours conservées, car un téléversement en cours peut être sur le point de les placer, et une exécution qui atteint la limite horaire de l'API d'App Store Connect s'arrête et vous invite à la relancer plus tard.

Les images passées par l'App Review ne sont jamais supprimées, qu'elles soient placées ou non, et chaque image est revérifiée juste avant sa suppression.
