defmodule Messaging.Auth do
  @moduledoc """
  Token issuance, refresh, and revocation.

  - `access` tokens — short-lived (15 min), used as a Bearer credential.
  - `refresh` tokens — long-lived (30 days), exchanged for new access tokens.

  Refresh tokens carry a `jti` claim that is recorded in Redis with a TTL
  matching the token. Revoking a refresh token deletes its `jti` from Redis;
  refresh attempts that don't find their `jti` are rejected.
  """

  alias Messaging.Accounts.User
  alias Messaging.Auth.Guardian

  @access_ttl {15, :minute}
  @refresh_ttl {30, :day}
  @redis_key_prefix "auth:refresh:"

  @type tokens :: %{
          access_token: String.t(),
          refresh_token: String.t(),
          access_expires_at: DateTime.t(),
          refresh_expires_at: DateTime.t()
        }

  @doc """
  Issue a fresh access + refresh token pair for the given user.

  Optionally accepts device metadata (`name`, `platform`, `user_agent`,
  `ip_address`) — when present, a `Messaging.Devices.Device` row is
  created and the refresh token's `jti` is stored on it for
  per-device revocation.
  """
  @spec issue_tokens(User.t(), keyword()) :: {:ok, tokens()} | {:error, term()}
  def issue_tokens(%User{} = user, opts \\ []) do
    with {:ok, access, access_claims} <-
           Guardian.encode_and_sign(user, %{"typ" => "access"},
             token_type: "access",
             ttl: @access_ttl
           ),
         {:ok, refresh, refresh_claims} <-
           Guardian.encode_and_sign(user, %{"typ" => "refresh"},
             token_type: "refresh",
             ttl: @refresh_ttl
           ),
         :ok <- record_refresh(refresh_claims),
         :ok <- maybe_create_device(user, refresh_claims, opts) do
      {:ok,
       %{
         access_token: access,
         refresh_token: refresh,
         access_expires_at: claim_to_datetime(access_claims["exp"]),
         refresh_expires_at: claim_to_datetime(refresh_claims["exp"])
       }}
    end
  end

  defp maybe_create_device(_user, _claims, []), do: :ok

  defp maybe_create_device(user, %{"jti" => jti}, opts) do
    attrs = %{
      name: opts[:name],
      platform: opts[:platform],
      user_agent: opts[:user_agent],
      ip_address: opts[:ip_address],
      refresh_jti: jti,
      last_seen_at: DateTime.utc_now()
    }

    case Messaging.Devices.create(user, attrs) do
      {:ok, _device} -> :ok
      {:error, _cs} -> :ok
    end
  end

  @doc "Exchange a refresh token for a new access token."
  @spec refresh(String.t()) ::
          {:ok, %{access_token: String.t(), access_expires_at: DateTime.t()}}
          | {:error, :invalid_token | :revoked | term()}
  def refresh(refresh_jwt) when is_binary(refresh_jwt) do
    with {:ok, claims} <- Guardian.decode_and_verify(refresh_jwt, %{"typ" => "refresh"}),
         {:ok, user} <- Guardian.resource_from_claims(claims),
         :ok <- assert_refresh_active(claims["jti"]),
         {:ok, access, access_claims} <-
           Guardian.encode_and_sign(user, %{"typ" => "access"},
             token_type: "access",
             ttl: @access_ttl
           ) do
      {:ok,
       %{
         access_token: access,
         access_expires_at: claim_to_datetime(access_claims["exp"])
       }}
    else
      {:error, :revoked} -> {:error, :revoked}
      {:error, _} -> {:error, :invalid_token}
    end
  end

  @doc "Revoke a refresh token by its `jti` claim."
  @spec revoke_refresh(String.t()) :: :ok
  def revoke_refresh(jti) when is_binary(jti) do
    redis_command(["DEL", redis_key(jti)])
    :ok
  end

  @doc "Convenience: revoke a refresh token by passing the JWT itself."
  @spec revoke_refresh_jwt(String.t()) :: :ok | {:error, term()}
  def revoke_refresh_jwt(jwt) when is_binary(jwt) do
    case Guardian.decode_and_verify(jwt, %{"typ" => "refresh"}) do
      {:ok, %{"jti" => jti}} -> revoke_refresh(jti)
      {:error, _} = err -> err
    end
  end

  # ---------------------------------------------------------------------------
  # Internals
  # ---------------------------------------------------------------------------

  defp record_refresh(%{"jti" => jti, "exp" => exp}) do
    ttl = max(exp - System.os_time(:second), 1)
    redis_command(["SET", redis_key(jti), "1", "EX", Integer.to_string(ttl)])
    :ok
  end

  defp assert_refresh_active(jti) when is_binary(jti) do
    case redis_command(["EXISTS", redis_key(jti)]) do
      {:ok, 1} -> :ok
      {:ok, 0} -> {:error, :revoked}
      other -> other
    end
  end

  defp redis_key(jti), do: @redis_key_prefix <> jti

  defp redis_command(cmd) do
    Redix.command(Messaging.Redix, cmd)
  end

  defp claim_to_datetime(epoch) when is_integer(epoch),
    do: DateTime.from_unix!(epoch)
end
