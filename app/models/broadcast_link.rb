class BroadcastLink < ApplicationRecord
  belongs_to :broadcast
  encrypts :destination
  attr_readonly :broadcast_id, :fingerprint, :destination

  def self.register(broadcast, url)
    return unless valid_destination?(url)

    find_or_create_by!(broadcast: broadcast, fingerprint: Digest::SHA256.hexdigest(url)) do |link|
      link.destination = url
    end
  end

  def self.valid_destination?(url)
    return false unless url.is_a?(String) && url.ascii_only? && !url.match?(/[[:cntrl:]\s\\]/)

    parsed = URI.parse(url)
    parsed.is_a?(URI::HTTP) && parsed.host.present? && !parsed.userinfo && parsed.port.between?(1, 65535)
  rescue URI::InvalidURIError
    false
  end

  def verified_destination
    url = destination
    url if self.class.valid_destination?(url) && Digest::SHA256.hexdigest(url) == fingerprint
  end
end
