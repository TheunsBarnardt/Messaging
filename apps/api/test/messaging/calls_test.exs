defmodule Messaging.CallsTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Calls
  alias Messaging.Calls.Token
  alias Messaging.Conversations

  defp create_user(phone) do
    {:ok, u} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    u
  end

  setup do
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)
    {:ok, alice: alice, bob: bob, conv: conv}
  end

  describe "Token.mint!/3" do
    test "produces a 3-segment HS256 JWT with the expected claims", %{alice: a} do
      jwt = Token.mint!(a, "room-x")
      [h, p, _s] = String.split(jwt, ".")

      header = decode_segment!(h)
      assert header["alg"] == "HS256"
      assert header["typ"] == "JWT"

      payload = decode_segment!(p)
      assert payload["iss"] == "devkey"
      assert payload["sub"] == a.id
      assert payload["video"]["room"] == "room-x"
      assert payload["video"]["roomJoin"] == true
      assert payload["video"]["canPublish"] == true
      assert is_integer(payload["exp"])
      assert payload["exp"] > payload["nbf"]
    end
  end

  describe "start/3" do
    test "creates a call, returns a token, broadcasts call:invite to other members",
         %{alice: a, conv: conv, bob: b} do
      MessagingWeb.Endpoint.subscribe("user:#{b.id}")

      assert {:ok, %{call: call, token: token, ws_url: ws_url}} =
               Calls.start(conv, a, %{kind: :video})

      assert call.conversation_id == conv.id
      assert call.initiator_id == a.id
      assert call.kind == :video
      assert call.status == :ringing
      assert is_binary(token)
      assert String.starts_with?(ws_url, "ws://")

      assert_received %Phoenix.Socket.Broadcast{
        topic: topic,
        event: "call:invite",
        payload: payload
      }

      assert topic == "user:#{b.id}"
      assert payload.call_id == call.id
      assert payload.kind == "video"
      assert payload.initiator_id == a.id
    end

    test "rejects non-members", %{alice: a, conv: conv} do
      stranger = create_user("+14155552673")
      assert {:error, :forbidden} = Calls.start(conv, stranger, %{kind: :audio})
      _ = a
    end
  end

  describe "join/2" do
    test "marks a ringing call as active and returns a token for joiner",
         %{alice: a, bob: b, conv: conv} do
      {:ok, %{call: call}} = Calls.start(conv, a, %{kind: :audio})

      assert {:ok, %{call: joined, token: tok}} = Calls.join(call, b)
      assert joined.status == :active
      assert joined.started_at != nil
      assert is_binary(tok)
    end

    test "rejects strangers", %{alice: a, conv: conv} do
      stranger = create_user("+14155552674")
      {:ok, %{call: call}} = Calls.start(conv, a, %{kind: :audio})
      assert {:error, :forbidden} = Calls.join(call, stranger)
    end
  end

  describe "decline/2 + end_call/3" do
    test "decline transitions ringing -> declined and broadcasts",
         %{alice: a, bob: b, conv: conv} do
      MessagingWeb.Endpoint.subscribe("user:#{a.id}")
      {:ok, %{call: call}} = Calls.start(conv, a, %{kind: :audio})

      assert {:ok, declined} = Calls.decline(call, b)
      assert declined.status == :declined
      assert declined.ended_at != nil

      assert_received %Phoenix.Socket.Broadcast{
        topic: topic,
        event: "call:ended",
        payload: %{status: "declined"}
      }

      assert topic == "user:#{a.id}"
    end

    test "end_call is idempotent on already-ended calls", %{alice: a, conv: conv} do
      {:ok, %{call: call}} = Calls.start(conv, a, %{kind: :audio})
      {:ok, ended} = Calls.end_call(call, a)
      assert ended.status == :ended
      {:ok, again} = Calls.end_call(ended, a)
      assert again.id == ended.id
      assert again.status == :ended
    end
  end

  defp decode_segment!(seg) do
    seg |> Base.url_decode64!(padding: false) |> Jason.decode!()
  end
end
