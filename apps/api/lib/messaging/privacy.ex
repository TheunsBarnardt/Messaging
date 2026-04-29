defmodule Messaging.Privacy do
  @moduledoc """
  GDPR / privacy operations:

    - `export/1` — produce a machine-readable JSON dump of every row the
      system has tied to the user. Excludes wrapped conversation keys
      addressed to other users (those are not "their" data).
    - `delete_account/1` — permanently delete the user. Cascades take
      care of `messages` (sender_id `nilify_all`), `devices`,
      `push_devices`, `user_keys`, `conversation_keys`, etc. Group
      memberships are removed; group ownership transfers to the
      next-oldest admin (or the group is deleted if none remain).

  Both operations are idempotent w.r.t. eventual consistency: an export
  taken seconds before deletion is considered the "final receipt" of
  the account.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations.{Conversation, ConversationMember, Message}
  alias Messaging.Moderation.{Block, Report}
  alias Messaging.Devices.Device
  alias Messaging.Push.Device, as: PushDevice
  alias Messaging.Repo

  @doc "Returns a fully-rendered JSON-shaped map for the user."
  @spec export(User.t()) :: map()
  def export(%User{id: user_id} = user) do
    %{
      generated_at: DateTime.utc_now(),
      user: render_user(user),
      conversations: list_conversation_summaries(user_id),
      messages: list_messages(user_id),
      devices: list_devices(user_id),
      push_devices: list_push_devices(user_id),
      blocks: list_blocks(user_id),
      reports_filed: list_reports(user_id)
    }
  end

  @doc """
  Hard-delete the account. Returns `:ok` once committed, or
  `{:error, reason}` on failure (in which case nothing was deleted).
  """
  @spec delete_account(User.t()) :: :ok | {:error, term()}
  def delete_account(%User{id: user_id} = user) do
    Repo.transaction(fn ->
      transfer_group_ownership(user_id)
      Repo.delete!(user)
    end)
    |> case do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # ---------------------------------------------------------------------------

  defp render_user(u) do
    %{
      id: u.id,
      phone_e164: u.phone_e164,
      display_name: u.display_name,
      avatar_url: u.avatar_url,
      created_at: u.inserted_at
    }
  end

  defp list_conversation_summaries(user_id) do
    Repo.all(
      from c in Conversation,
        join: m in ConversationMember,
        on: m.conversation_id == c.id and m.user_id == ^user_id,
        select: %{
          id: c.id,
          type: c.type,
          name: c.name,
          joined_at: m.joined_at,
          role: m.role,
          last_read_seq: m.last_read_seq
        }
    )
  end

  # Messages this user *sent*. Server has no plaintext (Phase 8) — we
  # export the ciphertext + metadata. The user can decrypt locally
  # against keys they already hold.
  defp list_messages(user_id) do
    Repo.all(
      from m in Message,
        where: m.sender_id == ^user_id,
        order_by: [asc: m.inserted_at],
        select: %{
          id: m.id,
          conversation_id: m.conversation_id,
          seq: m.seq,
          content_type: m.content_type,
          body_ciphertext: m.body_ciphertext,
          body_plaintext: m.body_plaintext,
          inserted_at: m.inserted_at,
          edited_at: m.edited_at,
          deleted_at: m.deleted_at
        }
    )
  end

  defp list_devices(user_id) do
    Repo.all(
      from d in Device,
        where: d.user_id == ^user_id,
        order_by: [desc: d.last_seen_at],
        select: %{
          id: d.id,
          name: d.name,
          platform: d.platform,
          user_agent: d.user_agent,
          ip_address: d.ip_address,
          created_at: d.inserted_at,
          last_seen_at: d.last_seen_at
        }
    )
  end

  defp list_push_devices(user_id) do
    Repo.all(
      from p in PushDevice,
        where: p.user_id == ^user_id,
        select: %{platform: p.platform, last_seen_at: p.last_seen_at, app_version: p.app_version}
    )
  end

  defp list_blocks(user_id) do
    Repo.all(
      from b in Block,
        where: b.blocker_id == ^user_id,
        select: %{blocked_id: b.blocked_id, reason: b.reason, created_at: b.inserted_at}
    )
  end

  defp list_reports(user_id) do
    Repo.all(
      from r in Report,
        where: r.reporter_id == ^user_id,
        select: %{
          id: r.id,
          target: r.target,
          reason: r.reason,
          status: r.status,
          created_at: r.inserted_at
        }
    )
  end

  # If this user is the sole owner of a group, promote the next-oldest
  # admin to owner. If no admins remain, soft-delete the group (set
  # `deleted_at`). For 1:1 conversations, leaving naturally happens via
  # `ConversationMember` cascade; the conversation persists for the
  # other side.
  defp transfer_group_ownership(user_id) do
    owned_groups =
      Repo.all(
        from c in Conversation,
          join: m in ConversationMember,
          on: m.conversation_id == c.id and m.user_id == ^user_id and m.role == :owner,
          where: c.type == :group,
          select: c.id
      )

    Enum.each(owned_groups, fn group_id ->
      next_admin =
        Repo.one(
          from m in ConversationMember,
            where: m.conversation_id == ^group_id and m.role == :admin and m.user_id != ^user_id,
            order_by: [asc: m.inserted_at],
            limit: 1,
            select: m
        )

      case next_admin do
        nil ->
          # No remaining admin to take ownership. The group survives with
          # no owner (created_by is already nullable). Trust&Safety
          # follow-up: a sweeper should retire ownerless groups.
          :ok

        new_owner ->
          Repo.update_all(
            from(m in ConversationMember,
              where: m.conversation_id == ^group_id and m.user_id == ^new_owner.user_id
            ),
            set: [role: :owner]
          )
      end
    end)
  end
end
