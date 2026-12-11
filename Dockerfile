# Build supercronic from source for the target platform (cross-compiled natively on the build platform)
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.24@sha256:73ccbb50bd7aee45389a12248d61e76f144a841429551fd6208201b535b09868 AS supercronic-builder
ARG TARGETOS
ARG TARGETARCH
ARG TARGETVARIANT

# renovate: datasource=github-tags depName=aptible/supercronic
ARG SUPERCRONIC_VERSION=v0.2.52

ADD https://github.com/aptible/supercronic.git#${SUPERCRONIC_VERSION} /src
WORKDIR /src

RUN <<EOT
    set -e
    export CGO_ENABLED=0 GOOS="${TARGETOS}" GOARCH="${TARGETARCH}"
    if [ "${TARGETARCH}" = "arm" ]; then
      export GOARM="${TARGETVARIANT#v}"
    fi
    go build -trimpath -ldflags="-s -w -X 'main.Version=${SUPERCRONIC_VERSION}'" -o /out/supercronic .
EOT

FROM python:3.15.3-alpine3.24@sha256:315e3e6a49546e67c43efebfa20a946677288ac700f2361a1726d04ed202a18c
LABEL maintainer="Salvoxia <salvoxia@blindfish.info>"
ARG TARGETPLATFORM

ENV CRONTAB_DIR=/script/cron \
    IS_DOCKER=1

COPY --from=supercronic-builder /out/supercronic /usr/local/bin/supercronic
COPY immich_auto_album.py requirements.txt docker/immich_auto_album.sh docker/setup_cron.sh docker/util.sh /script/

# gcc and musl-dev are required for building requirements for regex python module
RUN <<EOT
    set -e
    if [ "$TARGETPLATFORM" = "linux/arm/v7" ]; then
      apk add --no-cache gcc musl-dev
    fi
    apk add --no-cache tini
    pip install --no-cache-dir -r /script/requirements.txt
    chmod +x /script/setup_cron.sh /script/immich_auto_album.sh
    rm -rf /tmp/* /var/tmp/* /var/cache/apk/* /var/cache/distfiles/*
    [ "$TARGETPLATFORM" = "linux/arm/v7" ] && apk del gcc musl-dev
    # Prepare crontab
    mkdir $CRONTAB_DIR
    chmod 0777 $CRONTAB_DIR
EOT

WORKDIR /script

USER 1000:1000

ENTRYPOINT ["tini", "-s", "-g", "--", "/script/setup_cron.sh"]
