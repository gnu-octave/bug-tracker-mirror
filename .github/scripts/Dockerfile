# Octave with the sqlite package, for the daily run
FROM ghcr.io/gnu-octave/octave:11.3.0
ADD --checksum=sha256:858854545bc57ddb2eff5267101959b50c7b5be134ccc694bdef148d6d5ce261 \
    https://github.com/gnu-octave/octave-sqlite/releases/download/v0.1.4-release/octave-sqlite-0.1.4.tar.gz \
    /opt/sqlite.tar.gz
RUN apt-get update \
    && apt-get install --yes --no-install-recommends libsqlite3-dev \
    && octave-cli --norc --eval "pkg install -global /opt/sqlite.tar.gz" \
    && octave-cli --norc --eval "pkg load sqlite; sqlite (':memory:', 'create');"
