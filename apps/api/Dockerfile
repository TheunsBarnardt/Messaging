# Multi-stage build for the apps/api Phoenix release.
#
# Stage 1: builder — installs deps, compiles, builds a release.
# Stage 2: runner  — minimal Debian base with the release artifact only.
#
# Base images pinned to specific Elixir/OTP versions matching the project
# .tool-versions to avoid surprises in CI.

ARG ELIXIR_VERSION=1.16.2
ARG OTP_VERSION=26.2.5
ARG DEBIAN_VERSION=bookworm-20240612-slim

# -----------------------------------------------------------------------------
# Stage 1: builder
# -----------------------------------------------------------------------------
FROM hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION} AS builder

ENV MIX_ENV=prod \
    LANG=C.UTF-8

RUN apt-get update -y \
 && apt-get install -y --no-install-recommends build-essential git \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN mix local.hex --force && mix local.rebar --force

COPY mix.exs mix.lock ./
COPY config config
RUN mix deps.get --only prod
RUN mix deps.compile

COPY priv priv
COPY lib lib

RUN mix compile
RUN mix release

# -----------------------------------------------------------------------------
# Stage 2: runner
# -----------------------------------------------------------------------------
FROM debian:${DEBIAN_VERSION} AS runner

ENV LANG=C.UTF-8 \
    HOME=/app \
    REPLACE_OS_VARS=true \
    PORT=4000

RUN apt-get update -y \
 && apt-get install -y --no-install-recommends \
        ca-certificates libstdc++6 openssl libncurses6 locales tini \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --create-home --shell /bin/bash app

WORKDIR /app
USER app

COPY --from=builder --chown=app:app /app/_build/prod/rel/messaging ./

EXPOSE 4000

# tini handles PID 1 + signal forwarding for clean ECS shutdowns.
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["bin/messaging", "start"]
