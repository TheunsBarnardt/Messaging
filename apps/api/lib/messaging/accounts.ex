defmodule Messaging.Accounts do
  @moduledoc """
  Public API for the Accounts bounded context: phone-OTP authentication and
  user profile management.

  All inputs to `request_otp/1` and `verify_otp/2` go through phone-number
  normalisation (E.164) before any DB lookup, so we never end up with
  duplicate users for the same logical number.
  """

  import Ecto.Query, warn: false
  alias Messaging.Repo
  alias Messaging.Accounts.{OtpChallenge, User}

  @otp_ttl_seconds 5 * 60
  @max_otp_attempts 5

  # ---------------------------------------------------------------------------
  # Lookups
  # ---------------------------------------------------------------------------

  @spec get_user(Ecto.UUID.t()) :: User.t() | nil
  def get_user(id) when is_binary(id), do: Repo.get(User, id)

  @spec get_user_by_phone(String.t()) :: User.t() | nil
  def get_user_by_phone(phone_e164) when is_binary(phone_e164) do
    Repo.get_by(User, phone_e164: phone_e164)
  end

  # ---------------------------------------------------------------------------
  # OTP — request
  # ---------------------------------------------------------------------------

  @doc """
  Generates a 6-digit OTP, persists a hashed copy, and dispatches it via the
  configured SMS adapter. Returns the challenge id on success.
  """
  @spec request_otp(String.t()) ::
          {:ok, Ecto.UUID.t()} | {:error, :invalid_phone | term()}
  def request_otp(raw_phone) do
    start = System.monotonic_time()

    result =
      with {:ok, phone_e164} <- normalize_phone(raw_phone),
           {:ok, code} <- {:ok, generate_otp()},
           {:ok, challenge} <- insert_challenge(phone_e164, code),
           :ok <- deliver_sms(phone_e164, code) do
        {:ok, challenge.id}
      end

    duration = System.monotonic_time() - start

    :telemetry.execute(
      [:messaging, :accounts, :otp_requested],
      %{duration: duration},
      %{result: result_tag(result)}
    )

    result
  end

  defp insert_challenge(phone_e164, code) do
    expires_at =
      DateTime.utc_now()
      |> DateTime.add(@otp_ttl_seconds, :second)

    %OtpChallenge{}
    |> OtpChallenge.create_changeset(%{
      phone_e164: phone_e164,
      code_hash: hash_code(code),
      expires_at: expires_at
    })
    |> Repo.insert()
  end

  defp deliver_sms(phone_e164, code) do
    body = "Your verification code is #{code}. It expires in 5 minutes."
    Messaging.SMS.send_sms(phone_e164, body)
  end

  # ---------------------------------------------------------------------------
  # OTP — verify
  # ---------------------------------------------------------------------------

  @doc """
  Validates a code against the most recent active challenge for the given
  phone. On success either creates the user (first sign-in) or returns the
  existing one. On failure consumes one attempt and may invalidate the
  challenge.
  """
  @spec verify_otp(String.t(), String.t()) ::
          {:ok, User.t()}
          | {:error, :invalid | :expired | :too_many_attempts | :invalid_phone}
  def verify_otp(raw_phone, code) do
    result =
      with {:ok, phone_e164} <- normalize_phone(raw_phone),
           {:ok, _challenge} <- check_otp(phone_e164, code) do
        find_or_create_user(phone_e164)
      end

    :telemetry.execute(
      [:messaging, :accounts, :otp_verified],
      %{count: 1},
      %{result: result_tag(result)}
    )

    result
  end

  defp result_tag({:ok, _}), do: :ok
  defp result_tag({:error, reason}), do: reason

  defp check_otp(phone_e164, code) do
    case load_active_challenge(phone_e164) do
      nil -> {:error, :invalid}
      challenge -> evaluate_challenge(challenge, code)
    end
  end

  defp load_active_challenge(phone_e164) do
    now = DateTime.utc_now()

    OtpChallenge
    |> where([c], c.phone_e164 == ^phone_e164 and is_nil(c.consumed_at))
    |> order_by([c], desc: c.inserted_at)
    |> limit(1)
    |> Repo.one()
    |> case do
      nil ->
        nil

      %OtpChallenge{expires_at: expires_at} = challenge ->
        if DateTime.compare(expires_at, now) == :lt do
          # Mark expired challenge as consumed so it can't be re-used.
          consume!(challenge)
          %{challenge | consumed_at: now}
        else
          challenge
        end
    end
  end

  defp evaluate_challenge(%OtpChallenge{consumed_at: %DateTime{}}, _code),
    do: {:error, :expired}

  defp evaluate_challenge(%OtpChallenge{attempts: attempts} = challenge, _code)
       when attempts >= @max_otp_attempts do
    consume!(challenge)
    {:error, :too_many_attempts}
  end

  defp evaluate_challenge(%OtpChallenge{} = challenge, code) do
    if Pbkdf2.verify_pass(code, challenge.code_hash) do
      consume!(challenge)
      {:ok, challenge}
    else
      bump_attempts!(challenge)
      {:error, :invalid}
    end
  end

  defp consume!(%OtpChallenge{} = challenge) do
    challenge
    |> Ecto.Changeset.change(%{consumed_at: DateTime.utc_now()})
    |> Repo.update!()
  end

  defp bump_attempts!(%OtpChallenge{} = challenge) do
    challenge
    |> Ecto.Changeset.change(%{attempts: challenge.attempts + 1})
    |> Repo.update!()
  end

  defp find_or_create_user(phone_e164) do
    case get_user_by_phone(phone_e164) do
      %User{} = user ->
        {:ok, user}

      nil ->
        %User{}
        |> User.registration_changeset(%{phone_e164: phone_e164})
        |> Repo.insert()
    end
  end

  # ---------------------------------------------------------------------------
  # Profile updates
  # ---------------------------------------------------------------------------

  @spec update_profile(User.t(), map()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def update_profile(%User{} = user, attrs) do
    user
    |> User.profile_changeset(attrs)
    |> Repo.update()
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  @doc "Normalises a raw phone string to E.164 (e.g. \"+15551234567\")."
  @spec normalize_phone(String.t()) :: {:ok, String.t()} | {:error, :invalid_phone}
  def normalize_phone(raw) when is_binary(raw) do
    case ExPhoneNumber.parse(raw, "ZZ") do
      {:ok, parsed} ->
        if ExPhoneNumber.is_valid_number?(parsed) do
          {:ok, ExPhoneNumber.format(parsed, :e164)}
        else
          {:error, :invalid_phone}
        end

      _ ->
        {:error, :invalid_phone}
    end
  end

  def normalize_phone(_), do: {:error, :invalid_phone}

  defp generate_otp do
    (:rand.uniform(1_000_000) - 1)
    |> Integer.to_string()
    |> String.pad_leading(6, "0")
  end

  defp hash_code(code), do: Pbkdf2.hash_pwd_salt(code)
end
