class SesNotificationsController < ActionController::Base
  skip_forgery_protection only: :create

  def create
    return head :payload_too_large if request.content_length > 512.kilobytes
    account = ChannelAccount.find_by(id: request.path_parameters[:account_id], provider: "aws_ses")
    return head :not_found unless account

    body = request.body.read(512.kilobytes + 1)
    return head :payload_too_large if body && body.bytesize > 512.kilobytes
    notification = Ses::Notification.verify(body.to_s, account)
    return head :forbidden unless notification

    head(notification.record ? :no_content : :unprocessable_content)
  end
end
