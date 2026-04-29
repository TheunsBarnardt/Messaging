defmodule Messaging.Calls.Token do
  @moduledoc """
  Mints a LiveKit access token (HS256 JWT).

  LiveKit's spec lives at https://docs.livekit.io/realtime/concepts/authentication/.
  The relevant claims:

      {
        "iss":   <api_key>,
        "sub":   <participant identity>,
        "name":  <display name>,
        "nbf":   <unix>,
        "exp":   <unix>,
        "video": {
          "room":         <room name>,
          "roomJoin":     true,
          "canPublish":   true,
          "canSubscribe": true
        }
      }

  Signed with HS256 over `<base64url(header)>.<base64url(payload)>` using
  `api_secret`. We do this by hand — adding a Joken dep just for one
  HS256 sign would be overkill.
  """

  alias Messaging.Accounts.User

  @doc """
  Returns a base64url JWT. Raises if LiveKit isn't configured.
  """
  @spec mint!(User.t(), String.t(), keyword()) :: String.t()
  def mint!(%User{} = user, room_name, opts \\ []) do
    cfg = Application.fetch_env!(:messaging, :livekit)
    api_key = Keyword.fetch!(cfg, :api_key)
    api_secret = Keyword.fetch!(cfg, :api_secret)
    ttl = Keyword.fetch!(cfg, :token_ttl_seconds)

    now = System.system_time(:second)

    claims = %{
      "iss" => api_key,
      "sub" => user.id,
      "name" => user.display_name || user.phone_e164,
      "nbf" => now - 5,
      "exp" => now + ttl,
      "video" => %{
        "room" => room_name,
        "roomJoin" => true,
        "canPublish" => Keyword.get(opts, :can_publish, true),
        "canSubscribe" => Keyword.get(opts, :can_subscribe, true),
        "canPublishData" => true
      }
    }

    sign(claims, api_secret)
  end

  defp sign(claims, secret) do
    header = %{"alg" => "HS256", "typ" => "JWT"}

    h64 = b64url(Jason.encode!(header))
    p64 = b64url(Jason.encode!(claims))

    signing_input = h64 <> "." <> p64
    sig = :crypto.mac(:hmac, :sha256, secret, signing_input)
    s64 = b64url(sig)

    signing_input <> "." <> s64
  end

  defp b64url(bin), do: bin |> Base.url_encode64(padding: false)
end
