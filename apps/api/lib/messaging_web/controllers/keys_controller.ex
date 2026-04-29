defmodule MessagingWeb.KeysController do
  @moduledoc """
  Endpoints for the E2E identity-key directory and per-conversation
  wrapped-key store. Server treats all key bytes as opaque and never
  decrypts anything.

  Wire format: keys are exchanged as **base64** strings to keep JSON-friendly.
  """
  use MessagingWeb, :controller

  alias Messaging.{Accounts, Crypto}

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/me/keys  body: %{identity_public_key: "<base64>"}
  def upsert_my_key(conn, %{"identity_public_key" => b64}) when is_binary(b64) do
    case decode_b64(b64) do
      :error ->
        {:error, :unprocessable_entity, "identity_public_key must be valid base64"}

      {:ok, bytes} ->
        case Crypto.register_identity_key(conn.assigns.current_user, bytes) do
          {:ok, key} ->
            json(conn, %{
              key: %{
                user_id: key.user_id,
                identity_public_key: Base.encode64(key.identity_public_key, padding: false),
                version: key.version
              }
            })

          {:error, %Ecto.Changeset{} = cs} ->
            {:error, :unprocessable_entity, format_changeset(cs)}
        end
    end
  end

  def upsert_my_key(_conn, _), do: {:error, :bad_request, "identity_public_key required"}

  # GET /api/v1/users/:id/keys
  def show_user_key(conn, %{"id" => user_id}) do
    case Accounts.get_user(user_id) do
      nil ->
        {:error, :not_found, "user_not_found"}

      _user ->
        case Crypto.get_identity_key(user_id) do
          nil ->
            {:error, :not_found, "key_not_found"}

          key ->
            json(conn, %{
              key: %{
                user_id: key.user_id,
                identity_public_key: Base.encode64(key.identity_public_key, padding: false),
                version: key.version
              }
            })
        end
    end
  end

  # POST /api/v1/users/lookup  body: %{user_ids: [...]}
  def lookup_keys(conn, %{"user_ids" => ids}) when is_list(ids) do
    bin_ids = Enum.filter(ids, &is_binary/1)
    keys = Crypto.lookup_identity_keys(bin_ids)

    rendered =
      Map.new(keys, fn {uid, bytes} ->
        {uid, Base.encode64(bytes, padding: false)}
      end)

    json(conn, %{keys: rendered})
  end

  def lookup_keys(_conn, _), do: {:error, :bad_request, "user_ids required"}

  # POST /api/v1/conversations/:id/keys  body: %{key_version, entries: [{recipient_id, wrapped_key_b64}]}
  def post_wrapped_keys(conn, %{"id" => conv_id, "entries" => entries})
      when is_list(entries) do
    user = conn.assigns.current_user
    key_version = conn.params["key_version"] || 1

    parsed =
      Enum.map(entries, fn e ->
        with rid when is_binary(rid) <- e["recipient_id"],
             b64 when is_binary(b64) <- e["wrapped_key"],
             {:ok, bytes} <- decode_b64(b64) do
          {:ok, %{recipient_id: rid, wrapped_key: bytes, key_version: key_version}}
        else
          _ -> {:error, e}
        end
      end)

    case Enum.find(parsed, &match?({:error, _}, &1)) do
      {:error, bad} ->
        {:error, :unprocessable_entity, "invalid entry: #{inspect(bad)}"}

      _ ->
        ok = Enum.map(parsed, fn {:ok, m} -> m end)

        case Crypto.post_wrapped_keys(user, conv_id, ok) do
          {:ok, n} ->
            json(conn, %{stored: n})

          {:error, :forbidden} ->
            {:error, :forbidden, "not_a_member"}

          {:error, %Ecto.Changeset{} = cs} ->
            {:error, :unprocessable_entity, format_changeset(cs)}
        end
    end
  end

  def post_wrapped_keys(_conn, _), do: {:error, :bad_request, "entries required"}

  # GET /api/v1/conversations/:id/keys
  def my_wrapped_keys(conn, %{"id" => conv_id}) do
    user = conn.assigns.current_user

    keys =
      Crypto.my_wrapped_keys(user, conv_id)
      |> Enum.map(fn k ->
        %{
          conversation_id: k.conversation_id,
          recipient_id: k.recipient_id,
          sender_id: k.sender_id,
          key_version: k.key_version,
          wrapped_key: Base.encode64(k.wrapped_key, padding: false)
        }
      end)

    json(conn, %{keys: keys})
  end

  # GET /api/v1/conversations/:id/keys/missing?key_version=1
  def missing_recipients(conn, %{"id" => conv_id} = params) do
    user = conn.assigns.current_user
    version = parse_int(params["key_version"]) || 1

    case Crypto.missing_recipients(user, conv_id, version) do
      {:ok, ids} -> json(conn, %{missing: ids, key_version: version})
      {:error, :forbidden} -> {:error, :forbidden, "not_a_member"}
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp decode_b64(b64) when is_binary(b64) do
    case Base.decode64(b64, padding: false) do
      {:ok, bytes} ->
        {:ok, bytes}

      :error ->
        case Base.decode64(b64) do
          {:ok, bytes} -> {:ok, bytes}
          :error -> :error
        end
    end
  end

  defp decode_b64(_), do: :error

  defp parse_int(nil), do: nil
  defp parse_int(n) when is_integer(n), do: n

  defp parse_int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, _} -> n
      _ -> nil
    end
  end

  defp format_changeset(cs) do
    Ecto.Changeset.traverse_errors(cs, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, k ->
        opts |> Keyword.get(String.to_existing_atom(k), k) |> to_string()
      end)
    end)
  end
end
