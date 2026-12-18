---
sidebar_position: 6
title: In-App Purchases
---

# In-App Purchases

## List

```bash
ascelerate iap list <bundle-id>
ascelerate iap list <bundle-id> --type consumable --state approved
```

Filter values are case-insensitive. Types: `CONSUMABLE`, `NON_CONSUMABLE`, `NON_RENEWING_SUBSCRIPTION`. States: `APPROVED`, `MISSING_METADATA`, `READY_TO_SUBMIT`, `WAITING_FOR_REVIEW`, `IN_REVIEW`, etc.

## Details

```bash
ascelerate iap info <bundle-id> <product-id>
```

`iap list` and `iap info` accept `--json` for machine-readable output ([conventions](../guides/automation.md#json-output)); `info` reports the missing-pricing warning as a `hasPricing` boolean.

## Promoted purchases

Promote in-app purchases or subscriptions on your App Store product page. They appear in display order.

```bash
ascelerate iap promoted list <bundle-id>
ascelerate iap promoted add <bundle-id> <product-id> --visible-for-all true --enabled true
ascelerate iap promoted reorder <bundle-id> com.example.a,com.example.b
ascelerate iap promoted toggle <bundle-id> <product-id> --enabled false
ascelerate iap promoted remove <bundle-id> <product-id>
```

`reorder` takes product identifiers in the desired order; any you omit are kept and appended after the ones you list.

## Create, update, and delete

```bash
ascelerate iap create <bundle-id> --name "100 Coins" --product-id <product-id> --type CONSUMABLE
ascelerate iap update <bundle-id> <product-id> --name "100 Gold Coins"
ascelerate iap delete <bundle-id> <product-id>
```

## Submit for review

```bash
ascelerate iap submit <bundle-id> <product-id>
```

A product can be submitted whenever it has a pending version: any version in Prepare for Submission, Ready for Review, or a rejected state. This includes approved products with edits since their last approval. Without a pending version the command stops before making any request. `iap info` shows the pending version when there is one.

## Localizations

```bash
ascelerate iap localizations view <bundle-id> <product-id>
ascelerate iap localizations export <bundle-id> <product-id>
ascelerate iap localizations import <bundle-id> <product-id> --file iap-de.json
```

The import command creates missing locales automatically with confirmation, so you can add new languages without visiting App Store Connect.

## Pricing

`iap pricing` reads and writes the price schedule. The schedule has a single base territory — the territory Apple uses to auto-equalize prices in every other territory — plus zero or more per-territory manual overrides.

```bash
# Show the current price schedule (warns if none is set yet)
ascelerate iap pricing show <bundle-id> <product-id>

# List all price tiers available in a territory
ascelerate iap pricing tiers <bundle-id> <product-id> --territory USA
```

`pricing show` accepts `--json` — it emits the base territory plus every price with its territory and currency.

### Set the base territory price

```bash
ascelerate iap pricing set <bundle-id> <product-id> --price 4.99
ascelerate iap pricing set <bundle-id> <product-id> --price 4.99 --base-territory GBR
ascelerate iap pricing set <bundle-id> <product-id> --price 5.99 --start-date 2027-03-01
```

With `--start-date` (YYYY-MM-DD, after today) the new base price starts that day and the current one applies until then; a product's first price and a new base territory apply now. Prices set by hand in other territories, and planned or temporary prices, stay as they are; `pricing show` lists planned changes, and the confirmation lists any planned or temporary price the change ends.

`--base-territory` defaults to the existing base territory (or USA on a brand-new schedule). When the schedule has per-territory manual overrides, `set` shows an interactive menu offering to revert any of them to auto-equalize from the new base. To wipe all overrides without the prompt, pass `--remove-all-overrides`.

### Per-territory overrides

```bash
# Add or update a manual override
ascelerate iap pricing override <bundle-id> <product-id> --price 5.99 --territory FRA

# Drop the override (territory reverts to auto-equalize from base)
ascelerate iap pricing remove <bundle-id> <product-id> --territory FRA
```

`override` and `remove` take `--start-date` too: the territory's current price applies until that day.

`override` and `remove` only operate on non-base territories. To change the base territory's price, use `set`.

When an IAP has no price schedule, `iap info` and `iap pricing show` both surface a warning, and the `apps review preflight` command flags it as a blocker for submission.

### Copy prices between products

```bash
# Export the schedule (base territory + every manual price) to JSON
ascelerate iap pricing export <bundle-id> <product-id> --output prices.json

# Apply it to another IAP — in the same app or a different one
ascelerate iap pricing import <other-bundle-id> <other-product-id> --file prices.json
```

The import also replaces planned prices (they're listed before you confirm). With `--start-date` the file's prices start that day and today's apply until then.

The file stores customer prices keyed by territory code. On import, each price is matched against the *target* product's own tiers by customer price, so the same file works across products and apps. Import replaces the schedule wholesale: territories not listed in the file revert to auto-equalize, and if the current schedule already matches the file the command is a no-op. Transient App Store Connect errors (HTTP 429/5xx) are retried automatically.

Every price that isn't one of the target's tiers is listed at once, with its nearest tiers, and nothing is sent; with `--snap`, each such price takes the nearest tier instead (the cheaper when two are as close), and the snapped prices are listed before you confirm. Prices must be plain numbers, such as `4.99` (or `4,99` with a decimal comma); anything else (`1,300`, `1e2`, `-1`) is refused when the file is read, with every such price named, before any request.

## Availability

Each IAP has its own territory availability, independent of the app's. By default an IAP inherits its app's territories; once you call `iap availability` with changes, the IAP has an explicit list.

```bash
# View current per-IAP territories
ascelerate iap availability <bundle-id> <product-id>

# Edit the territory list (wholesale POST replaces the full list)
ascelerate iap availability <bundle-id> <product-id> --add CHN,RUS
ascelerate iap availability <bundle-id> <product-id> --remove ITA
ascelerate iap availability <bundle-id> <product-id> --available-in-new-territories true

# Take it off sale, and sell it again
ascelerate iap availability <bundle-id> <product-id> --remove all
ascelerate iap availability <bundle-id> <product-id> --add all --available-in-new-territories true
```

`--add` and `--remove` on a product without a list of its own start from the app's territories, so the product keeps them.

`--remove all` (or `--remove-from-sale`) takes the product off sale, as **Remove from Sale** in App Store Connect does, and turns off new territories too, unless you pass `--available-in-new-territories true`. An approved product then reads Developer Removed from Sale, and `apps review submit` leaves it out, even with changes waiting for review. `--add all` sells it in the app's territories again. Removing the last territories by their codes is refused.

## Offer codes

Offer codes are redeemable codes that unlock a one-time discount on an IAP. They come in two flavors, managed under the same offer code resource:

- **One-time-use codes**: Apple generates N unique codes in a batch. Each can only be redeemed once. Codes are generated asynchronously.
- **Custom codes**: developer-supplied string (e.g. `PROMO2026`) redeemable N times.

```bash
# List all offer codes on an IAP
ascelerate iap offer-code list <bundle-id> <product-id>

# Show details + code batch counts for one offer code
ascelerate iap offer-code info <bundle-id> <product-id> <offer-code-id>

# Create an offer code with a discounted price (auto-equalized across all territories)
ascelerate iap offer-code create <bundle-id> <product-id> \
  --name "Launch Promo" \
  --eligibility NON_SPENDER,ACTIVE_SPENDER \
  --price 0.99 --territory USA --equalize-all-territories

# Activate or deactivate
ascelerate iap offer-code toggle <bundle-id> <product-id> <offer-code-id> --active false   # turning one off is for good

# Generate a batch of one-time-use codes (codes are generated asynchronously)
ascelerate iap offer-code gen-codes <bundle-id> <product-id> <offer-code-id> \
  --count 100 --expires 2026-12-31

# Fetch the actual code values after generation completes
ascelerate iap offer-code view-codes <one-time-use-batch-id> --output codes.txt

# Add a developer-supplied custom code
ascelerate iap offer-code add-custom-codes <bundle-id> <product-id> <offer-code-id> \
  --code PROMO2026 --count 1000 --expires 2026-12-31
```

Customer eligibilities for IAP offer codes: `NON_SPENDER`, `ACTIVE_SPENDER`, `CHURNED_SPENDER`.

## Promotional images

Upload promotional artwork shown alongside the IAP in the App Store.

```bash
ascelerate iap images list <bundle-id> <product-id>
ascelerate iap images upload <bundle-id> <product-id> ./hero.png
ascelerate iap images delete <bundle-id> <product-id> <image-id>
```

Uploads use Apple's 3-step flow: reserve with `fileSize` + `fileName`, PUT file chunks to presigned URLs, then PATCH with the file MD5 to commit. The CLI handles all three steps in a single `upload` call.

## App Review screenshot

Each IAP can have at most one App Review screenshot (shown to Apple's reviewers). Apple refuses a second one, so `upload` stops when the product has one: delete it first with `review-screenshot delete`.

```bash
ascelerate iap review-screenshot view <bundle-id> <product-id>
ascelerate iap review-screenshot upload <bundle-id> <product-id> ./review.png
ascelerate iap review-screenshot delete <bundle-id> <product-id>
```

## More options

Options the examples above don't show:

- `iap create|update` `--review-note`, `--family-sharable`: the note for App Review, and Family Sharing (it can't be turned off again once on)
- `iap localizations import` `--verbose`: show Apple's answers
- `iap availability` `--verbose`: show countries and regions by name
- `iap offer-code gen-codes` `--environment`: PRODUCTION (default) or SANDBOX
