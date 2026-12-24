# PostgreSQL Build Dockerfile
# Builds PostgreSQL from source for Linux platforms
#
# Usage:
#   docker buildx build --platform linux/amd64 \
#     --build-arg SOURCE_VERSION=17.7 \
#     --build-arg FULL_VERSION=17.7.0 \
#     --output type=local,dest=./downloads \
#     -f builds/postgresql/Dockerfile .
#
# Build time: ~15-30 minutes depending on platform and resources

# SOURCE_VERSION is 2-part (e.g., 18.1) for downloading PostgreSQL source
# FULL_VERSION is 3-part (e.g., 18.1.0) for artifact naming and metadata
ARG SOURCE_VERSION=17.7
ARG FULL_VERSION=17.7.0

# =============================================================================
# Stage 1: Builder
# =============================================================================
FROM ubuntu:22.04 AS builder

ARG SOURCE_VERSION
ARG FULL_VERSION
ARG TARGETARCH

# Avoid interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Install build dependencies
# PostgreSQL requires fewer dependencies than MariaDB
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    curl \
    flex \
    bison \
    libreadline-dev \
    libssl-dev \
    zlib1g-dev \
    libxml2-dev \
    libxslt1-dev \
    libicu-dev \
    uuid-dev \
    pkg-config \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# Download PostgreSQL source
# Source tarballs use 2-part versions at ftp.postgresql.org/pub/source/v{SOURCE_VERSION}/
RUN curl -fsSL "https://ftp.postgresql.org/pub/source/v${SOURCE_VERSION}/postgresql-${SOURCE_VERSION}.tar.gz" \
    -o postgresql.tar.gz \
    && tar -xzf postgresql.tar.gz \
    && rm postgresql.tar.gz \
    && mv postgresql-${SOURCE_VERSION} postgresql-src

WORKDIR /build/postgresql-src

# Configure PostgreSQL build
# - Enable SSL for encrypted connections
# - Enable readline for psql history/editing
# - Enable XML support for XML functions
# - Enable ICU for internationalization
# - Enable UUID (e2fs/libuuid) so contrib builds the uuid-ossp extension
# - Use $ORIGIN-relative RPATH for relocatable binaries (not hardcoded /opt/postgresql/lib)
RUN ./configure \
    --prefix=/opt/postgresql \
    --with-openssl \
    --with-readline \
    --with-libxml \
    --with-libxslt \
    --with-icu \
    --with-uuid=e2fs \
    --without-systemd \
    LDFLAGS="-Wl,-rpath,'\$\$ORIGIN/../lib'"

# Build PostgreSQL
RUN make -j$(nproc)

# Install to /opt/postgresql
RUN make install

# Build and install contrib modules (pg_stat_statements, etc.)
RUN cd contrib && make -j$(nproc) && make install

# pg_cron ships inside the standard build for the versions and platforms that
# builds/postgresql/pg-cron.sh scopes in. That script is the only copy of the
# pinned source, checksum and expected files.
COPY builds/postgresql/pg-cron.sh /build/pg-cron.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    PG_CRON=$(bash /build/pg-cron.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$PG_CRON" = "yes" ]; then \
      bash /build/pg-cron.sh install /opt/postgresql/bin/pg_config /build; \
    fi

# pgvector ships inside the standard build for the versions and platforms that
# builds/postgresql/pgvector.sh scopes in. That script is the only copy of the
# pinned source, checksum and expected files.
COPY builds/postgresql/pgvector.sh /build/pgvector.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    PGVECTOR=$(bash /build/pgvector.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$PGVECTOR" = "yes" ]; then \
      bash /build/pgvector.sh install /opt/postgresql/bin/pg_config /build; \
    fi

# PostGIS (core only) ships inside the standard build for the versions and
# platforms that builds/postgresql/postgis.sh scopes in. That script is the only
# copy of the pinned sources and checksums (PostGIS, GEOS, PROJ, the GMP source
# package), the configure flags and the expected files. It runs after
# PostgreSQL is fully installed and only adds files: it builds GEOS and PROJ in
# /opt/postgis-deps (never copied into the archive), installs PostGIS into
# /opt/postgresql, copies the runtime libraries it needs into lib/ and PROJ's
# data (share/proj/proj.db) into share/proj/, and writes licenses/ and
# SOURCES.txt. The packager stage below rewrites every lib/ RPATH to $ORIGIN.
COPY builds/postgresql/postgis.sh /build/postgis.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    POSTGIS=$(bash /build/postgis.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$POSTGIS" = "yes" ]; then \
      bash /build/postgis.sh install /opt/postgresql/bin/pg_config /build/postgis /build/postgresql-src; \
    fi

# =============================================================================
# Stage 2: Package
# =============================================================================
FROM ubuntu:22.04 AS packager

ARG FULL_VERSION
ARG TARGETARCH

# Install minimal runtime dependencies for verification + patchelf for RPATH fixing
RUN apt-get update && apt-get install -y --no-install-recommends \
    libssl3 \
    libreadline8 \
    libxml2 \
    libxslt1.1 \
    libicu70 \
    zlib1g \
    libuuid1 \
    patchelf \
    binutils \
    file \
    && rm -rf /var/lib/apt/lists/*

# Copy built PostgreSQL
COPY --from=builder /opt/postgresql /opt/postgresql

WORKDIR /opt/postgresql

# Libraries whose SONAME differs between distributions: keep the links and the
# files from this image. libxslt comes along because a system libxslt can load a
# different libxml2 into the same process. OpenSSL, zlib, liblzma, readline and
# libuuid keep one SONAME everywhere, so they stay with the system.
RUN set -eu; \
    for lib in libicui18n.so.70 libicuuc.so.70 libicudata.so.70 \
        libxml2.so.2 libxslt.so.1; do \
        for dir in /usr/lib/*-linux-gnu /lib/*-linux-gnu; do \
            if [ -e "$dir/$lib" ]; then cp -a "$dir/$lib"* lib/; break; fi; \
        done; \
        test -e "lib/$lib"; \
    done; \
    for entry in icu:libicu70 libxml2:libxml2 libxslt:libxslt1.1; do \
        install -Dm644 "/usr/share/doc/${entry#*:}/copyright" "licenses/${entry%%:*}/copyright"; \
    done

# Fix RPATH on all ELF binaries to use $ORIGIN-relative paths
# This ensures binaries find their bundled libraries regardless of install location
RUN find /opt/postgresql/bin -type f -executable | while read bin; do \
        if file "$bin" | grep -q "ELF"; then \
            patchelf --set-rpath '$ORIGIN/../lib' "$bin" 2>/dev/null || true; \
        fi; \
    done && \
    find /opt/postgresql/lib -name "*.so*" -type f | while read lib; do \
        if file "$lib" | grep -q "ELF"; then \
            patchelf --set-rpath '$ORIGIN' "$lib" 2>/dev/null || true; \
        fi; \
    done

# The system copies in the packager would otherwise hide missing links in lib/.
RUN set -eu; \
    resolved="$(ldd bin/postgres lib/pgxml.so)"; \
    for lib in libicui18n.so.70 libicuuc.so.70 libicudata.so.70 \
        libxml2.so.2 libxslt.so.1; do \
        paths="$(echo "$resolved" | awk -v name="$lib" '$1 == name {print $3}' | sort -u)"; \
        test -n "$paths"; \
        for path in $paths; do \
            test "$(realpath -e "$path")" = "$(realpath -e "lib/$lib")"; \
        done; \
    done

# Map Docker TARGETARCH to hostdb platform naming
# Use FULL_VERSION (3-part) for metadata
RUN PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    printf '{\n  "name": "postgresql",\n  "version": "%s",\n  "platform": "%s",\n  "source": "source-build",\n  "sourceUrl": "https://ftp.postgresql.org/",\n  "rehosted_by": "hostdb",\n  "rehosted_at": "%s"\n}\n' \
        "${FULL_VERSION}" "${PLATFORM}" "$(date -Iseconds)" \
        > /opt/postgresql/.hostdb-metadata.json

# Verify key binaries exist
RUN test -f /opt/postgresql/bin/postgres \
    && test -f /opt/postgresql/bin/psql \
    && test -f /opt/postgresql/bin/pg_dump \
    && test -f /opt/postgresql/bin/initdb \
    && echo "Build verification passed"

# Verify contrib modules are installed
RUN test -f /opt/postgresql/lib/pg_stat_statements.so \
    && echo "Contrib modules verification passed"

# Verify uuid-ossp is present (requires --with-uuid=e2fs at configure time)
# Without this the extension silently goes missing and CREATE EXTENSION "uuid-ossp" fails
RUN test -f /opt/postgresql/lib/uuid-ossp.so \
    && test -f /opt/postgresql/share/extension/uuid-ossp.control \
    && echo "uuid-ossp verification passed"

# Verify pg_cron wherever pg-cron.sh scopes it in, before exporting the artifact.
COPY builds/postgresql/pg-cron.sh /tmp/pg-cron.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    PG_CRON=$(bash /tmp/pg-cron.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$PG_CRON" = "yes" ]; then \
      bash /tmp/pg-cron.sh verify /opt/postgresql; \
    fi; \
    rm /tmp/pg-cron.sh

# Verify pgvector wherever pgvector.sh scopes it in, before exporting the artifact.
COPY builds/postgresql/pgvector.sh /tmp/pgvector.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    PGVECTOR=$(bash /tmp/pgvector.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$PGVECTOR" = "yes" ]; then \
      bash /tmp/pgvector.sh verify /opt/postgresql; \
    fi; \
    rm /tmp/pgvector.sh

# Verify PostGIS wherever postgis.sh scopes it in, after the RPATH rewrite and
# the metadata file exist: capability files, licenses, every bundled library
# resolving inside /opt/postgresql/lib, and no raster, topology or GDAL.
COPY builds/postgresql/postgis.sh /tmp/postgis.sh
RUN set -e; \
    PLATFORM="linux-x64"; \
    if [ "$TARGETARCH" = "arm64" ]; then PLATFORM="linux-arm64"; fi; \
    POSTGIS=$(bash /tmp/postgis.sh applies "$FULL_VERSION" "$PLATFORM"); \
    if [ "$POSTGIS" = "yes" ]; then \
      bash /tmp/postgis.sh verify /opt/postgresql; \
    fi; \
    rm /tmp/postgis.sh

# =============================================================================
# Stage 3: Export (scratch image for minimal output)
# =============================================================================
FROM scratch AS export

COPY --from=packager /opt/postgresql /postgresql
