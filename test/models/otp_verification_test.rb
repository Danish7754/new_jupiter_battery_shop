require "test_helper"

class OtpVerificationTest < ActiveSupport::TestCase
  setup do
    freeze_time
    @otp = OtpVerification.new(
      phone: "9876543210",
      otp_digest: "test-digest",
      expires_at: 5.minutes.from_now
    )
  end

  test "OTP with required attributes is valid" do
    assert_predicate @otp, :valid?
  end

  test "phone is required" do
    @otp.phone = "   "

    assert_not @otp.valid?
    assert @otp.errors.of_kind?(:phone, :blank)
  end

  test "OTP digest is required" do
    @otp.otp_digest = nil

    assert_not @otp.valid?
    assert @otp.errors.of_kind?(:otp_digest, :blank)
  end

  test "expiry is required" do
    @otp.expires_at = nil

    assert_not @otp.valid?
    assert @otp.errors.of_kind?(:expires_at, :blank)
  end

  test "attempts defaults to zero" do
    assert_equal 0, @otp.attempts
  end

  test "negative attempts are invalid" do
    @otp.attempts = -1

    assert_not @otp.valid?
    assert @otp.errors.of_kind?(:attempts, :greater_than_or_equal_to)
  end

  test "decimal attempts are invalid" do
    @otp.attempts = 1.5

    assert_not @otp.valid?
    assert @otp.errors.of_kind?(:attempts, :not_an_integer)
  end

  test "phone normalization trims surrounding whitespace" do
    @otp.phone = "  9876543210  "

    assert_equal "9876543210", @otp.phone
  end

  test "OTP is unusable when its expiry time is reached" do
    @otp.expires_at = Time.current

    assert_predicate @otp, :expired?
    assert_not @otp.usable?
  end

  test "verified OTP is unusable" do
    @otp.verified_at = Time.current

    assert_predicate @otp, :verified?
    assert_not @otp.usable?
  end

  test "consumed OTP is unusable" do
    @otp.consumed_at = Time.current

    assert_predicate @otp, :consumed?
    assert_not @otp.usable?
  end

  test "maximum attempts is three" do
    assert_equal 3, OtpVerification::MAX_ATTEMPTS
  end

  test "OTP is still usable after two attempts" do
    @otp.attempts = 2

    assert_not @otp.attempts_exceeded?
    assert_predicate @otp, :usable?
  end

  test "OTP is unusable after three attempts" do
    @otp.attempts = 3

    assert_predicate @otp, :attempts_exceeded?
    assert_not @otp.usable?
  end

  test "fresh OTP is usable" do
    assert_predicate @otp, :usable?
  end

  test "for_phone returns only records for the normalized phone" do
    @otp.save!
    another_match = @otp.dup
    another_match.save!
    different_phone_otp = @otp.dup
    different_phone_otp.update!(phone: "9876543211")

    matching_ids = OtpVerification.for_phone("  #{@otp.phone}  ").ids

    assert_equal [@otp.id, another_match.id].sort, matching_ids.sort
    assert_not_includes matching_ids, different_phone_otp.id
  end

  test "unexpired excludes OTPs expiring now or earlier" do
    @otp.save!
    [Time.current, 1.minute.ago].each do |expires_at|
      expired_otp = @otp.dup
      expired_otp.update!(expires_at: expires_at)
    end

    assert_equal [@otp.id], OtpVerification.unexpired.ids
  end

  test "unconsumed excludes consumed OTPs" do
    @otp.save!
    consumed_otp = @otp.dup
    consumed_otp.update!(consumed_at: Time.current)

    assert_includes OtpVerification.unconsumed.ids, @otp.id
    assert_not_includes OtpVerification.unconsumed.ids, consumed_otp.id
  end

  test "latest_first sorts by creation time then ID descending" do
    @otp.save!
    same_time_otp = @otp.dup
    same_time_otp.save!
    older_otp = @otp.dup
    older_otp.update!(created_at: 1.minute.ago)

    assert_equal [same_time_otp.id, @otp.id, older_otp.id],
      OtpVerification.where(id: [@otp.id, same_time_otp.id, older_otp.id]).latest_first.ids
  end
end
