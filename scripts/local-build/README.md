# Local build and updates

Builds Search from this fork and keeps it installed on this Mac, next to the
official Search, as **Search (J)** in `/Applications`.

## Setup (once)

```bash
scripts/local-build/install.sh
search-update
```

`install.sh` writes the settings to
`~/Library/Application Support/SearchBuilder/config`, puts the command at
`~/.local/bin/search-update`, and schedules it daily at 12:30. `search-update`
does the first build (about 6–7 minutes on an M-series Mac).

## What a run does

1. Fetches `main` of `JanFicko/Search` into its own clone
   (`~/Library/Application Support/SearchBuilder/repo`), never your working checkout.
2. Merges `main` of `driceroland/Search` (upstream) on top, locally only, never
   pushed. If that conflicts, it builds your branch alone and shows a notification.
3. Stops there if the code is the same as the last build. Otherwise it runs
   `./build.sh release` as a dev build (yellow icon) and renames it Search (J).
4. Swaps it into `/Applications`. A running copy keeps running and the new build
   is used the next time you open it.

## Everyday commands

```bash
search-update
```

```bash
search-update --force
```

```bash
search-update --status
```

Building your customisations from another branch, or changing the schedule:

```bash
scripts/local-build/install.sh --branch my-features --at 09:00
```

Other options: `--name "Search (J)"`, `--no-upstream`, `--no-schedule`,
`--mode replace` (install over `/Applications/Search.app`, losing the official
app's iCloud Sync and passkeys), `--uninstall`.

## Good to know

- It shares the bundle id `com.officecommun.search` with the official app, so
  both use the same settings, history, tabs and cookies. While both are open,
  a link clicked in another app may open in either.
- It is signed ad hoc, so iCloud Sync and passkeys are off in it, and Search's
  own updater leaves it alone (only this script updates it).
- The log is `~/Library/Application Support/SearchBuilder/update.log`.
