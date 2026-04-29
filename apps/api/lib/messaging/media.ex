defmodule Messaging.Media do
  @moduledoc """
  Media uploads / downloads via S3-compatible storage.

  The flow:

      1. Client calls `request_upload/3` → returns presigned PUT URL.
      2. Client uploads bytes directly to S3 using the URL.
      3. Client calls `complete_upload/3` with byte_size + sha256 → server
         verifies via HEAD and marks the asset `:uploaded`.
      4. Client sends a `message:send` referencing `media_id`.

  Download is via `download_url/2` — a short-lived presigned GET.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Media.Asset
  alias Messaging.Repo

  @type kind :: :image | :video | :audio | :file

  @spec get(Ecto.UUID.t()) :: Asset.t() | nil
  def get(id), do: Repo.get(Asset, id)

  # ---------------------------------------------------------------------------
  # Step 1 — request upload
  # ---------------------------------------------------------------------------

  @doc """
  Allocates a media row and returns a presigned PUT URL the client can use to
  upload bytes directly. The conversation_id is optional; supply it when the
  asset is intended for a specific conversation (allows membership-based
  download authorisation).
  """
  @spec request_upload(User.t(), %{
          required(:kind) => kind(),
          required(:content_type) => String.t(),
          optional(:conversation_id) => Ecto.UUID.t()
        }) ::
          {:ok, %{asset: Asset.t(), upload_url: String.t(), expires_at: DateTime.t()}}
          | {:error, term()}
  def request_upload(%User{} = user, attrs) do
    kind = Map.fetch!(attrs, :kind)
    content_type = Map.fetch!(attrs, :content_type)
    conversation_id = Map.get(attrs, :conversation_id)

    cond do
      conversation_id && not Conversations.member?(conversation_id, user.id) ->
        {:error, :forbidden}

      kind not in [:image, :video, :audio, :file] ->
        {:error, :invalid_kind}

      true ->
        s3_key = build_s3_key(user.id, kind)

        cs =
          Asset.create_changeset(%Asset{}, %{
            owner_id: user.id,
            conversation_id: conversation_id,
            kind: kind,
            content_type: content_type,
            s3_key: s3_key
          })

        case Repo.insert(cs) do
          {:ok, asset} ->
            ttl = config(:upload_ttl_seconds)
            {:ok, url} = presigned_put(s3_key, ttl, content_type)

            {:ok,
             %{
               asset: asset,
               upload_url: url,
               expires_at: DateTime.utc_now() |> DateTime.add(ttl, :second)
             }}

          {:error, _} = err ->
            err
        end
    end
  end

  # ---------------------------------------------------------------------------
  # Step 2 — complete upload
  # ---------------------------------------------------------------------------

  @doc """
  Verifies the bytes have been uploaded (HEAD on the S3 key) and marks the
  asset `:uploaded`. Stores caller-reported byte_size / sha256 / dimensions.
  """
  @spec complete_upload(User.t(), Ecto.UUID.t(), map()) ::
          {:ok, Asset.t()} | {:error, term()}
  def complete_upload(%User{} = user, asset_id, attrs) do
    case get(asset_id) do
      nil ->
        {:error, :not_found}

      %Asset{owner_id: owner_id} when owner_id != user.id ->
        {:error, :forbidden}

      %Asset{status: :uploaded} = asset ->
        {:ok, asset}

      %Asset{} = asset ->
        case head_object(asset.s3_key) do
          {:ok, %{byte_size: server_size}} ->
            attrs = Map.put_new(attrs, :byte_size, server_size)

            asset
            |> Asset.complete_changeset(attrs)
            |> Repo.update()

          {:error, reason} ->
            asset |> Asset.fail_changeset() |> Repo.update()
            {:error, reason}
        end
    end
  end

  # ---------------------------------------------------------------------------
  # Step 3 — download URL
  # ---------------------------------------------------------------------------

  @doc """
  Returns a short-lived presigned GET URL for the given asset, but only if
  the user is the owner or a member of the asset's conversation.
  """
  @spec download_url(User.t(), Ecto.UUID.t()) ::
          {:ok, %{url: String.t(), expires_at: DateTime.t()}}
          | {:error, :not_found | :forbidden | :not_uploaded | term()}
  def download_url(%User{} = user, asset_id) do
    with %Asset{} = asset <- get(asset_id) || :not_found,
         :ok <- assert_can_read(asset, user),
         :ok <- assert_uploaded(asset) do
      ttl = config(:download_ttl_seconds)
      {:ok, url} = presigned_get(asset.s3_key, ttl)

      {:ok,
       %{
         url: url,
         content_type: asset.content_type,
         byte_size: asset.byte_size,
         expires_at: DateTime.utc_now() |> DateTime.add(ttl, :second)
       }}
    else
      :not_found -> {:error, :not_found}
      {:error, _} = err -> err
    end
  end

  defp assert_can_read(%Asset{owner_id: id}, %User{id: id}), do: :ok

  defp assert_can_read(%Asset{conversation_id: nil}, _user), do: {:error, :forbidden}

  defp assert_can_read(%Asset{conversation_id: conv_id}, %User{id: user_id}) do
    if Conversations.member?(conv_id, user_id), do: :ok, else: {:error, :forbidden}
  end

  defp assert_uploaded(%Asset{status: :uploaded}), do: :ok
  defp assert_uploaded(_), do: {:error, :not_uploaded}

  # ---------------------------------------------------------------------------
  # Helpers — S3 plumbing
  # ---------------------------------------------------------------------------

  defp bucket, do: config(:bucket)

  defp config(key) do
    Application.get_env(:messaging, :media)[key]
  end

  defp build_s3_key(owner_id, kind) do
    "media/#{kind}/#{owner_id}/#{Ecto.UUID.generate()}"
  end

  defp presigned_put(s3_key, expires_in, content_type) do
    config = ExAws.Config.new(:s3)

    # Pin the public-facing host so the URL is reachable from clients,
    # not just inside the docker network.
    public = URI.parse(config(:public_url))

    config = %{
      config
      | scheme: scheme_with_separator(public.scheme),
        host: public.host,
        port: public.port
    }

    ExAws.S3.presigned_url(config, :put, bucket(), s3_key,
      expires_in: expires_in,
      query_params: [
        {"Content-Type", content_type}
      ]
    )
  end

  defp presigned_get(s3_key, expires_in) do
    config = ExAws.Config.new(:s3)

    public = URI.parse(config(:public_url))

    config = %{
      config
      | scheme: scheme_with_separator(public.scheme),
        host: public.host,
        port: public.port
    }

    ExAws.S3.presigned_url(config, :get, bucket(), s3_key, expires_in: expires_in)
  end

  defp scheme_with_separator(s) when is_binary(s), do: s <> "://"

  defp head_object(s3_key) do
    case ExAws.S3.head_object(bucket(), s3_key) |> ExAws.request() do
      {:ok, %{headers: headers}} ->
        size =
          case List.keyfind(headers, "Content-Length", 0) ||
                 List.keyfind(headers, "content-length", 0) do
            {_, v} when is_binary(v) -> String.to_integer(v)
            _ -> nil
          end

        {:ok, %{byte_size: size}}

      {:error, _} = err ->
        err
    end
  end
end
