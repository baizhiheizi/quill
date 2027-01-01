# frozen_string_literal: true

require "openssl"

# == Schema Information
#
# Table name: article_snapshots
# Database name: primary
#
#  id           :bigint           not null, primary key
#  article_uuid :uuid
#  raw          :json
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#
# Indexes
#
#  index_article_snapshots_on_article_uuid  (article_uuid)
#

class ArticleSnapshot < ApplicationRecord
  include AASM

  store_accessor :raw, %w[title intro content digest]

  belongs_to :article, primary_key: :uuid, foreign_key: :article_uuid, inverse_of: :snapshots

  before_validation :set_defaults, on: :create

  delegate :author, to: :article

  private

  def set_defaults
    return unless new_record?

    assign_attributes(
      raw: article.as_json.merge(
        "content" => article.content_body,
        digest: OpenSSL::Digest.new("SHA3-256").hexdigest(article.content_body)
      )
    )
  end
end
