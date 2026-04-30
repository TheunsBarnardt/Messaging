defmodule MessagingWeb.ConversationController do
  @moduledoc """
  Direct (1:1) conversation creation. Groups have their own controller;
  this exists because Phase 5 shipped the mobile contacts-based flow
  but no REST surface for the web client to start a 1:1 from a phone
  number.
  """
  use MessagingWeb, :controller

  alias Messaging.{Accounts, Conversations}

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/conversations/direct  body: { phone }
  def create_direct(conn, %{"phone" => phone}) when is_binary(phone) do
    me = conn.assigns.current_user

    with {:ok, normalized} <- Accounts.normalize_phone(phone),
         %{} = other <- Accounts.get_user_by_phone(normalized),
         {:ok, conv} <- Conversations.get_or_create_direct(me.id, other.id) do
      json(conn, %{
        conversation: %{
          id: conv.id,
          type: conv.type,
          name: conv.name,
          last_message_seq: conv.last_message_seq,
          last_message_at: conv.last_message_at
        },
        other_user: %{
          id: other.id,
          phone_e164: other.phone_e164,
          display_name: other.display_name
        }
      })
    else
      {:error, :invalid_phone} ->
        {:error, :unprocessable_entity, "invalid_phone"}

      nil ->
        {:error, :not_found, "user_not_found"}

      {:error, :same_user} ->
        {:error, :unprocessable_entity, "cannot_chat_with_self"}

      {:error, _} ->
        {:error, :unprocessable_entity, "create_failed"}
    end
  end

  def create_direct(_conn, _),
    do: {:error, :bad_request, "phone is required"}
end
