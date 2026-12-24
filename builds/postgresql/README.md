# PostgreSQL Builds

Build PostgreSQL from source for distribution via GitHub Releases.

## Platform Coverage

**All 5 platforms are fully supported for stable (GA) versions.** Prereleases
(alpha/beta/rc) build 4 platforms only - EDB does not publish Windows binaries
until the RC stage, so `win32-x64` is intentionally omitted for betas.

| Platform | Method | Runner | Build Time |
|----------|--------|--------|------------|
| linux-x64 | Docker source build | ubuntu-latest | ~15-25 min |
| linux-arm64 | Docker source build (QEMU) | ubuntu-latest | ~45-90 min |
| darwin-x64 | Native source build | macos-15-intel | ~20-40 min |
| darwin-arm64 | Native source build | macos-14 | ~15-30 min |
| win32-x64 | Official EDB binary | ubuntu-latest | ~2-5 min |

## Binary Sources

| Source | Platforms | Notes |
|--------|-----------|-------|
| Source Build (Docker) | linux-x64, linux-arm64 | Built from official source tarball |
| Source Build (Native macOS) | darwin-x64, darwin-arm64 | Built with Homebrew dependencies |
| EnterpriseDB (EDB) | win32-x64 | Official Windows binary ZIP |

### Source Builds (ftp.postgresql.org)

For Linux and macOS, we build PostgreSQL from source using the official tarballs:

**URL pattern:**
```
https://ftp.postgresql.org/pub/source/v{VERSION}/postgresql-{VERSION}.tar.gz
```

**Source-version mapping:** hostdb version strings are normalized to the
upstream tarball name before download:

- Stable: strip the trailing `.0` - `18.4.0` → `18.4` (tarball `postgresql-18.4.tar.gz`).
- Prerelease: `^{major}.0.0-(alpha|beta|rc).{n}$` → `{major}{type}{n}` - e.g.
  `19.0.0-beta.1` → `19beta1` (tarball `postgresql-19beta1.tar.gz`).

This mapping lives in both `build-local.sh` and the `Parse version for source
download` step of `.github/workflows/release-postgresql.yml`; keep them in sync.

**Features included:**
- SSL support (`--with-openssl`)
- Readline support (`--with-readline`)
- XML support (`--with-libxml`, `--with-libxslt`)
- ICU support (`--with-icu`)
- UUID support (`--with-uuid=e2fs`) - required for the `uuid-ossp` extension
- All contrib modules (pg_stat_statements, uuid-ossp, etc.)
- pg_cron 1.6.8 (checksum-pinned) in linux-x64 builds of PostgreSQL 18 and newer
- Core PostGIS (checksum-pinned, with GEOS, PROJ and `share/proj/proj.db`
  bundled) in linux-x64 builds of PostgreSQL 18 (PostGIS 3.6) and 19 (PostGIS
  3.7); see "PostGIS" below

**pg_cron is part of the standard build, not a separate artifact.**
`pg-cron.sh` is the one copy of the recipe: `applies <version> <platform>`
decides the scope, `install` builds the pinned source against the fresh
`pg_config`, and `verify` asserts the library, control file and install/upgrade
SQL. The Dockerfile (builder and packager stages), `build-local.sh` and the
release workflow all call it, so changing the scope or the pin is a one-file
edit. For every build it scopes in, the release workflow also runs
`smoke-pg-cron.sh` against the finished archive in an unprivileged,
network-isolated container before upload (real scheduled SQL, coexistence with
pg_stat_statements and uuid-ossp, restart persistence, no catch-up burst after a
stopped interval). The extension is inert until a server lists it in
`shared_preload_libraries`; spindb and Cloud own that configuration and the
scheduler lifecycle. pg_net is a separate feasibility effort and is not included.

Scope is linux-x64 only:

- **linux-arm64** builds 18.6.0 and 19.0.0-beta.3 from the same Dockerfile, so
  turning it on is a one-line scope change, but the smoke gate is timing-based
  (scheduled ticks, a 125 second stopped interval) and would run under QEMU
  emulation on the amd64 runner, and the 15/16/17 arm64 archives are Percona
  repacks that cannot carry it. Nothing that runs on arm64 needs it yet.
- **darwin** is built inline in the workflow and needs its own recipe:
  `PG_LDFLAGS="-undefined dynamic_lookup"` (see the documentdb build) plus the
  ad hoc re-signing loop extended to `lib/*.so`, since `install_name_tool`
  invalidates the signature and arm64 refuses to load unsigned modified code.
- **win32-x64** is the EDB binary and is never built here.

PostgreSQL 15, 16 and 17 are out of scope because Cloud does not offer them for
new databases; adding them is a change to `PG_CRON_MIN_MAJOR` plus a rebuild of
each archive.

Including pg_cron changes an existing version's archive, so an affected version
is rebuilt in place like the 2026-09-09 `uuid-ossp` rebuild: dispatch the
release workflow from an up-to-date `main` for that version and platform (the
upload step runs `upload-to-r2.ts --force`, which overwrites and purges the CDN),
then ship the new checksums in a hostdb patch release. Existing extracted copies
are never refreshed by spindb (it caches by directory), so shared binary stores
must be re-warmed. Never replace a shared library under a running PostgreSQL
process: move the old directory aside instead of overwriting it.

### Rebuilding an archive in place for pg_cron (operator steps)

Order matters. `upload-to-r2` and `update-releases` always check out `main`, and
`update-releases` regenerates `databases.json` and `releases.json` from it and
publishes both to R2, so a dispatch must never run while `main` lags `dev`. A
package version bump on `main` publishes to npm immediately, and every release
PR to `main` needs a bump to pass `version-check.yml`, so this takes two patch
releases: the first ships the code with unchanged checksums, the second ships
the rebuilt checksums.

1. Release the code change to `main` with a patch bump (0.44.1). Its npm
   snapshot carries the unchanged pre-rebuild checksums, which still match the
   live archives at that point. Confirm `main` has
   `builds/postgresql/pg-cron.sh` and the deprecated `-cron.1` entries.
2. Keep each current archive, under its own name, for comparison and rollback:
   `for v in 18.6.0 19.0.0-beta.3; do curl -fsSL -o "old-$v.tgz" "https://registry.layerbase.host/postgresql-$v/postgresql-$v-linux-x64.tar.gz"; done`
3. Dispatch from `main`, one version at a time:
   `gh workflow run release-postgresql.yml --repo robertjbass/hostdb --ref main -f version=18.6.0 -f platforms=linux-x64`
   and watch it (`gh run watch`). Always pass `-f platforms=linux-x64`: the
   default (`all`) rebuilds and swaps every platform of that version, including
   the re-signed darwin archives. It builds, runs the pg_cron smoke gate,
   merges the release's existing checksums, swaps only the linux-x64 asset,
   overwrites R2 with `--force` (CDN purge) and commits `releases.json` to
   `main`. Then repeat with `-f version=19.0.0-beta.3`.
4. Verify each version:
   - `git diff <pre-dispatch main>..origin/main -- releases.json` changes only
     that version's linux-x64 `sha256` and `size`.
   - Download the live URL to `new-<version>.tgz`; its sha256 matches
     `releases.json` and the release's `checksums.txt`.
   - `diff <(tar -tzf old-<version>.tgz | sort) <(tar -tzf new-<version>.tgz | sort)` adds exactly
     `lib/pg_cron.so`, `share/extension/pg_cron.control` and the eight
     `share/extension/pg_cron--*.sql` files, and removes nothing.
   - Extract both; `diff -rq` reports only `.hostdb-metadata.json`
     (`rehosted_at`) besides the added pg_cron files. The build has been
     byte-reproducible, so any other changed file is unexpected rebuild noise
     to explain before step 5.
5. Merge `main` into `dev`, bump `package.json` to the next patch (0.44.2) in a
   PR to `dev`, then release `dev` to `main`. `publish.yml` regenerates `releases.json`
   from the live releases, refuses on drift and publishes.
6. Downstream: bump the hostdb pin in spindb, then spindb in Cloud and Desktop,
   and re-warm every shared binary store: move the existing
   `postgresql-<version>-linux-x64` directory aside (never overwrite it under a
   running server), download the version again, confirm `lib/pg_cron.so`, and
   delete the moved copy once databases are proven up.

Rollback: the old archive has no `pg_cron.so`, and a server that lists
`pg_cron` in `shared_preload_libraries` refuses to start without it. Before any
server restarts on a restored archive, pause its pg_cron jobs and remove
`pg_cron` from `shared_preload_libraries` (leave the `cron` schema in place for
later recovery). Then put the matching kept archive back on its R2 key with
`pnpm tsx scripts/rehost-minimal-r2.ts --tag postgresql-<version> --file old-<version>.tgz --filename postgresql-<version>-linux-x64.tar.gz`
(without `--filename` the key comes from the local file name, so the upload
lands on `old-<version>.tgz` and the live archive is left unchanged). Run it
with `--dry-run` first: the script backs up the current object to
`_backup/<key>` only when no backup exists yet, so an older backup (for example
from the 2026-09-09 rebuild) may already be there; see
`REPLACE_BINARY_PLAYBOOK.md`. It purges the CDN. The GitHub release asset, its `checksums.txt`
and `releases.json` keep describing the rebuilt archive until they are restored
the same way the playbook describes.

The `18.6.0-cron.1` and `19.0.0-beta.3-cron.1` linux-x64 archives published in
hostdb 0.44.0 were the preview of this change. They are `deprecated: true`:
still resolvable and downloadable at their URLs so existing installs keep
working, but hidden from new-install pickers and from the release workflow's
version list. Each one is byte-identical to the pre-rebuild standard archive plus
the ten pg_cron files, apart from `.hostdb-metadata.json`, which is what the
in-place rebuild should produce too.

**`uuid-ossp` is load-bearing, not optional.** `contrib/uuid-ossp` only compiles
when `configure` ran with `--with-uuid=<lib>`; without it `make install` skips
the module silently and `CREATE EXTENSION "uuid-ossp"` fails at runtime with
`extension "uuid-ossp" is not available`. Supabase schema dumps and most app
migrations open with that statement, so a binary missing it breaks restores
partway through. Both the Dockerfile and the macOS workflow job now assert
`lib/uuid-ossp.so` (plus `share/extension/uuid-ossp.control` on Linux) exists
before publishing, and `build-local.sh` fails on the same check.

**Linux uses `e2fs` (libuuid, `uuid-dev` at build time, `libuuid1` at runtime);
macOS uses the same `e2fs` option** - the Apple SDK ships `uuid/uuid.h` and
`uuid_generate` lives in libSystem, so no extra Homebrew package is needed.

> **Note on `linux-arm64`:** the versions sourced from Percona tarballs rather
> than built here (`sources.json`: 17.11.0, 16.15.0, 15.19.0) already shipped
> `uuid-ossp`, because Percona configures it in. Only our own source builds were
> missing it, which is why the gap showed up on some platform/version pairs and
> not others.

### PostGIS (linux-x64, PostgreSQL 18 and 19)

`postgis.sh` is the one copy of the PostGIS recipe, the same pattern as
`pg-cron.sh`: `applies <version> <platform>` decides the scope, `pins <version>`
prints the component versions and the source-mirror tag, `fetch-sources`
downloads and sha256-checks every pinned tarball, `install` builds into the
fresh PostgreSQL, `verify` checks the finished tree and `manifest` lists every
path PostGIS owns. The Dockerfile (builder and packager stages),
`build-local.sh`, `smoke-postgis.sh` and the release workflow all call it, so a
pin or scope change is a one-file edit.

| PostgreSQL | PostGIS | GEOS | PROJ | Extra bundled runtime |
| --- | --- | --- | --- | --- |
| 18.x | 3.6.4 | 3.14.1 | 9.8.1 | json-c, protobuf-c, SQLite (Ubuntu 22.04) |
| 19.x | 3.7.0 (only line supporting 19) | 3.14.1 | 9.8.1 | the same; libgmp only if linked (see below) |

Scope and exclusions:

- **Core `postgis` only.** Configured `--without-raster --without-topology
  --without-sfcgal` (3.6 also `--without-address-standardizer
  --without-tiger`; 3.7 moved both to separate repositories), so there is no
  GDAL, topology, tiger geocoder, address_standardizer or SFCGAL. `verify`
  fails if any of their control files, modules or a `libgdal` is present.
- **linux-x64 only**, like pg_cron. Every Cloud box is x86_64; darwin and
  Windows come later for Desktop and the CLI.
- **A new major fails closed.** `applies` errors for an in-scope major with no
  PostGIS line (PostgreSQL 20), so a new major cannot ship without PostGIS by
  accident. At PostgreSQL 19 GA, replace `POSTGIS_37_VERSION` and
  `POSTGIS_37_SHA256` with the 3.7.0 final release; the 3.7 branch is
  otherwise the GA recipe.

How the archive is assembled (all inside `postgis.sh install`, after
PostgreSQL itself is installed, so the PostgreSQL files are untouched):

1. GEOS and PROJ are built from source into `/opt/postgis-deps`, which never
   reaches the archive. PROJ is built `-DENABLE_CURL=OFF -DENABLE_TIFF=OFF
   -DBUILD_TESTING=OFF`, so `ST_Transform` never fetches grids.
2. PostGIS is built against them and installed into `/opt/postgresql`
   (`lib/postgis-3.so`, `share/extension/postgis*`, `share/contrib/postgis-*`,
   and the `shp2pgsql`/`pgsql2shp` loaders).
3. Every library `postgis-3.so` needs that is not already a PostgreSQL
   dependency is copied into `lib/` under its soname, transitively; the
   packager stage's existing `$ORIGIN` RPATH rewrite then covers them.
4. PROJ's data directory is copied to `share/proj/` (it holds `proj.db`).
5. `licenses/` (PostgreSQL, PostGIS, GEOS, PROJ, json-c, protobuf-c, SQLite,
   and GMP for 3.7) and `SOURCES.txt` (each component's version, upstream URL,
   mirror URL and sha256) are written at the archive root.
6. The install refuses to finish if it removed or modified any pre-existing
   file, or added a path `manifest` does not name, so the manifest is exactly
   what the rebuild adds.

**How PROJ finds `proj.db` without `PROJ_DATA`.** PROJ searches, in order,
`PROJ_DATA`, then `../share/proj` relative to the directory of the loaded
`libproj.so` (found with `dladdr`), then its compiled-in data directory. The
archive puts `libproj.so.*` in `lib/` and the data in `share/proj/`, so the
second rule finds it wherever the archive is extracted, and the compiled-in
`/opt/postgis-deps/share/proj` never exists at runtime. `install` refuses a
PROJ build without `HAVE_LIBDL` (no `dladdr`), and the smoke gate proves the
lookup: it mounts the archive at `/relocated/postgresql` with `PROJ_DATA`,
`PROJ_LIB` and `LD_LIBRARY_PATH` unset and requires `postgis_full_version()`
to report `DATABASE_PATH=/relocated/postgresql/share/proj/proj.db`.

**The release gate.** For every build in scope the workflow runs `postgis.sh
verify` and `smoke-postgis.sh` (unprivileged, `--network none --read-only`):
extension availability, `postgis_full_version()` with the pinned GEOS and PROJ
and no GDAL, geometry and geography round trips, `ST_Transform(4326 -> 3857)`
and back, `ST_AsMVT`, `ST_GeomFromGeoJSON`, a GiST index that matches a
sequential scan, `pg_dump`/`pg_restore` of a geometry table, and a pg_cron job
that calls PostGIS from a background worker. Nothing is uploaded unless both
pass.

**Source availability.** PostGIS is GPL-2.0-or-later and GEOS LGPL-2.1, and
the registry distributes the archive to CLI and Desktop users, so the exact
source tarballs the build verified are mirrored before the archive is
published: the `mirror-postgis-sources` job publishes them as the
`sources-postgis-<postgis-version>` GitHub release and uploads them to
`https://registry.layerbase.host/sources-postgis-<postgis-version>/<file>`
(without `--force`; a published source is never replaced, and a re-run only
adds missing assets after checking existing ones byte for byte). `SOURCES.txt`
in each archive points there. `sources-` tags never enter `releases.json`
(`build-releases-json.ts` skips them) and `audit-r2-orphans.ts` never offers
them for deletion. For PostGIS 3.7 the Ubuntu GMP source package is mirrored
too, and `install` refuses a builder whose `libgmp10` differs from the pinned
source.

**GMP in PostGIS 3.7.** 3.7 configure requires libgmp, but only
`liblwgeom/topo/lwgeom_topo.c` uses it, and liblwgeom is linked statically.
Built `--without-topology` against PostgreSQL 19 (whose `LDFLAGS` carry
`-Wl,--as-needed`), `postgis-3.so` pulls in no GMP code and does not NEED
libgmp, so nothing GMP is bundled, licensed or listed in `SOURCES.txt`. The
check is on the binary, not the version: `install` and `verify` run `nm -D
--undefined-only` on `postgis-3.so` and every bundled library, and any object
with undefined `__gmp*` symbols must NEED libgmp and resolve it from the
archive's `lib/`, with the GMP licenses present.

### Dry run: proving a recipe on a branch

The release workflow has a `dry_run` input. A dry run builds, runs every smoke
gate and the release job's asset checks (`dry-run-checks`), and publishes
nothing: `mirror-postgis-sources`, `release`, `upload-to-r2` and
`update-releases` each carry `if: ${{ !inputs.dry_run }}`
(`tests/postgresql-postgis.test.ts` pins this). It is safe to dispatch from any
branch:

```bash
gh workflow run release-postgresql.yml --repo robertjbass/hostdb \
  --ref feat/postgis-linux-x64 -f version=18.6.0 -f platforms=linux-x64 -f dry_run=true
```

The built archives are kept as run artifacts for a day for inspection.

### Rebuilding an archive in place for PostGIS (operator steps)

The same procedure as "Rebuilding an archive in place for pg_cron" above,
with PostGIS paths. In short:

1. Release the code to `main` with a patch bump (0.44.3); its npm snapshot
   keeps the unchanged checksums, which still match the live archives.
2. Keep the current archives for comparison and rollback:
   `for v in 18.6.0 19.0.0-beta.3; do curl -fsSL -o "old-$v.tgz" "https://registry.layerbase.host/postgresql-$v/postgresql-$v-linux-x64.tar.gz"; done`
3. Optionally prove the build first with a dry run from `main` (`-f
   dry_run=true`). Then dispatch the real run, one version per dispatch,
   always with `-f platforms=linux-x64`:
   `gh workflow run release-postgresql.yml --repo robertjbass/hostdb --ref main -f version=18.6.0 -f platforms=linux-x64`
   and the same with `-f version=19.0.0-beta.3` (a separate go/no-go: if only
   the 19 beta fails, 18.6.0 ships alone and the beta keeps its current
   archive). Each run mirrors the sources, then swaps the linux-x64 asset,
   overwrites R2 with `--force` and commits `releases.json` to `main`.
4. Verify each version:
   - `releases.json` on `main` changes only that version's linux-x64 `sha256`
     and `size`; the live URL's sha256 matches it and `checksums.txt`.
   - `diff <(tar -tzf old-<v>.tgz | sort) <(tar -tzf new-<v>.tgz | sort)`
     adds only paths that `postgis.sh manifest` lists for the new tree
     (`lib/postgis-3.so`, `share/extension/postgis*`, `share/contrib/postgis-*`,
     the loaders, the bundled `lib/lib*.so.*`, `share/proj/`, `licenses/`,
     `SOURCES.txt`) and removes nothing.
   - Extract both; `diff -rq` reports nothing else changed except
     `.hostdb-metadata.json`. Any other changed file is a stop.
   - `https://registry.layerbase.host/sources-postgis-<postgis-version>/` serves
     every file `SOURCES.txt` names.
   - Update `PLATFORM_DIVERGENCES.md` from the listing of the published archive.
5. Ship the new checksums in the next patch release (0.44.4), exactly as step
   5 of the pg_cron procedure.
6. Downstream: Cloud refreshes every shared binary store (move the old
   directory aside, never overwrite it under a running server) and checks
   `lib/postgis-3.so` plus `share/proj/proj.db`.

Rollback: a database that ran `CREATE EXTENSION postgis` cannot start its
PostGIS functions or restore its dumps on the old archive. Restore the kept
archive only for versions where no database has enabled PostGIS, with the
`rehost-minimal-r2.ts` procedure described for pg_cron above. Leave the
`sources-postgis-*` release and objects in place.

### Rebuilding an archive in place for pgvector (operator steps)

`pgvector.sh` is the one copy of the pgvector recipe (`applies`, `install`,
`verify`), scoped to linux-x64 PostgreSQL 18 and 19. The in-place rebuild of
the published `18.7.0` and `19.0.0-rc.2` archives follows the PostGIS
procedure above, with these differences:

1. Release the code to `main` with a patch bump (0.48.3) and unchanged
   checksums.
2. Keep the current archives:
   `for v in 18.7.0 19.0.0-rc.2; do curl -fsSL -o "old-$v.tgz" "https://registry.layerbase.host/postgresql-$v/postgresql-$v-linux-x64.tar.gz"; done`
3. Dispatch from `main`, one version per dispatch, always with
   `-f platforms=linux-x64`, 18.7.0 first. Each run must pass the upstream
   pgvector regression suite (inside `install`) and `smoke-pgvector.sh`
   (vector, halfvec, sparsevec, a domain, an array, HNSW and IVFFlat indexes,
   RLS and a nearest-neighbor query surviving `pg_dump`/`pg_restore`).
4. Verify each version:
   - `releases.json` on `main` changes only that version's linux-x64 `sha256`
     and `size`; the live URL's sha256 matches it and `checksums.txt`.
   - The tar listing adds only `lib/vector.so`, `share/extension/vector*`,
     `include/server/extension/vector/*.h` and `share/licenses/pgvector/`,
     and removes nothing.
   - Extract both; `diff -rq` shows `.hostdb-metadata.json` and, because a
     full rebuild re-stamps PostGIS, `lib/postgis-3.so` and the PostGIS SQL
     files under `share/extension/` and `share/contrib/postgis-*`. Those must
     be byte-identical once every `YYYY-MM-DD HH:MM:SS` stamp and the 20-byte
     GNU build-id are masked. Any other changed file, including any core
     PostgreSQL file, is a stop.
5. Ship the new checksums in the next patch release (0.48.4) and update
   `PLATFORM_DIVERGENCES.md` from the published listing.
6. Downstream: Cloud refreshes each box's store with
   `refresh-shared-postgresql-binary.sh --expect pg_cron,postgis,vector`,
   which applies the same masked check and refuses to remove pgvector. A
   local SpinDB install keeps its cached copy until
   `spindb engines download postgresql <version> --refresh`.

Rollback is allowed only while no database on that version has run
`CREATE EXTENSION vector`; after that it is forward-fix only.

### EnterpriseDB Windows Binaries

Windows binaries are downloaded from EnterpriseDB's download portal. EDB uses non-predictable file IDs for downloads.

**To fetch current file IDs:**
```bash
pnpm edb:fileids              # Show available file IDs
pnpm edb:fileids -- --update  # Update sources.json with latest IDs
```

## Usage

```bash
# Local Docker build for Linux
./builds/postgresql/build-local.sh --version 17.7 --platform linux-x64

# Build linux-arm64 (requires QEMU or ARM host)
./builds/postgresql/build-local.sh --version 17.7 --platform linux-arm64

# Build without Docker cache
./builds/postgresql/build-local.sh --version 17.7 --no-cache

# Auto-cleanup extracted files after tarball creation
./builds/postgresql/build-local.sh --version 17.7 --cleanup
```

Note: macOS builds run natively on GitHub Actions runners (macos-14 for ARM64, macos-15-intel for x64).

## Output

Builds are saved to `./dist/`:

```
dist/
├── postgresql-17.7-linux-x64/
│   └── postgresql/           (extracted build)
└── postgresql-17.7-linux-x64.tar.gz  (final tarball)
```

Archives contain:
- PostgreSQL binaries in a `postgresql/` directory
- All contrib modules in `postgresql/lib/` and `postgresql/share/extension/`
- `.hostdb-metadata.json` with provenance information

## Supported Versions

| Version | Type | Notes |
|---------|------|-------|
| 19.0.0-beta.1 | Prerelease | PostgreSQL 19 Beta 1 (source `19beta1`); 4 platforms, no `win32-x64` (EDB betas start at RC). Not resolvable via bare major `19`. |
| 18.4 | Latest | PostgreSQL 18 |
| 17.10 | Current | PostgreSQL 17 |
| 16.14 | Supported | PostgreSQL 16 |
| 15.18 | Supported | PostgreSQL 15 |

## Platform Coverage Matrix

Stable versions ship all 5 platforms; the PG19 beta ships 4 (no `win32-x64`).

| Platform | 19.0.0-beta.1 | 18.4 | 17.10 | 16.14 | 15.18 | Method |
|----------|---------------|------|-------|-------|-------|--------|
| linux-x64 | ✅ | ✅ | ✅ | ✅ | ✅ | Docker source build |
| linux-arm64 | ✅ | ✅ | ✅ | ✅ | ✅ | Docker source build (QEMU) |
| darwin-x64 | ✅ | ✅ | ✅ | ✅ | ✅ | Native macOS build |
| darwin-arm64 | ✅ | ✅ | ✅ | ✅ | ✅ | Native macOS build |
| win32-x64 | ❌ | ✅ | ✅ | ✅ | ✅ | Official EDB binary (betas start at RC) |

## GitHub Actions

The release workflow builds all platforms in parallel:

1. Go to Actions → "Release PostgreSQL" → Run workflow
2. Select version and platforms (default: all)
3. Tick `dry_run` to build and smoke-test without publishing anything (see
   "Dry run: proving a recipe on a branch")
4. Click "Run workflow"

### Partial-platform re-releases

Picking a single platform (e.g. `linux-x64`) rebuilds and re-uploads only that
tarball. The release job merges the release's existing `checksums.txt` under the
freshly built one (`builds/common/merge-release-checksums.sh`), so the platforms
you did not rebuild keep their checksums and stay in `releases.json`.

Concurrency is per version (`release-postgresql-<version>`), so back-to-back
dispatches for different versions queue independently rather than evicting each
other - GitHub keeps only ONE pending run per concurrency group, so a shared
group silently cancelled every queued duplicate but the last. The
`update-releases` job carries its own repo-wide `hostdb-releases-manifest` group
because `releases.json` is a single shared file committed to `main` and pushed
to R2 and each run rebuilds the whole manifest. Dispatching the SAME version
twice still queues behind itself.

A group holds only one PENDING entry, so a third simultaneous manifest job would
be evicted - deliberately, because an evicted job leaves a version missing from
`releases.json`, which `publish.yml`'s drift gate catches before anything ships
and one `rebuild-releases.yml` dispatch repairs. The race it prevents silently
reverts an already-published version with nothing to catch it.

| Platform | Runner | Build Type |
|----------|--------|------------|
| linux-x64 | ubuntu-latest | Docker source build |
| linux-arm64 | ubuntu-latest | Docker source build (QEMU) |
| darwin-x64 | macos-15-intel | Native source build |
| darwin-arm64 | macos-14 | Native source build |
| win32-x64 | ubuntu-latest | Download EDB binary |

## Adding New Versions

1. Add version to `databases.json`:
   ```json
   "versions": { "19.0.0": true, "18.1.0": true, ... }
   ```

2. Fetch EDB file ID for Windows:
   ```bash
   pnpm edb:fileids -- --update
   ```

3. Sync workflow and populate checksums:
   ```bash
   pnpm prep
   ```

4. Commit changes and run the workflow

## Why Source Builds?

Previously, PostgreSQL binaries were sourced from [zonky.io embedded-postgres-binaries](https://github.com/zonkyio/embedded-postgres-binaries). We switched to source builds to address:

1. **Missing contrib modules**: zonky.io binaries didn't include pg_stat_statements and other contrib modules
2. **Dependency issues**: Runtime library incompatibilities on some platforms
3. **Reliability**: No dependency on third-party binary availability

## Build Dependencies

### Docker (Linux)

The Dockerfile installs these dependencies on Ubuntu 22.04:
- build-essential, flex, bison
- libreadline-dev, libssl-dev, zlib1g-dev
- libxml2-dev, libxslt1-dev, libicu-dev
- uuid-dev (required for `--with-uuid=e2fs` / the `uuid-ossp` extension)
- pkg-config

The packaging stage additionally installs `libuuid1`, the runtime library
`uuid-ossp.so` links against. It is present in the `ubuntu:24.04` runtime image
too, so no consumer change is needed.

The archive bundles ICU 70, libxml2 and libxslt, because other distributions
ship them under other library names. A security fix in one of them therefore
needs a rebuild. The system provides OpenSSL 3, zlib, liblzma, readline 8 and
libuuid. Distributions that moved to OpenSSL 4 need their OpenSSL 3 package:
`openssl-3` on Arch, `openssl3-libs` on Fedora. `smoke-distros.sh` starts each
Linux build made from source on Fedora, Debian and Ubuntu, and on Arch for
linux-x64.

### macOS (Native)

GitHub Actions installs via Homebrew:
- openssl@3, readline
- libxml2, libxslt
- icu4c, pkg-config

No Homebrew package is needed for `--with-uuid=e2fs` on macOS: the Xcode SDK
provides `uuid/uuid.h` and `uuid_generate` is in libSystem.

The macOS builds include the Xcode SDK fix for Xcode 16+ to prevent header conflicts.

## Related Links

- [PostgreSQL Downloads](https://www.postgresql.org/download/)
- [PostgreSQL FTP](https://ftp.postgresql.org/pub/source/)
- [EnterpriseDB Downloads](https://www.enterprisedb.com/downloads)
- [EDB Binary Archives](https://www.enterprisedb.com/download-postgresql-binaries)


## PostgreSQL 18.7 release candidate

PostgreSQL 18.7.0 passed all five platform dry-run builds in [run 43324002608](https://github.com/robertjbass/hostdb/actions/runs/43324002608), including Linux x64 PostGIS 3.6.4 and pg_cron runtime checks. The candidate retains the same PostgreSQL 18 build recipe and verified EDB Windows source. Archive validation runs inside the target-runtime smoke container.

This candidate excludes PostgreSQL 19 RC2 and PostGIS 3.7 changes. Publishing, registry snapshot regeneration from published artifacts, downstream package updates and default promotion remain separate approval gates. The major alias `18` remains `18.6.0`.


## PostgreSQL 19 RC2 publication

PostgreSQL 19.0.0-rc.2 is an opt-in prerelease for Linux and macOS on x64 and ARM64. Linux x64 bundles PostGIS 3.7.0 and pg_cron. Windows RC2 has no verified official package. This does not change the stable PostgreSQL default or authorize existing beta data directories to start under RC2.
