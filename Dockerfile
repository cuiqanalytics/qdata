# qdata, containerized. No binary lives in this repo — the image fetches the same Linux
# release tarball install.sh does, so `docker build` works from a clean checkout.
# To build from a local release archive instead (the release workflow's linux-x86_64 artifact):
#   docker build --build-arg QDATA_TARBALL=dist/qdata-cli-linux-x86_64.tar.gz -t qdata .
FROM debian:trixie-slim AS fetch
ARG QDATA_TARBALL=
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*
COPY ${QDATA_TARBALL:-VERSION} /tmp/local-src
RUN if [ -n "${QDATA_TARBALL}" ]; then tar xzf /tmp/local-src -C /opt; \
    else curl -fsSL --retry 3 --retry-delay 2 https://github.com/cuiqanalytics/qdata/releases/latest/download/qdata-cli-linux-x86_64.tar.gz \
         | tar xz -C /opt; fi \
    && mv /opt/qdata-cli-linux-x86_64 /opt/qdata

# The binary is dynamically linked against glibc (static glibc breaks vduckdb's dlopen() of
# libduckdb), so this image's glibc must be >= the release build machine's. Releases are built
# on Ubuntu 22.04 (glibc 2.35) by the release workflow; bump this if that ever moves past trixie.
FROM debian:trixie-slim
LABEL org.opencontainers.image.source="https://github.com/cuiqanalytics/qdata"
# ca-certificates: https sources and scrape steps verify TLS against the system store.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# qdata finds libduckdb and extensions/ next to itself; SQLite is linked in.
COPY --from=fetch /opt/qdata /usr/local/lib/qdata
RUN chmod +x /usr/local/lib/qdata/qdata && chmod -R a+rX /usr/local/lib/qdata
ENV PATH="/usr/local/lib/qdata:${PATH}"
ENV HOME=/home/qdata
RUN mkdir -p "$HOME" && chmod 1777 "$HOME"

# Pipelines live in the caller's working directory, which they mount here:
#   docker run --rm -v "$PWD:/work" ghcr.io/cuiqanalytics/qdata run sql
# Own the output files:  --user "$(id -u):$(id -g)"
# Pro license:           -v ~/.cuiq:/home/qdata/.cuiq:ro
# Scheduler + API:       docker run -d -p 5000:5000 -v "$PWD:/work" ghcr.io/cuiqanalytics/qdata scheduler 0.0.0.0 5000
WORKDIR /work
EXPOSE 5000
ENTRYPOINT ["qdata"]
