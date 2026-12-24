# frozen_string_literal: true

module MixinSafe
  class UtxoSelector
    MAX_UTXOS = 256
    PAGE_LIMIT = 500

    def self.call(api:, asset_id:, amount:)
      new(api:, asset_id:, amount:).call
    end

    def initialize(api:, asset_id:, amount:)
      @api = api
      @asset_id = asset_id
      @target_amount = amount.to_d
    end

    def call
      outputs = fetch_unspent_outputs
      fungible = outputs.reject { |output| output["inscription_hash"].present? }

      selected = select_outputs(fungible.sort_by { |output| output["amount"].to_d })
      total_in = sum_outputs(selected)

      if total_in < @target_amount && fungible.size > MAX_UTXOS
        selected = select_outputs(fungible.sort_by { |output| -output["amount"].to_d })
        total_in = sum_outputs(selected)
      end

      if total_in < @target_amount
        raise MixinBot::UtxoInsufficientError.new(
          "insufficient utxo",
          total_input: total_in,
          total_output: @target_amount,
          output_size: selected.size
        )
      end

      selected
    end

    private

    def fetch_unspent_outputs
      all = []
      seen_ids = Set.new
      offset = nil

      loop do
        params = { state: "unspent", asset: @asset_id, limit: PAGE_LIMIT, order: "ASC" }
        params[:offset] = offset if offset.present?

        response = @api.safe_outputs(**params)
        unless response.respond_to?(:[]) && response["error"].blank? && response["data"].is_a?(Array)
          raise MixinBot::TransientError, "Invalid safe_outputs response: #{response.inspect}"
        end

        page = response["data"]
        break if page.empty?

        added = 0
        page.each do |output|
          oid = output["output_id"]
          next if oid.present? && !seen_ids.add?(oid)

          all << output
          added += 1
        end

        break if page.length < PAGE_LIMIT || added.zero?

        last_seq = page.last["sequence"]
        break if last_seq.blank?

        next_offset = last_seq.to_i + 1
        break if offset.present? && next_offset <= offset.to_i

        offset = next_offset
      end

      all
    end

    def select_outputs(sorted_outputs)
      selected = []
      total = BigDecimal("0")

      sorted_outputs.each do |output|
        break if selected.size >= MAX_UTXOS

        selected << output
        total += output["amount"].to_d
        break if total >= @target_amount
      end

      selected
    end

    def sum_outputs(outputs)
      outputs.sum(BigDecimal("0")) { |output| output["amount"].to_d }
    end
  end
end
