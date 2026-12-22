---
sidebar_position: 4
title: Screenshots & Previews
---

# Screenshots & App Previews

## Download

```bash
ascelerate apps media download <bundle-id>
ascelerate apps media download <bundle-id> --folder my-media/ --version 2.1.0
ascelerate apps media download <bundle-id> --locale en-US,tr
ascelerate apps media download <bundle-id> --folder my-media/ --clean
```

Downloads to `<bundle-id>-media/` by default, using the same folder structure expected by upload.

`--locale` limits the download to the given locales (e.g. `--locale en-US,tr`). iPhone Duo screenshots and header and search results images are saved too.

A folder that already holds files is asked about first: merge into it (the files that aren't part of the download stay), clean it, use another folder, or cancel. Cleaning (`--clean`) deletes those other files, after listing them and asking, and only once everything has been downloaded. With `--yes` the command merges, and cleans only with `--clean`. The home folder, the current folder and Git repositories are never cleaned.

## Upload

```bash
# Upload from a folder
ascelerate apps media upload <bundle-id> media/

# Upload from an archive (zip, tar, tar.gz supported)
ascelerate apps media upload <bundle-id> screenshots.zip

# Upload to a specific version (add --platform for universal-purchase apps)
ascelerate apps media upload <bundle-id> media/ --version 2.1.0
ascelerate apps media upload <bundle-id> media/ --version 2.1.0 --platform macos

# Replace existing media in matching sets before uploading
ascelerate apps media upload <bundle-id> media/ --replace

# Interactive mode: pick a folder or archive from the current directory
ascelerate apps media upload <bundle-id>
```

When the folder argument is omitted, the command lists all subdirectories and archive files in the current directory as a numbered picker. Archives (zip, tar, tar.gz) are extracted automatically before upload.

Each file's line starts with its position in the run (`[57/203]`). In a terminal, the line also shows how much of the file has been uploaded while it's being sent.

## Folder structure

Organize your media folder with locale and display type subfolders:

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

- **Level 1:** Locale (e.g. `en-US`, `de-DE`, `ja`)
- **Level 2:** Display type folder name (see table below)
- **Level 3:** Media files — images (`.png`, `.jpg`, `.jpeg`) become screenshots, videos (`.mp4`, `.mov`) become app previews
- Files are uploaded in alphabetical order by filename
- Unsupported files are skipped with a warning

## Display types

App Store Connect requires **`APP_IPHONE_67`** screenshots for iPhone apps and **`APP_IPAD_PRO_3GEN_129`** screenshots for iPad apps. All other display types are optional.

| Folder name | Device | Screenshots | Previews |
|---|---|---|---|
| `APP_IPHONE_67` | iPhone 6.7" (iPhone 17 Pro Max, 16 Pro Max, 15 Pro Max) | **Required** | Yes |
| `APP_IPAD_PRO_3GEN_129` | iPad Pro 12.9" (3rd gen+) | **Required** | Yes |

<details>
<summary>All optional display types</summary>

| Folder name | Device | Screenshots | Previews |
|---|---|---|---|
| `APP_IPHONE_61` | iPhone 6.1" (iPhone 17 Pro, 16 Pro, 15 Pro) | Yes | Yes |
| `APP_IPHONE_65` | iPhone 6.5" (iPhone 11 Pro Max, XS Max) | Yes | Yes |
| `APP_IPHONE_58` | iPhone 5.8" (iPhone 11 Pro, X, XS) | Yes | Yes |
| `APP_IPHONE_55` | iPhone 5.5" (iPhone 8 Plus, 7 Plus, 6s Plus) | Yes | Yes |
| `APP_IPHONE_47` | iPhone 4.7" (iPhone SE 3rd gen, 8, 7, 6s) | Yes | Yes |
| `APP_IPHONE_40` | iPhone 4" (iPhone SE 1st gen, 5s, 5c) | Yes | Yes |
| `APP_IPHONE_35` | iPhone 3.5" (iPhone 4s and earlier) | Yes | Yes |
| `APP_IPHONE_DUO` | iPhone Duo (see [below](#iphone-duo)) | Yes | No |
| `PRODUCT_PAGE_HEADER` | Product page header (see [below](#header-and-search-results)) | Yes | No |
| `APP_STORE_SEARCH_RESULTS` | App Store search results (see [below](#header-and-search-results)) | Yes | No |
| `APP_IPAD_PRO_3GEN_11` | iPad Pro 11" | Yes | Yes |
| `APP_IPAD_PRO_129` | iPad Pro 12.9" (1st/2nd gen) | Yes | Yes |
| `APP_IPAD_105` | iPad 10.5" (iPad Air 3rd gen, iPad Pro 10.5") | Yes | Yes |
| `APP_IPAD_97` | iPad 9.7" (iPad 6th gen and earlier) | Yes | Yes |
| `APP_DESKTOP` | Mac | Yes | Yes |
| `APP_APPLE_TV` | Apple TV | Yes | Yes |
| `APP_APPLE_VISION_PRO` | Apple Vision Pro | Yes | Yes |
| `APP_WATCH_ULTRA` | Apple Watch Ultra | Yes | No |
| `APP_WATCH_SERIES_10` | Apple Watch Series 10 | Yes | No |
| `APP_WATCH_SERIES_7` | Apple Watch Series 7 | Yes | No |
| `APP_WATCH_SERIES_4` | Apple Watch Series 4 | Yes | No |
| `APP_WATCH_SERIES_3` | Apple Watch Series 3 | Yes | No |
| `IMESSAGE_APP_IPHONE_67` | iMessage iPhone 6.7" | Yes | No |
| `IMESSAGE_APP_IPHONE_61` | iMessage iPhone 6.1" | Yes | No |
| `IMESSAGE_APP_IPHONE_65` | iMessage iPhone 6.5" | Yes | No |
| `IMESSAGE_APP_IPHONE_58` | iMessage iPhone 5.8" | Yes | No |
| `IMESSAGE_APP_IPHONE_55` | iMessage iPhone 5.5" | Yes | No |
| `IMESSAGE_APP_IPHONE_47` | iMessage iPhone 4.7" | Yes | No |
| `IMESSAGE_APP_IPHONE_40` | iMessage iPhone 4" | Yes | No |
| `IMESSAGE_APP_IPAD_PRO_3GEN_129` | iMessage iPad Pro 12.9" (3rd gen+) | Yes | No |
| `IMESSAGE_APP_IPAD_PRO_3GEN_11` | iMessage iPad Pro 11" | Yes | No |
| `IMESSAGE_APP_IPAD_PRO_129` | iMessage iPad Pro 12.9" (1st/2nd gen) | Yes | No |
| `IMESSAGE_APP_IPAD_105` | iMessage iPad 10.5" | Yes | No |
| `IMESSAGE_APP_IPAD_97` | iMessage iPad 9.7" | Yes | No |

</details>

:::note
Watch and iMessage display types support screenshots only — video files in those folders are skipped with a warning. With `--replace`, each matching set ends up holding exactly the folder's files: screenshots and previews already uploaded stay as they are (recognized by their checksum, whatever their file name), the set's other items are deleted, only new or changed files are uploaded, and the set is put in the folder's order. A rerun with nothing changed uploads nothing, and renaming files to move them only reorders the set. iPhone Duo, header and search results images go through the asset library and are replaced whole.
:::

### iPhone Duo

App Store Connect has no screenshot set for iPhone Duo. ascelerate uploads the files in an `APP_IPHONE_DUO` folder to the app's asset library and places them on the version localization, in file order. Accepted sizes are 2853×2007 or 2007×2853 (inner display, unfolded) and 2034×1398 or 1398×2034 (cover display); other sizes are rejected before anything is uploaded. With `--replace`, each locale's existing iPhone Duo screenshots are removed first.

The folder can also hold iPhone Duo app previews (`.mp4`, `.m4v` or `.mov`): 1920×886 or 886×1920, 15–30 seconds at 23–30 fps, with an audio track. They're added after the locale's existing previews; with `--replace`, those are removed first. Screenshots and previews are replaced separately, and only when the folder has files of that kind.

If a file still fails after retries, `media upload` tries that file once more at the end of the run (placing it again if it was uploaded, uploading it again otherwise) and then puts the locale's iPhone Duo screenshots or previews in file order. `media verify` lists them with their file names and processing state; given the media folder, it also flags locales whose files or order differ from the folder. A set holding the folder's files in another order is put in file order after you confirm, without uploading anything again; for other files, run `media upload` with `--replace`. `media download` saves the screenshots under their own file names, and `media prune` never deletes them.

### Product page header and search results {#header-and-search-results}

Two more folders upload through the asset library. Each holds one image or video per locale, which isn't tied to a device class: the version shows it on every device (iPhone, iPad, iPhone Duo), and they work for every platform's versions.

- `PRODUCT_PAGE_HEADER`: the image or video at the top of the product page. A PNG at 3840×1646 or 5244×2950, or a 3840×1646 video of 5–30 seconds at 30 or 60 fps.
- `APP_STORE_SEARCH_RESULTS`: shown with the app in App Store search results. A JPG or PNG at 3:2, from 1920×1280 to 3840×2560, or a 5244×2950 PNG; or a 3:2 video in the same size range, 5–30 seconds at 30 or 60 fps.

Uploading replaces the locale's current image or video, with or without `--replace`; the old one is removed only after the new one has been uploaded. A new video stays in processing for a few minutes, which `media verify` shows. `media download` saves the images; App Store Connect gives no download link for these videos.

Custom product pages take the same files through `product-pages media upload` with `--display-type PRODUCT_PAGE_HEADER`, `APP_STORE_SEARCH_RESULTS` or `APP_IPHONE_DUO`.

## Designing App Store images {#designing-app-store-images}

`ascelerate screenshot setup-prompt --design` prints instructions for an AI coding agent to build a design generator: a small web app in the project's `app-store-screenshots/` folder that turns framed screenshots (`ascelerate screenshot frame`) into ad-style App Store images with headlines in every language, and exports them in the layout `media upload` takes:

```
export/en-US/APP_IPHONE_67/01_hero.png
export/en-US/APP_IPAD_PRO_3GEN_129/01_hero.png
export/de-DE/APP_IPHONE_67/01_hero.png
```

```bash
ascelerate apps media upload <bundle-id> export --platform ios --replace
```

The [app-store-screenshots](https://github.com/keremerkan/ascelerate/tree/main/skills/app-store-screenshots) skill (`npx skills add keremerkan/ascelerate`) points agents to the same instructions.

## Verify and retry stuck media

Sometimes screenshots or previews get stuck in "processing" after upload. Use `media verify` to check the status and optionally retry stuck items:

```bash
# Check status of all screenshots and previews
ascelerate apps media verify <bundle-id>

# Check a specific version
ascelerate apps media verify <bundle-id> --version 2.1.0

# Retry stuck items using local files from the media folder
ascelerate apps media verify <bundle-id> media/
```

Without a folder argument, the command shows a read-only status report. Sets where all items are complete show a compact one-liner; sets with stuck items expand to show each file and its state. With a folder argument, it prompts to retry stuck items by deleting them and re-uploading from the matching local files, preserving the original position order. A stuck item's file is the one with its name (or the name `media download` gave it), or the one at its position when the set and the folder hold equally many files. An item without a clear match is named and left as it is.

A screenshot also counts as stuck when it reads complete but its asset library placement is still processing. App Review refuses a version in that state ("Asset is being processed"), and retrying with the folder uploads that screenshot again.

## Prune stale sets

`--replace` on upload only changes sets that match a local folder — server sets for screen sizes you no longer ship keep their outdated screenshots. `media prune` deletes the sets with no matching local locale/display-type folder, after listing them with asset counts and confirming:

```bash
ascelerate apps media prune <bundle-id> media/
ascelerate apps media prune <bundle-id> media/ --version 2.1.0 --platform ios
```

Locales without a local folder, or without one for a display type of the version's platform, are skipped entirely: the command only prunes within locales the folder manages. A display type's folder counts even when it's empty, so an empty folder keeps its set. With `--dry-run` it lists what it would delete.

## Remove asset library images

`media remove` takes one kind of asset library item off the version: the `PRODUCT_PAGE_HEADER` or `APP_STORE_SEARCH_RESULTS` image or video, or `APP_IPHONE_DUO` screenshots (`--previews` for its app previews). It works on the locales given with `--locale` or on all of them, and lists what it found before asking:

```bash
ascelerate apps media remove <bundle-id> PRODUCT_PAGE_HEADER --locale en-US
ascelerate apps media remove <bundle-id> APP_STORE_SEARCH_RESULTS
ascelerate apps media remove <bundle-id> APP_IPHONE_DUO --locale en-US,tr --version 2.1.0
ascelerate apps media remove <bundle-id> APP_IPHONE_DUO --previews --locale en-US
```

## Clean up the asset library

Every app has an asset library holding its uploaded images and videos, and versions share them: a new version's screenshots are the previous version's images, and old versions keep theirs. An image or video therefore stays in use as long as any version (old ones included), custom product page or event places it. When ascelerate removes a placement (`media remove`, `media upload --replace`, or replacing a header or search results image), it also deletes the image or video if nothing uses it any more and it never went through App Review.

Earlier uploads can still have left unused images and videos in the library. `media library` counts the images and videos and lists the unused ones; with `--delete-unused` it deletes them after asking:

```bash
ascelerate apps media library <bundle-id>
ascelerate apps media library <bundle-id> --delete-unused
ascelerate apps media library <bundle-id> --only APP_IPHONE_DUO --delete-unused
```

`--only` narrows the list to images that fit the given kinds, judged by the asset library spec each image was uploaded for: `PRODUCT_PAGE_HEADER`, `APP_STORE_SEARCH_RESULTS`, `APP_IPHONE_DUO`, a screenshot display type such as `APP_IPHONE_67` (the specs come from App Store Connect), or `UNFINISHED_UPLOADS` for uploads whose file never arrived. That way the library can be cleaned one device type at a time. Images less than an hour old are always kept, since an upload running at the same time may be about to place them, and a run that reaches App Store Connect's hourly API limit stops and tells you to run it again later.

Images and videos that went through App Review are never deleted, whether placed or not, and each one is checked again right before it is deleted.
