# frozen_string_literal: true

class TransferProcessedNotifier < ApplicationNotifier
  notifies :transfer_processed

  required_param :transfer

  notification_methods do
    def transfer_type
      case params[:transfer].transfer_type.to_sym
      when :author_revenue
        t(".author_revenue")
      when :reader_revenue
        t(".reader_revenue")
      when :payment_refund
        t(".payment_refund")
      when :bonus
        t(".bonus")
      end
    end

    # V1 APP_CARD format (no legacy top-level `action` key) with explicit
    # `shareable: false` required for strict iOS V1 decoding.
    def data
      {
        app_id: notification_app_id,
        title: params[:transfer].price_tag.truncate(36),
        description: message.truncate(1024),
        actions: [
          {
            label: t(".view_snapshot"),
            color: "#4B7BEC",
            action: "mixin://snapshots?trace=#{params[:transfer].trace_id}"
          }
        ],
        shareable: false
      }
    end

    def notification_app_id
      RevenueBot.api&.client_id || QuillBot.api.client_id
    end

    def message
      [ t(".received"), params[:transfer].price_tag, transfer_type ].join(" ")
    end

    def icon_url
      params[:transfer].currency.icon_url
    end

    def url
      format(
        "%<host>s/snapshots/%<snapshot_id>s",
        host: "https://mixin.one",
        snapshot_id: params[:transfer].snapshot_id
      )
    end
  end
end
