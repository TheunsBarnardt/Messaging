defmodule Messaging.Calls.Call do
  @moduledoc """
  Schema for a single voice/video call attached to a conversation.

  See migration `20260429180000_create_calls.exs`. Status transitions:

      ringing -> active   (first participant joined; recipient picked up)
      ringing -> declined (recipient explicitly declined)
      ringing -> missed   (no answer within TTL; client-side timer fires `end`)
      active  -> ended    (last participant left)
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "calls" do
    field :room_name, :string
    field :kind, Ecto.Enum, values: [:audio, :video]

    field :status, Ecto.Enum,
      values: [:ringing, :active, :ended, :missed, :declined],
      default: :ringing

    field :started_at, :utc_datetime_usec
    field :ended_at, :utc_datetime_usec

    belongs_to :conversation, Messaging.Conversations.Conversation
    belongs_to :initiator, Messaging.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end

  @doc false
  def create_changeset(call, attrs) do
    call
    |> cast(attrs, [:conversation_id, :initiator_id, :room_name, :kind, :status])
    |> validate_required([:conversation_id, :initiator_id, :room_name, :kind])
    |> unique_constraint(:room_name)
    |> foreign_key_constraint(:conversation_id)
    |> foreign_key_constraint(:initiator_id)
  end

  @doc false
  def status_changeset(call, attrs) do
    call
    |> cast(attrs, [:status, :started_at, :ended_at])
    |> validate_required([:status])
  end
end
