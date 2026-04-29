defmodule Messaging.Moderation.Report do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "reports" do
    field :target, Ecto.Enum, values: [:message, :user, :conversation]
    field :reason, :string
    field :description, :string

    field :status, Ecto.Enum,
      values: [:open, :reviewing, :actioned, :dismissed],
      default: :open

    field :reviewed_at, :utc_datetime_usec
    field :resolution_note, :string

    belongs_to :reporter, Messaging.Accounts.User
    belongs_to :reviewer, Messaging.Accounts.User
    belongs_to :target_user, Messaging.Accounts.User
    belongs_to :target_message, Messaging.Conversations.Message
    belongs_to :target_conversation, Messaging.Conversations.Conversation

    timestamps(type: :utc_datetime_usec)
  end

  @valid_reasons ~w(spam abuse hate harassment csam violence other)

  def create_changeset(report, attrs) do
    report
    |> cast(attrs, [
      :reporter_id,
      :target,
      :target_user_id,
      :target_message_id,
      :target_conversation_id,
      :reason,
      :description
    ])
    |> validate_required([:reporter_id, :target, :reason])
    |> validate_inclusion(:reason, @valid_reasons)
    |> validate_length(:description, max: 2000)
    |> validate_target_set()
  end

  def review_changeset(report, attrs) do
    report
    |> cast(attrs, [:status, :reviewer_id, :reviewed_at, :resolution_note])
    |> validate_required([:status])
    |> validate_inclusion(:status, [:reviewing, :actioned, :dismissed])
    |> validate_length(:resolution_note, max: 2000)
  end

  defp validate_target_set(changeset) do
    target = get_field(changeset, :target)

    case target do
      :message ->
        validate_required(changeset, [:target_message_id])

      :user ->
        validate_required(changeset, [:target_user_id])

      :conversation ->
        validate_required(changeset, [:target_conversation_id])

      _ ->
        changeset
    end
  end
end
