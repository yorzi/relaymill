require "mail"

class PasswordRecoveryJob < ApplicationJob
  self.log_arguments = false

  def perform(user_id, version, requested_at)
    sender = RelayMill::Senders::SmtpSettings.for_password_recovery
    return unless sender && requested_at.between?(15.minutes.ago.to_i, Time.current.to_i)

    user = User.find_by(id: user_id)
    return unless user && user.updated_at.utc.iso8601(6) == version

    # Generate the code only at delivery. Neither job arguments nor a URL
    # carry the email address or the reset token.
    message = Mail.new
    message.charset = "UTF-8"
    message.from = sender.from_address
    message.to = user.email_address
    message.subject = user.locale == "zh-CN" ? "重置 RelayMill 密码" : "Reset your RelayMill password"
    message.body = instructions(user)
    sender.connect do |smtp|
      smtp.send_message(message.encoded, sender.from_address, user.email_address) unless Broadcasts.dispatch_paused?
    end
  rescue Net::SMTPError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError
    # A server response can contain the address. Do not log its text or
    # automatically send another code after an uncertain submission.
    Rails.logger.warn("Password recovery mail could not be confirmed")
  end

  private

  def instructions(user)
    if user.locale == "zh-CN"
      "请在原来的 RelayMill 密码重置页面粘贴下方的完整代码。代码在 15 分钟后失效。若非本人申请，请忽略本邮件。\n\n#{user.password_reset_token}"
    else
      "Paste the full code below into the RelayMill password reset form you opened. It expires in 15 minutes. If you did not request this, ignore this email.\n\n#{user.password_reset_token}"
    end
  end
end
