defmodule Messaging.AccountsTest do
  use Messaging.DataCase, async: false

  import Mox

  alias Messaging.Accounts
  alias Messaging.Accounts.{OtpChallenge, User}
  alias Messaging.SMS.MockAdapter

  setup :verify_on_exit!

  @phone_raw "+14155552671"

  describe "normalize_phone/1" do
    test "accepts a valid E.164 number" do
      assert {:ok, "+14155552671"} = Accounts.normalize_phone(@phone_raw)
    end

    test "rejects gibberish" do
      assert {:error, :invalid_phone} = Accounts.normalize_phone("not-a-phone")
      assert {:error, :invalid_phone} = Accounts.normalize_phone("")
      assert {:error, :invalid_phone} = Accounts.normalize_phone(123)
    end

    test "rejects numbers without country code" do
      assert {:error, :invalid_phone} = Accounts.normalize_phone("5551234567")
    end
  end

  describe "request_otp/1" do
    test "creates a challenge and dispatches SMS" do
      expect(MockAdapter, :send_sms, fn @phone_raw, body ->
        assert body =~ ~r/\d{6}/
        :ok
      end)

      assert {:ok, challenge_id} = Accounts.request_otp(@phone_raw)
      assert is_binary(challenge_id)

      challenge = Repo.get!(OtpChallenge, challenge_id)
      assert challenge.phone_e164 == @phone_raw
      assert challenge.code_hash != nil
      assert challenge.attempts == 0
      assert challenge.consumed_at == nil
      assert DateTime.compare(challenge.expires_at, DateTime.utc_now()) == :gt
    end

    test "rejects invalid phone numbers without hitting DB" do
      assert {:error, :invalid_phone} = Accounts.request_otp("garbage")
      assert Repo.aggregate(OtpChallenge, :count) == 0
    end

    test "propagates SMS adapter errors" do
      expect(MockAdapter, :send_sms, fn _, _ -> {:error, :rate_limited} end)
      assert {:error, :rate_limited} = Accounts.request_otp(@phone_raw)
    end
  end

  describe "verify_otp/2" do
    setup do
      code = "123456"
      challenge = insert_challenge(@phone_raw, code)
      {:ok, code: code, challenge: challenge}
    end

    test "returns the (newly created) user on first valid verification", %{code: code} do
      assert Accounts.get_user_by_phone(@phone_raw) == nil

      assert {:ok, %User{} = user} = Accounts.verify_otp(@phone_raw, code)
      assert user.phone_e164 == @phone_raw

      # Idempotent for the same caller — but in practice the challenge is consumed,
      # so a second verify with the same code must fail.
      assert {:error, :invalid} = Accounts.verify_otp(@phone_raw, code)
    end

    test "returns the existing user on subsequent verifications", %{code: code} do
      {:ok, first} = Accounts.verify_otp(@phone_raw, code)

      # New challenge for the second attempt
      new_code = "654321"
      insert_challenge(@phone_raw, new_code)

      assert {:ok, second} = Accounts.verify_otp(@phone_raw, new_code)
      assert second.id == first.id
    end

    test "rejects an incorrect code with :invalid", %{} do
      assert {:error, :invalid} = Accounts.verify_otp(@phone_raw, "000000")
    end

    test "returns :too_many_attempts after the 5th failure", %{} do
      for _ <- 1..5, do: assert({:error, :invalid} = Accounts.verify_otp(@phone_raw, "000000"))
      assert {:error, :too_many_attempts} = Accounts.verify_otp(@phone_raw, "000000")
    end

    test "returns :expired after the challenge TTL has passed", %{
      challenge: challenge,
      code: code
    } do
      # Force-expire the challenge
      challenge
      |> Ecto.Changeset.change(%{expires_at: DateTime.add(DateTime.utc_now(), -10, :second)})
      |> Repo.update!()

      assert {:error, :expired} = Accounts.verify_otp(@phone_raw, code)
    end

    test "rejects invalid phone numbers" do
      assert {:error, :invalid_phone} = Accounts.verify_otp("garbage", "123456")
    end
  end

  describe "update_profile/2" do
    setup do
      {:ok, user} = create_user(@phone_raw)
      {:ok, user: user}
    end

    test "updates display_name and avatar_url", %{user: user} do
      assert {:ok, updated} =
               Accounts.update_profile(user, %{
                 display_name: "Alice",
                 avatar_url: "https://x/y.png"
               })

      assert updated.display_name == "Alice"
      assert updated.avatar_url == "https://x/y.png"
    end

    test "rejects oversize fields", %{user: user} do
      assert {:error, %Ecto.Changeset{}} =
               Accounts.update_profile(user, %{display_name: String.duplicate("a", 101)})
    end
  end

  describe "lookups" do
    test "get_user/1 and get_user_by_phone/1" do
      {:ok, user} = create_user(@phone_raw)
      assert Accounts.get_user(user.id).id == user.id
      assert Accounts.get_user_by_phone(@phone_raw).id == user.id
      assert Accounts.get_user_by_phone("+19990000000") == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp insert_challenge(phone, code) do
    %OtpChallenge{}
    |> OtpChallenge.create_changeset(%{
      phone_e164: phone,
      code_hash: Pbkdf2.hash_pwd_salt(code),
      expires_at: DateTime.add(DateTime.utc_now(), 5 * 60, :second)
    })
    |> Repo.insert!()
  end

  defp create_user(phone) do
    %User{}
    |> User.registration_changeset(%{phone_e164: phone})
    |> Repo.insert()
  end
end
