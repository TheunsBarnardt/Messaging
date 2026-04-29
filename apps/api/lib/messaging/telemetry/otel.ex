defmodule Messaging.Telemetry.Otel do
  @moduledoc """
  OpenTelemetry setup (Phase 14).

  This module is intentionally inert until the OTel dependencies are
  fetched (see commented block in `mix.exs`). When the deps land, the
  application supervisor calls `setup/0`, which registers the Phoenix
  + Ecto handlers and points the OTLP exporter at `OTEL_EXPORTER_OTLP_ENDPOINT`.

  The reason it's staged like this: the OTel hex packages pull NIFs
  that are non-trivial to build on Windows. The Phase 14 commit lays
  down the wiring so a CI environment with the right toolchain can
  uncomment the deps and ship the tracing change with no further code
  changes.

  Trace coverage we want once enabled:
    - Every Phoenix request (Plug span via `OpentelemetryPhoenix`)
    - Every Phoenix Channel join / handle_in
    - Every Repo query (`OpentelemetryEcto.setup`)
    - Custom spans inside `Messaging.Conversations.broadcast/2`,
      `Messaging.Push.dispatch/2`, `Messaging.Calls.start/3` — the
      hot paths whose latency we care most about.

  Resource attributes:
    - `service.name`        = "messaging-api"
    - `service.version`     = `Application.spec(:messaging, :vsn)`
    - `deployment.environment` = `Config.config_env()`
  """

  require Logger

  @spec setup() :: :ok
  def setup do
    if otel_loaded?() do
      apply(:opentelemetry_phoenix, :setup, [[adapter: :bandit]])
      apply(:opentelemetry_ecto, :setup, [[:messaging, :repo]])
      Logger.info("[otel] phoenix + ecto handlers attached")
    else
      Logger.debug("[otel] dependencies not loaded — tracing disabled")
    end

    :ok
  end

  defp otel_loaded? do
    Code.ensure_loaded?(:opentelemetry_phoenix) and
      Code.ensure_loaded?(:opentelemetry_ecto)
  end
end
