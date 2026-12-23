module Broadcasts
  # A preview for the signed-in operator never needs a stored contact or a
  # marketing delivery. The revision covers the rendered parts sent to the
  # adapter and changes even on a same-address sender rotation.
  class TestCopy
    attr_reader :message

    def initialize(broadcast, user)
      @broadcast = broadcast
      @user = user
      @account = broadcast.channel_account
      reader = Contact.new(name: "Test reader", locale: user.locale)
      identity = reader.build_identity(channel_type: "email", address: user.email_address)
      rendered = EmailMessage.render(broadcast, identity)
      # The test prefix must never turn an empty subject into a valid one.
      @content_error = rendered.content_error
      @message = rendered.with(subject: "[Test] #{rendered.subject}")
    end

    def ready?
      @content_error.nil? && @account && @account.workspace_id == @broadcast.workspace_id &&
        @account.draft_sender? && @account.test_sender_available?
    end

    def incomplete_message
      I18n.t("mail_preview.#{@content_error || :incomplete}")
    end

    def revision
      return unless ready?

      Digest::SHA256.hexdigest(JSON.generate([
        @broadcast.workspace_id, @broadcast.id, @broadcast.email_format,
        @user.id, @user.email_address, @user.locale,
        @account.cache_key_with_version, @account.sender_snapshot,
        message.subject, message.text, message.html
      ]))
    end

    def deliver(revision:)
      return :paused if Broadcasts.dispatch_paused?
      return :configuration if @account && (!@account.draft_sender? || !@account.test_sender_available?)
      return :incomplete unless ready?
      return :changed unless revision == self.revision

      RelayMill::Senders::Registry.fetch(@account.provider).test_message(account: @account, user: @user,
        subject: message.subject, text: message.text, html: message.html)
    end
  end
end
