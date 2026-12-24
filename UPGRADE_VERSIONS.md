# Version Upgrade Tracker

Last audited: 2026-03-11

Last updated: 2026-09-17 (MariaDB lines checked off; not a full re-audit)

## Frozen engines

No new versions are planned for **CockroachDB** (25.4.2) or **SurrealDB** (2.3.2). SpinDB no longer actively tests them in new releases, so do not add versions during an upgrade sweep. Every published binary and registry entry stays available, and the manual release workflows stay in place.

## Prioritized Upgrade Plan

Ordered by impact. Work through top-to-bottom.

### Tier 1 — Security + Critical Fixes

- [ ] **PostgreSQL 15.15→15.17, 16.11→16.13, 17.7→17.9, 18.1→18.3** — Quarterly security/bugfix release. Most popular engine, 2 patches behind across all 4 lines. Patch bumps only (sources.json + databases.yml).
- [x] **Valkey 8.0.x** - done 2026-12-17 (hostdb 0.52.0): the 8 and 8.0 aliases select 8.0.14, the December 2026 security patch.
- [x] **Redis 8.4.x** - done 2026-12-17 (hostdb 0.52.0): 8.4.10 by exact version on Linux and macOS (no Windows package upstream); the 8 and 8.4 aliases still select 8.4.5.

### Tier 2 — High Impact, Low Effort

- [x] **SQLite** - done 2026-12-17 (hostdb 0.52.0): 3.55.0 is the 3 default, fixing the 3.54.0 CVEs.
- [ ] **DuckDB 1.4.3 → 1.5.0** — Hot engine, rapidly growing user base. New minor release (March 9, 2026). Also patch 1.4.3 → 1.4.4 in existing line.
- [x] **MariaDB 10.11.x, 11.4.x, 11.8.x** - done 2026-09-17 (hostdb 0.43.0), now at 10.11.19 / 11.4.13 / 11.8.9, the Aug 2026 quarterly maintenance patches.

### Tier 3 — New Major Versions

- [x] **Meilisearch** - done 2026-12-17 (hostdb 0.52.0): 1.57.0 by exact version; 1.58+ needs GLIBC 2.39, above the 2.35 floor.

### Tier 4 — Can Wait

- [x] **Valkey 9.0.x** - done 2026-12-17 (hostdb 0.52.0): the 9 and 9.0 aliases select 9.0.9; 9.2.2 added by exact version.
- [ ] **MongoDB 8.0.17 → 8.0.19** — Patch bump
- [ ] **TigerBeetle 0.16.70 → 0.16.76** — Patch bump
- [ ] **ClickHouse 26.1.x / 26.2.x** — Two new major releases since 25.12
- [ ] **Qdrant 1.16.3 → 1.17.0** — New minor release
- [ ] **QuestDB 9.2.3 → 9.3.3** — New minor release
- [ ] **Weaviate 1.35.7 → 1.36.4** — New minor release
- [ ] **Valkey 8.1.6** — New minor line (not yet hosted)
- [x] **Redis 8.12** - done 2026-12-17 (hostdb 0.52.0): 8.12.2 by exact version on all platforms.
- [x] **MariaDB 12.x / 13.x** - done 2026-09-17 (hostdb 0.43.0): 12.3.3 added as the newest LTS line and 13.0.2 as the current GA rolling release.

---

## Reference Sections

### Past EOL Versions

- [x] **MySQL 8.0.40, 9.1.0, 9.5.0** — Already deprecated in hostdb
- [ ] **MySQL 8.0** — EOL April 2026 (imminent). Already deprecated.
- [ ] **Redis 7.4.7** — EOL Nov 30, 2026 (~8.5 months). Consider deprecating once 8.x is stable.
- [x] **FerretDB 1.24.2** — v1 line kept for backwards compatibility. **No action needed.**
- [ ] **MongoDB 7.0.28** — EOL Aug 2027 (~17 months). Not urgent.
- [ ] **PostgreSQL 15.x** — EOL Nov 2027 (~20 months). Not urgent.
- [ ] **MariaDB 10.11.x** — EOL Feb 2028. Not urgent.

### Redundant Versions

- [x] **MySQL** — 8.0, 9.1, 9.5 already deprecated. Only 8.4 (LTS) + 9.6 (Innovation). **Done.**
- [x] **PostgreSQL 15, 16, 17, 18** — Each has a 5-year lifecycle. Users need to match production. **Justified.**
- [x] **Valkey 8.0 + 9.0** — Different major versions. **Justified.**
- [x] **Redis 7.4 + 8.4** — Different major versions. 7.4 approaching EOL. **No action yet.**
- [ ] **MariaDB 11.4 + 11.8** — Both 11.x, but both are LTS with different support windows. Keeping both is justified.
- [ ] **MongoDB 8.0 + 8.2** — Both 8.x. Consider whether both are needed once 8.2 is fully adopted.
- [x] **FerretDB 1.24 + 2.7** — v1 kept for backwards compatibility. **Justified.**

### PostgreSQL Details

| Line | Current | Latest | Status | Action |
|------|---------|--------|--------|--------|
| 15 | 15.15.0 | **15.17.0** | 2 patches behind | Update — quarterly security/bugfix release |
| 16 | 16.11.0 | **16.13.0** | 2 patches behind | Update — quarterly security/bugfix release |
| 17 | 17.7.0 | **17.9.0** | 2 patches behind | Update — quarterly security/bugfix release |
| 18 | 18.1.0 | **18.3.0** | 2 patches behind | Update — quarterly security/bugfix release |

PostgreSQL releases quarterly security updates (Feb, May, Aug, Nov). All four lines are 2 patches behind the Feb 2026 release. These should be updated together.

**PostgreSQL-DocumentDB**: 17-0.107.0 — up to date (tied to FerretDB 2.7.0).

---

## Version Check URLs

| Database | Check URL |
|----------|-----------|
| ClickHouse | https://github.com/ClickHouse/ClickHouse/releases |
| CockroachDB | https://github.com/cockroachdb/cockroach/releases |
| CouchDB | https://github.com/apache/couchdb/releases |
| DuckDB | https://github.com/duckdb/duckdb/releases |
| FerretDB | https://github.com/FerretDB/FerretDB/releases |
| InfluxDB | https://github.com/influxdata/influxdb/releases |
| MariaDB | https://mariadb.org/mariadb/all-releases/ |
| Meilisearch | https://github.com/meilisearch/meilisearch/releases |
| MongoDB | https://www.mongodb.com/docs/manual/release-notes/ |
| MySQL | https://dev.mysql.com/downloads/mysql/ |
| PostgreSQL | https://www.postgresql.org/docs/release/ |
| PostgreSQL-DocumentDB | https://github.com/FerretDB/documentdb/releases |
| Qdrant | https://github.com/qdrant/qdrant/releases |
| QuestDB | https://github.com/questdb/questdb/releases |
| Redis | https://github.com/redis/redis/releases |
| SQLite | https://sqlite.org/changes.html |
| SurrealDB | https://github.com/surrealdb/surrealdb/releases |
| TigerBeetle | https://github.com/tigerbeetle/tigerbeetle/releases |
| TypeDB | https://github.com/typedb/typedb/releases |
| Valkey | https://github.com/valkey-io/valkey/releases |
| Weaviate | https://github.com/weaviate/weaviate/releases |
