defmodule MessagingWeb.UserSocket do
  use Phoenix.Socket

  alias Messaging.Auth.Guardian

  channel "user:*", MessagingWeb.UserChannel
  channel "conversation:*", MessagingWeb.ConversationChannel

  @impl true
  def connect(%{"access_token" => token}, socket, _connect_info) do
    case Guardian.resource_from_token(token, %{"typ" => "access"}) do
      {:ok, user, _claims} ->
        {:ok, assign(socket, :current_user, user)}

      {:error, _reason} ->
        :error
    end
  end

  def connect(_, _, _), do: :error

  @impl true
  def id(socket), do: "user_socket:" <> socket.assigns.current_user.id
end
