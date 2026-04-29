defmodule Messaging.Push.Device do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  @platforms ~w(ios android web)a

  schema "push_devices" do
    belongs_to :user, User
    field :platform, Ecto.Enum, values: @platforms
    field :push_token, :string
    field :app_version, :string
    field :device_model, :string
    field :last_seen_at, :utc_datetime_usec
    field :failure_count, :integer, default: 0
    field :last_failure_at, :utc_datetime_usec
    field :last_failure_reason, :string

    timestamps()
  end

  def register_changeset(device, attrs) do
    now = DateTime.utc_now()

    device
    |> cast(attrs, [:user_id, :platform, :push_token, :app_version, :device_model])
    |> validate_required([:user_id, :platform, :push_token])
    |> put_change(:last_seen_at, now)
    |> put_change(:failure_count, 0)
    |> put_change(:last_failure_at, nil)
    |> put_change(:last_failure_reason, nil)
    |> unique_constraint(:push_token)
  end

  def failure_changeset(device, reason) do
    change(device, %{
      failure_count: device.failure_count + 1,
      last_failure_at: DateTime.utc_now(),
      last_failure_reason: to_string(reason)
    })
  end
end
