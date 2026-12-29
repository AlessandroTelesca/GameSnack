# Heroic - Epic, GOG, Amazon and sideloaded games

`backend/adapters/heroic.sh` reads Heroic's JSON files and its image cache.
Entries are `heroic:<runner>:<app>`, with runner `legendary`, `gog`, `nile` or `sideload`.

## How it works

- **One installation is read.** The native configuration wins if `heroic` is on `PATH` or there is no Flatpak one, so that a native directory left behind does not win over a Flatpak install.
- **Launcher:** `flatpak run com.heroicgameslauncher.hgl` if the configuration read is the Flatpak one, else `heroic` if on `PATH`, else `xdg-open`, each with a `heroic://launch?appName=...&runner=...` URL.
- **What is installed** comes from the `installed.json` files (and `sideload_apps/library.json`). The library caches only add titles and art, because their `is_installed` can be out of date.
- DLCs and `gog-redist` are left out; so is an app name with unexpected characters.
- An installed-games file (`installed.json`, `third-party-installed.json`, `sideload_apps/library.json`) that is not valid fails the adapter. A game without a title is skipped, but if that is because its library cache is not valid, the adapter fails, so the previous entries are kept.
- Times come from `store/timestamp.json`. Heroic reads dots in an app name as nesting, so both forms are looked up. An invalid `timestamp.json` only warns: no times.
- **Art** is never downloaded. A URL is looked up in `images-cache/<SHA-256 of the URL>`, for Epic also with the size suffixes Heroic requests; the largest there wins. `file://` and absolute paths are used directly. A wide image equal to the cover is not used as hero.
- The alias `heroic:<app>` lets a [shortcut](non-steam-shortcuts.md) match without naming the runner.

## Using it

`GAMESNACK_HEROIC_CONFIG` names Heroic's configuration directory.

Tests: `tests/launchers/heroic.test.sh`, `tests/launchers/scan.test.sh`.

## Related links

- [Scanning](scanning.md), [launching](launching.md), [online artwork](online-artwork.md)
