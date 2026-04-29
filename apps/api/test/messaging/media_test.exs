defmodule Messaging.MediaTest do
  @moduledoc """
  Tests against the dev MinIO instance. They are tagged `:integration` because
  they require the docker-compose stack to be running. `make dev.infra` first.
  """
  use Messaging.DataCase, async: false

  @moduletag :integration

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Media

  defp create_user(phone) do
    {:ok, user} =
      %User{}
      |> User.registration_changeset(%{phone_e164: phone})
      |> Repo.insert()

    user
  end

  setup do
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    {:ok, alice: alice, bob: bob}
  end

  describe "request_upload/2" do
    test "returns a presigned PUT url for an image", %{alice: alice} do
      assert {:ok, %{asset: asset, upload_url: url}} =
               Media.request_upload(alice, %{kind: :image, content_type: "image/jpeg"})

      assert asset.status == :pending
      assert asset.kind == :image
      assert is_binary(url)
      assert String.contains?(url, asset.s3_key)
      assert String.contains?(url, "X-Amz-Signature")
    end

    test "rejects when conversation_id is supplied for a non-member", %{alice: alice, bob: bob} do
      {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)
      stranger = create_user("+14155559999")

      assert {:error, :forbidden} =
               Media.request_upload(stranger, %{
                 kind: :image,
                 content_type: "image/jpeg",
                 conversation_id: conv.id
               })
    end
  end

  describe "round-trip: upload + complete + download" do
    @tag :integration
    test "uploads bytes via the presigned url, completes, then downloads", %{alice: alice} do
      {:ok, %{asset: asset, upload_url: put_url}} =
        Media.request_upload(alice, %{kind: :image, content_type: "image/png"})

      payload = "PNGFAKE\nthe quick brown fox"

      put_resp =
        :hackney.request(
          :put,
          put_url,
          [{"content-type", "image/png"}],
          payload,
          [:with_body]
        )

      assert {:ok, status, _headers, _body} = put_resp
      assert status in 200..299

      assert {:ok, completed} =
               Media.complete_upload(alice, asset.id, %{byte_size: byte_size(payload)})

      assert completed.status == :uploaded

      assert {:ok, %{url: get_url}} = Media.download_url(alice, asset.id)
      assert is_binary(get_url)

      get_resp = :hackney.request(:get, get_url, [], "", [:with_body])
      assert {:ok, 200, _headers, body} = get_resp
      assert body == payload
    end
  end

  describe "download authorization" do
    test "owner can download own asset", %{alice: alice} do
      {:ok, %{asset: asset}} =
        Media.request_upload(alice, %{kind: :file, content_type: "application/octet-stream"})

      Repo.update_all(
        from(a in Media.Asset, where: a.id == ^asset.id),
        set: [status: :uploaded]
      )

      assert {:ok, _} = Media.download_url(alice, asset.id)
    end

    test "non-member cannot download conversation asset", %{alice: alice, bob: bob} do
      {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)

      {:ok, %{asset: asset}} =
        Media.request_upload(alice, %{
          kind: :image,
          content_type: "image/jpeg",
          conversation_id: conv.id
        })

      Repo.update_all(
        from(a in Media.Asset, where: a.id == ^asset.id),
        set: [status: :uploaded]
      )

      stranger = create_user("+14155559998")
      assert {:error, :forbidden} = Media.download_url(stranger, asset.id)

      # Bob is a member — allowed
      assert {:ok, _} = Media.download_url(bob, asset.id)
    end

    test "cannot download an asset that hasn't been uploaded", %{alice: alice} do
      {:ok, %{asset: asset}} =
        Media.request_upload(alice, %{kind: :image, content_type: "image/jpeg"})

      assert {:error, :not_uploaded} = Media.download_url(alice, asset.id)
    end
  end
end
