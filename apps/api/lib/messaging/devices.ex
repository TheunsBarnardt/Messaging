defmodule Messaging.Devices do
  @moduledoc """
  Public API for the linked-devices subsystem (Phase 12).

  ## Model

  Every active login is a `Device` row. The refresh token's `jti` claim is
  stored on the device row (`refresh_jti`); revoking a device deletes the
  row *and* revokes the refresh token via `Messaging.Auth.revoke_refresh/1`.

  ## Linking flow

  Primary device:
      {:ok, code} = Devices.create_link_code(user)

  Code is a 6-character base32 string (no I/O/0/1). Stored in Redis with
  `auth:device_link:<CODE>` -> user.id, TTL 5 min, single use.

  Secondary device hits `POST /api/v1/auth/redeem_device_link` with the
  code + a `name`/`platform`. Server resolves the code to a user, deletes
  the code from Redis, issues a fresh token pair bound to a brand-new
  `Device` row. The secondary now has a session without going through OTP.

  ## What this does NOT do

  - **No per-device crypto identity.** Phase 8's libsodium MVP keeps the
    identity key per-user; both devices share access to the same wrapped
    conversation keys. A future MLS migration will give each device its
    own leaf node.
  - **No history transfer.** Old messages stay readable on whatever
    device decrypted them; the secondary only sees new messages from
    link time onward (server doesn't have plaintext to backfill).
  - **No primary→secondary attestation.** With per-user identity keys,
    it doesn't add any cryptographic guarantee — the link code itself is
    the auth gate. When MLS lands, attestation becomes useful.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Devices.Device
  alias Messaging.Repo

  @link_code_ttl_seconds 300
  @link_code_alphabet ~c"23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
  @link_code_length 6

  # ---------------------------------------------------------------------------
  # CRUD
  # ---------------------------------------------------------------------------

  @doc """
  Insert a new Device row for `user`. Caller passes the `refresh_jti`
  generated alongside the refresh token so revocation works without an
  extra round-trip.
  """
  @spec create(User.t(), map()) :: {:ok, Device.t()} | {:error, Ecto.Changeset.t()}
  def create(%User{} = user, attrs) do
    attrs =
      attrs
      |> Map.put(:user_id, user.id)
      |> Map.put_new(:last_seen_at, DateTime.utc_now())

    %Device{}
    |> Device.create_changeset(attrs)
    |> Repo.insert()
  end

  @doc "List the user's active devices, newest first."
  @spec list_for_user(User.t()) :: [Device.t()]
  def list_for_user(%User{id: user_id}) do
    Repo.all(
      from d in Device,
        where: d.user_id == ^user_id,
        order_by: [desc: d.last_seen_at]
    )
  end

  @doc """
  Revoke a device:
    - deletes the row,
    - revokes the bound refresh token (if any),
    - returns `:ok`.

  Caller's user must own the device — `{:error, :forbidden}` otherwise.
  """
  @spec revoke(User.t(), String.t()) :: :ok | {:error, :not_found | :forbidden}
  def revoke(%User{id: user_id}, device_id) when is_binary(device_id) do
    case Repo.get(Device, device_id) do
      nil ->
        {:error, :not_found}

      %Device{user_id: ^user_id} = d ->
        if d.refresh_jti, do: Auth.revoke_refresh(d.refresh_jti)
        Repo.delete!(d)
        :ok

      _ ->
        {:error, :forbidden}
    end
  end

  @doc "Update `last_seen_at` (and optionally a new `refresh_jti`)."
  @spec touch(Device.t() | String.t(), keyword()) :: {:ok, Device.t()} | {:error, term()}
  def touch(device_or_id, opts \\ [])

  def touch(%Device{} = device, opts) do
    attrs =
      %{last_seen_at: DateTime.utc_now()}
      |> maybe_put(:refresh_jti, opts[:refresh_jti])

    device
    |> Device.touch_changeset(attrs)
    |> Repo.update()
  end

  def touch(device_id, opts) when is_binary(device_id) do
    case Repo.get(Device, device_id) do
      nil -> {:error, :not_found}
      device -> touch(device, opts)
    end
  end

  defp maybe_put(map, _k, nil), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)

  # ---------------------------------------------------------------------------
  # Linking flow
  # ---------------------------------------------------------------------------

  @doc """
  Mint a one-shot link code for `user`. Returns `{:ok, code, expires_at}`.
  Code is short (6 chars, unambiguous alphabet) and TTL 5 min — meant to
  be typed on a paired device, or rendered as a QR.
  """
  @spec create_link_code(User.t()) :: {:ok, String.t(), DateTime.t()}
  def create_link_code(%User{id: user_id}) do
    code = random_code()
    expires_at = DateTime.utc_now() |> DateTime.add(@link_code_ttl_seconds, :second)

    {:ok, _} =
      Redix.command(Messaging.Redix, [
        "SET",
        redis_key(code),
        user_id,
        "EX",
        Integer.to_string(@link_code_ttl_seconds),
        "NX"
      ])
      |> case do
        {:ok, "OK"} ->
          {:ok, code}

        {:ok, nil} ->
          # Astronomically unlikely collision — try once more.
          create_link_code(%User{id: user_id})

        other ->
          other
      end

    {:ok, code, expires_at}
  end

  @doc """
  Redeem a link code: returns the user it belonged to, or `{:error, ...}`.
  Deletes the code from Redis on success — single-use.
  """
  @spec consume_link_code(String.t()) ::
          {:ok, User.t()} | {:error, :invalid_code | :expired}
  def consume_link_code(code) when is_binary(code) do
    code = code |> String.trim() |> String.upcase()

    with {:ok, user_id} when is_binary(user_id) <-
           Redix.command(Messaging.Redix, ["GETDEL", redis_key(code)]),
         %User{} = user <- Repo.get(User, user_id) do
      {:ok, user}
    else
      {:ok, nil} -> {:error, :invalid_code}
      nil -> {:error, :invalid_code}
      _ -> {:error, :invalid_code}
    end
  end

  defp redis_key(code), do: "auth:device_link:" <> code

  defp random_code do
    for _ <- 1..@link_code_length, into: "" do
      <<Enum.at(@link_code_alphabet, :rand.uniform(length(@link_code_alphabet)) - 1)>>
    end
  end
end
