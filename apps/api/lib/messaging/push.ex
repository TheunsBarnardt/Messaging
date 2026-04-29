defmodule Messaging.Push do
  @moduledoc """
  Public API for the push-notifications subsystem.

  Notifications are intentionally minimal — server post-Phase 8 has no
  plaintext, so the payload only carries `sender_id`, `conversation_id`,
  `seq`, and `message_id`. The client uses this to (a) display a generic
  "New message" notification immediately and (b) trigger a sync that
  decrypts the actual content locally.

  Devices are registered per-token; re-registering bumps `last_seen_at`
  and clears any prior failure state.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Push.Device
  alias Messaging.Repo

  @stale_after_days 30
  @max_failures 5

  # ---------------------------------------------------------------------------
  # Device registration
  # ---------------------------------------------------------------------------

  @type platform :: :ios | :android | :web
  @type register_attrs :: %{
          required(:platform) => platform(),
          required(:push_token) => String.t(),
          optional(:app_version) => String.t(),
          optional(:device_model) => String.t()
        }

  @doc """
  Idempotently register a push token for a user. If the token is already
  registered (possibly to a different user — typical when a user signs out
  and someone else signs in on the same physical device), it's reassigned
  to the calling user.
  """
  @spec register(User.t(), register_attrs) :: {:ok, Device.t()} | {:error, term()}
  def register(%User{} = user, attrs) do
    push_token = Map.fetch!(attrs, :push_token)

    case Repo.get_by(Device, push_token: push_token) do
      nil ->
        %Device{}
        |> Device.register_changeset(Map.put(attrs, :user_id, user.id))
        |> Repo.insert()

      %Device{} = existing ->
        existing
        |> Device.register_changeset(Map.put(attrs, :user_id, user.id))
        |> Repo.update()
    end
  end

  @spec unregister(User.t(), String.t()) :: :ok | {:error, :not_found | :forbidden}
  def unregister(%User{} = user, push_token) when is_binary(push_token) do
    case Repo.get_by(Device, push_token: push_token) do
      nil ->
        {:error, :not_found}

      %Device{user_id: uid} = d when uid == user.id ->
        Repo.delete(d)
        :ok

      _other ->
        {:error, :forbidden}
    end
  end

  @doc """
  Returns every active (= recently seen, low failure count) device row for
  the user. Stale rows are filtered server-side to keep the dispatcher hot
  path lean.
  """
  @spec active_devices_for(Ecto.UUID.t()) :: [Device.t()]
  def active_devices_for(user_id) when is_binary(user_id) do
    cutoff = DateTime.utc_now() |> DateTime.add(-@stale_after_days * 86_400, :second)

    Repo.all(
      from d in Device,
        where:
          d.user_id == ^user_id and
            d.failure_count < ^@max_failures and
            d.last_seen_at > ^cutoff
    )
  end

  @doc """
  Records a permanent failure for a token — bumps the counter and, if the
  reason indicates the token is dead (`unregistered`, `bad_device_token`),
  deletes the row immediately. Other failures are kept so the operator can
  see a pattern (rate limiting, network, etc.).
  """
  @spec record_failure(Device.t(), atom() | String.t()) :: :ok
  def record_failure(%Device{} = device, reason) do
    if dead_token?(reason) do
      Repo.delete(device)
    else
      device |> Device.failure_changeset(reason) |> Repo.update()
    end

    :ok
  end

  defp dead_token?(reason) do
    reason in [:unregistered, :bad_device_token, "unregistered", "BadDeviceToken"]
  end

  # ---------------------------------------------------------------------------
  # Dispatch
  # ---------------------------------------------------------------------------

  @typedoc """
  Minimal push payload — server has no plaintext to leak. Clients use the
  ids to fetch + decrypt the actual content via `sync:since`.
  """
  @type notification :: %{
          required(:conversation_id) => Ecto.UUID.t(),
          required(:message_id) => Ecto.UUID.t(),
          required(:seq) => non_neg_integer(),
          required(:sender_id) => Ecto.UUID.t() | nil
        }

  @doc """
  Sends a `notification` to every active device for `user_id`. Failures are
  recorded but not raised; this is best-effort.
  """
  @spec dispatch(Ecto.UUID.t(), notification) :: :ok
  def dispatch(user_id, %{} = notification) do
    devices = active_devices_for(user_id)
    adapter = adapter()

    for device <- devices do
      try do
        case adapter.send(device, notification) do
          :ok -> :ok
          {:error, reason} -> record_failure(device, reason)
        end
      rescue
        e ->
          require Logger
          Logger.warning("push adapter raised: #{inspect(e)}")
          record_failure(device, :exception)
      end
    end

    :ok
  end

  defp adapter do
    Application.get_env(:messaging, :push_adapter, Messaging.Push.Adapters.Console)
  end
end
