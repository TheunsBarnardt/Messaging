defmodule Messaging.Conversations.Conversation do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Conversations.{ConversationMember, Message}

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "conversations" do
    field :type, Ecto.Enum, values: [:direct, :group]
    field :name, :string
    field :avatar_url, :string
    field :settings, :map, default: %{}
    field :created_by, Ecto.UUID
    field :last_message_seq, :integer, default: 0
    field :last_message_at, :utc_datetime_usec

    has_many :members, ConversationMember
    has_many :messages, Message

    timestamps()
  end

  def create_changeset(conv, attrs) do
    conv
    |> cast(attrs, [:id, :type, :name, :avatar_url, :settings, :created_by])
    |> validate_required([:id, :type])
  end

  def settings_changeset(conv, attrs) do
    conv
    |> cast(attrs, [:name, :avatar_url, :settings])
    |> validate_length(:name, max: 100)
    |> validate_settings()
  end

  defp validate_settings(changeset) do
    case get_change(changeset, :settings) do
      nil ->
        changeset

      settings when is_map(settings) ->
        Enum.reduce(settings, changeset, fn
          {"who_can_send", v}, cs when v in ["everyone", "admins"] -> cs
          {"who_can_add_members", v}, cs when v in ["everyone", "admins"] -> cs
          {"disappearing_ttl_seconds", v}, cs when is_integer(v) and v >= 0 -> cs
          {key, _}, cs -> add_error(cs, :settings, "unknown setting: #{key}")
        end)
    end
  end

  @doc "Default group settings."
  def default_settings do
    %{
      "who_can_send" => "everyone",
      "who_can_add_members" => "everyone",
      "disappearing_ttl_seconds" => nil
    }
  end
end
