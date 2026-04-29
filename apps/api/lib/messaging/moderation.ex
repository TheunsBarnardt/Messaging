defmodule Messaging.Moderation do
  @moduledoc """
  Trust & Safety MVP (Phase 14):

    - block / unblock another user (`Block` rows)
    - file reports (`Report` rows: open → reviewing → actioned/dismissed)
    - admin sweeps over the report queue
    - account suspension (sets `users.suspended_at`)

  Block semantics: if A blocked B, B cannot create a 1:1 conversation
  with A and any messages B sends in shared groups are filtered out of
  A's inbox at fan-out (`message_inbox`) — this last step is documented
  but not yet wired into `Messaging.Conversations.broadcast/2`. See the
  Phase 14 SUMMARY known-issues list for the gap.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Moderation.{Block, Report}
  alias Messaging.Repo

  # ---------------------------------------------------------------------------
  # Blocks
  # ---------------------------------------------------------------------------

  @doc "Block another user. No-op if the block already exists."
  @spec block(User.t(), Ecto.UUID.t(), keyword()) ::
          {:ok, Block.t()} | {:error, :self | Ecto.Changeset.t()}
  def block(%User{id: blocker_id}, blocked_id, opts \\ []) when is_binary(blocked_id) do
    cond do
      blocker_id == blocked_id ->
        {:error, :self}

      true ->
        attrs = %{blocker_id: blocker_id, blocked_id: blocked_id, reason: opts[:reason]}

        case Repo.get_by(Block, blocker_id: blocker_id, blocked_id: blocked_id) do
          nil -> %Block{} |> Block.changeset(attrs) |> Repo.insert()
          existing -> {:ok, existing}
        end
    end
  end

  @spec unblock(User.t(), Ecto.UUID.t()) :: :ok
  def unblock(%User{id: blocker_id}, blocked_id) do
    Repo.delete_all(
      from b in Block, where: b.blocker_id == ^blocker_id and b.blocked_id == ^blocked_id
    )

    :ok
  end

  @spec list_blocks(User.t()) :: [Block.t()]
  def list_blocks(%User{id: blocker_id}) do
    Repo.all(
      from b in Block,
        where: b.blocker_id == ^blocker_id,
        order_by: [desc: b.inserted_at]
    )
  end

  @spec blocked?(User.t() | binary(), User.t() | binary()) :: boolean()
  def blocked?(viewer, target) do
    viewer_id = id_of(viewer)
    target_id = id_of(target)

    Repo.exists?(
      from b in Block,
        where:
          (b.blocker_id == ^viewer_id and b.blocked_id == ^target_id) or
            (b.blocker_id == ^target_id and b.blocked_id == ^viewer_id)
    )
  end

  # ---------------------------------------------------------------------------
  # Reports
  # ---------------------------------------------------------------------------

  @spec create_report(User.t(), map()) :: {:ok, Report.t()} | {:error, Ecto.Changeset.t()}
  def create_report(%User{id: reporter_id}, attrs) do
    attrs = Map.put(attrs, :reporter_id, reporter_id)
    %Report{} |> Report.create_changeset(attrs) |> Repo.insert()
  end

  @spec list_reports_for_admin(keyword()) :: [Report.t()]
  def list_reports_for_admin(opts \\ []) do
    status_filter = opts[:status]
    limit = opts[:limit] || 100

    q =
      from r in Report,
        order_by: [asc: r.inserted_at],
        limit: ^limit

    q =
      if status_filter,
        do: from(r in q, where: r.status == ^status_filter),
        else: q

    Repo.all(q)
  end

  @spec review_report(User.t(), Ecto.UUID.t(), map()) ::
          {:ok, Report.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def review_report(%User{id: reviewer_id, is_admin: true}, report_id, attrs) do
    case Repo.get(Report, report_id) do
      nil ->
        {:error, :not_found}

      report ->
        attrs =
          attrs
          |> Map.put(:reviewer_id, reviewer_id)
          |> Map.put_new(:reviewed_at, DateTime.utc_now())

        report |> Report.review_changeset(attrs) |> Repo.update()
    end
  end

  def review_report(_user, _id, _attrs), do: {:error, :forbidden}

  # ---------------------------------------------------------------------------
  # Suspension
  # ---------------------------------------------------------------------------

  @spec suspend(User.t(), Ecto.UUID.t(), String.t() | nil) ::
          {:ok, User.t()} | {:error, :not_found | :forbidden}
  def suspend(admin, target_user_id, reason \\ nil)

  def suspend(%User{is_admin: true}, target_user_id, reason) do
    case Repo.get(User, target_user_id) do
      nil ->
        {:error, :not_found}

      target ->
        target
        |> User.moderation_changeset(%{
          suspended_at: DateTime.utc_now(),
          suspension_reason: reason
        })
        |> Repo.update()
    end
  end

  def suspend(_, _, _reason), do: {:error, :forbidden}

  @spec unsuspend(User.t(), Ecto.UUID.t()) ::
          {:ok, User.t()} | {:error, :not_found | :forbidden}
  def unsuspend(%User{is_admin: true}, target_user_id) do
    case Repo.get(User, target_user_id) do
      nil ->
        {:error, :not_found}

      target ->
        target
        |> User.moderation_changeset(%{suspended_at: nil, suspension_reason: nil})
        |> Repo.update()
    end
  end

  def unsuspend(_, _), do: {:error, :forbidden}

  # ---------------------------------------------------------------------------

  defp id_of(%User{id: id}), do: id
  defp id_of(id) when is_binary(id), do: id
end
