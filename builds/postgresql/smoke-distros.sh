#!/usr/bin/env bash
# Start the extracted archive on a distribution image with nothing installed
# into it, so a library the archive should bundle cannot come from the build
# image. Run as an unprivileged user with no network.
#
# Usage: smoke-distros.sh <postgresql-root>
set -euo pipefail

PG_ROOT="${1:?Usage: smoke-distros.sh <postgresql-root>}"
unset LD_LIBRARY_PATH
export PATH="$PG_ROOT/bin:$PATH"
DATA_DIR=$(mktemp -d /tmp/pg-distro.XXXXXX)
export PGHOST="$DATA_DIR" PGPORT=55434 PGUSER=postgres PGDATABASE=postgres

(. /etc/os-release && echo "system: ${PRETTY_NAME}")
postgres --version

# What this image does not provide. Reported before the start, so a failure
# names the library.
MISSING=$(find "$PG_ROOT/bin" "$PG_ROOT/lib" -type f \( -perm -u+x -o -name '*.so*' \) \
  -exec ldd {} + 2>/dev/null | grep 'not found' | sort | uniq -c || true)
echo "libraries not found: ${MISSING:-none}"

initdb -D "$DATA_DIR/data" -U postgres --auth=trust --no-locale \
  --encoding=UTF8 >/dev/null
trap 'pg_ctl -D "$DATA_DIR/data" -m immediate stop >/dev/null || true' EXIT
pg_ctl -D "$DATA_DIR/data" -l "$DATA_DIR/log" -w \
  -o "-c listen_addresses='' -k $DATA_DIR" start >/dev/null ||
  { cat "$DATA_DIR/log" >&2; exit 1; }

# psql needs readline, which minimal images leave out. Skipped by name only.
if ! psql --version >/dev/null 2>&1; then
  if [ "${REQUIRE_QUERIES:-}" = 1 ]; then
    echo "FAIL: psql cannot start here: $(psql --version 2>&1 | head -1)" >&2
    exit 1
  fi
  echo "SKIP: queries, because psql cannot start here: $(psql --version 2>&1 | head -1)"
  echo "ok: server started"
  exit 0
fi
query() { psql -X -v ON_ERROR_STOP=1 -Atqc "$1"; }
expect() {
  [ "$2" = "$3" ] || { echo "FAIL: $1: expected '$3', got '$2'" >&2; exit 1; }
  echo "ok: $1"
}
expect 'server answers' "$(query 'SELECT 1')" 1
expect 'XML (libxml2)' "$(query "SELECT xpath('/a/b/text()', '<a><b>x</b></a>'::xml)")" '{x}'
expect 'ICU collation' "$(query "SELECT 'a' < 'B' COLLATE \"en-x-icu\"")" t
query 'CREATE EXTENSION xml2'
expect 'XSLT (libxslt)' "$(query "SELECT xslt_process('<a>x</a>', '<xsl:stylesheet version=\"1.0\" xmlns:xsl=\"http://www.w3.org/1999/XSL/Transform\"><xsl:output method=\"text\"/><xsl:template match=\"/\"><xsl:value-of select=\"a\"/></xsl:template></xsl:stylesheet>')")" x
query 'CREATE EXTENSION "uuid-ossp"'
expect 'uuid-ossp' "$(query 'SELECT length(uuid_generate_v4()::text)')" 36
if [ -f "$PG_ROOT/lib/postgis-3.so" ]; then
  query 'CREATE EXTENSION postgis'
  expect 'PostGIS' "$(query "SELECT ST_AsText(ST_GeomFromGML('<gml:Point xmlns:gml=\"http://www.opengis.net/gml\"><gml:coordinates>1,2</gml:coordinates></gml:Point>'))")" 'POINT(1 2)'
fi
