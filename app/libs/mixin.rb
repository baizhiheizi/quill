# frozen_string_literal: true

# Quill's adapter for the Mixin Network. Everything that has to agree with
# Mixin's own conventions — the transfer idempotency key and the payment memo
# protocol (`Mixin::Memo`) — lives here, so there is exactly one place that
# knows them.
module Mixin
  # Derives the idempotency key for a transfer from the ids of the parties
  # involved. Every persisted `trace_id` on a Transfer is one of these, so the
  # derivation may not change shape: re-running distribution must keep finding
  # the same row rather than minting a second one.
  #
  # mixin_bot 4.0 fixed `MixinBot::Utils.unique_uuid` to sort its arguments
  # before folding (the old `uuids.sort` discarded its result), which changes
  # the key for three or more parts. Quill's reader-revenue salt passes the
  # early order ids plus the purchase trace id, so persisted trace_ids use the
  # pre-4.0 left-to-right fold. Keep that fold explicit here rather than
  # delegating to the gem's now order-independent helper. Two-part keys are
  # unchanged because `generate_unique_uuid` already sorts its pair.
  def self.trace_key(*parts)
    uuids = parts.flatten.compact
    uuids.drop(1).reduce(uuids.first) do |acc, uuid|
      MixinBot::Utils.generate_unique_uuid(acc, uuid)
    end
  end
end
