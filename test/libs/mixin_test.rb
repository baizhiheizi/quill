# frozen_string_literal: true

require "test_helper"

class MixinTest < ActiveSupport::TestCase
  setup do
    @a = "0a0a0a0a-0a0a-0a0a-0a0a-0a0a0a0a0a0a"
    @b = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    @c = "cccccccc-cccc-cccc-cccc-cccccccccccc"
  end

  test "trace_key is the mixin_bot pair derivation" do
    assert_equal MixinBot::Utils.unique_uuid(@a, @b), Mixin.trace_key(@a, @b)
  end

  test "trace_key matches the other gem interface for a fully supplied pair" do
    # `QuillBot.api.unique_uuid(user_id, opponent_id)` resolves to
    # `MixinBot.utils.unique_uuid(user_id, opponent_id)`. Two-part keys are
    # unchanged in mixin_bot 4.0, so every persisted pair key still matches.
    assert_equal Mixin.trace_key(@a, @b), MixinBot::Utils.unique_uuid(@a, @b)
    assert_equal Mixin.trace_key(@b, @a), MixinBot::Utils.unique_uuid(@b, @a)
  end

  test "trace_key is order-independent for two parts and preserves the legacy salt fold" do
    assert_equal Mixin.trace_key(@a, @b), Mixin.trace_key(@b, @a)
    assert_equal "2f4d4dbf-f038-3b11-97bf-d51674c0c72a", Mixin.trace_key(@a, @b, @c)
    assert_equal "998750be-96a8-3a55-a344-ab9b9b5f2a75", Mixin.trace_key(@a, @c, @b)
    assert_equal "86319909-ef4e-3bcd-89f9-f26c059adfef", Mixin.trace_key(@c, @b, @a)
    assert_not_equal Mixin.trace_key(@a, @b, @c), Mixin.trace_key(@c, @b, @a)
  end

  test "trace_key preserves the caller's argument order for a salt" do
    salt = [ @a, @c, @b ]

    assert_equal "998750be-96a8-3a55-a344-ab9b9b5f2a75", Mixin.trace_key(*salt)
    assert_not_equal MixinBot::Utils.unique_uuid(*salt), Mixin.trace_key(*salt)
  end
end
