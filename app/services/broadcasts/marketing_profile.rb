module Broadcasts
  class MarketingProfile
    ORIGIN = %r{\Ahttps://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}\z}
    PLACEHOLDER = /\b(?:placeholder|your (?:postal )?address|tbd|todo|n\/?a|example|sample|lorem ipsum|test address|123 main st(?:reet)?)\b|占位|示例|待填|请填写|[{}<>\[\]]|[[:cntrl:]]/i

    def self.settings(account)
      return account.extension_marketing_settings if account.extension_sender?

      if account.smtp?
        settings = RelayMill::Senders::SmtpSettings.for_account(account)
        raise BroadcastApproval::InvalidSubmission, I18n.t("broadcast_error.smtp") unless settings

        return settings.marketing
      end

      Rails.application.config.x.ses_marketing["channel_#{account.id}".to_sym]
    rescue ActiveRecord::Encryption::Errors::Base
      raise BroadcastApproval::InvalidSubmission, I18n.t("broadcast_error.encryption")
    end

    # Only the instance operator may attest to the sender, postal address and
    # DKIM coverage of BOTH headers for this exact channel configuration.
    def self.for(account)
      config = settings(account)
      return unless config && config[:enabled] == true

      if issues(account, config).any?
        raise BroadcastApproval::InvalidSubmission, I18n.t("broadcast_error.marketing")
      end

      profile = { "postal_address" => config[:postal_address].strip, "public_origin" => config[:public_origin],
        "channel_revision" => config[:channel_revision] }
      profile["track_engagement"] = true if config[:tracking_enabled] == true
      if account.extension_sender?
        # The public fingerprint scopes receipts without putting secrets in an approval.
        return profile.merge("receipt_route" => receipt_route(account, config.fetch(:receipt_scope)))
      end
      return profile.merge("reply_to" => account.reply_to) if account.smtp?

      profile.merge("topic_arn" => config[:topic_arn], "configuration_set" => config[:configuration_set])
    end

    # Local checks only. Never return operator configuration to the view.
    def self.diagnostics(account)
      config = settings(account)
      return [ :disabled ] unless config && config[:enabled] == true

      findings = issues(account, config)
      return findings unless account.ses?

      # Certificate provisioning is checked independently on the receipt path.
      certificates = config[:signing_certificates]
      findings << :receipts unless certificates.is_a?(Hash) && certificates.values.any? { |pem| pem.is_a?(String) && pem.present? }
      findings
    end

    def self.receipt_route(account, scope)
      [ account.provider, account.workspace_id, account.id, scope ].join(":")
    end

    # Check the saved receipt route before enabling marketing. Never take a
    # configuration set name or topic from a diagnostic request.
    def self.ses_feedback(account)
      config = settings(account)
      return unless account.provider == "aws_ses" && config.is_a?(Hash)
      return if issues(account, config).intersect?(%i[sender configuration_set topic])

      config.slice(:configuration_set, :topic_arn)
    end

    def self.issues(account, config)
      findings = []
      if account.extension_sender?
        findings << :sender unless config[:channel_revision] == account.updated_at.utc.iso8601(6)
        scope = config[:receipt_scope]
        findings << :receipts unless config[:feedback_verified] == true && scope.is_a?(String) && scope.match?(/\A[a-f0-9]{64}\z/)
      elsif account.smtp?
        findings << :smtp_sender unless config[:channel_revision] == account.updated_at.utc.iso8601(6)
      elsif !(account.provider == "aws_ses" && config[:workspace_id] == account.workspace_id &&
          config[:from_address] == account.from_address && config[:region] == account.region &&
          config[:channel_revision] == account.updated_at.utc.iso8601(6))
        findings << :sender
      end
      postal = config[:postal_address].is_a?(String) ? config[:postal_address].strip : ""
      unless config[:postal_address_verified] == true && postal.length.between?(8, 300) &&
          postal.match?(/[[:alpha:]]/) && !postal.match?(PLACEHOLDER)
        findings << :postal
      end
      findings << :dkim unless config[:dkim_headers_verified] == true
      findings << :origin unless config[:public_origin].is_a?(String) && ORIGIN.match?(config[:public_origin])
      return findings unless account.ses?

      set = config[:configuration_set]
      findings << :configuration_set unless set.is_a?(String) && set.match?(/\A[a-zA-Z0-9_-]{1,64}\z/)
      topic = config[:topic_arn]
      findings << :topic unless topic.is_a?(String) && account.region.is_a?(String) &&
        topic.match?(/\Aarn:aws:sns:#{Regexp.escape(account.region)}:\d{12}:[a-zA-Z0-9_-]{1,256}\z/)
      findings
    end
    private_class_method :issues
  end
end
