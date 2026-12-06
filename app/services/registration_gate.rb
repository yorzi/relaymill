class RegistrationGate
  def self.open_for?(code)
    return true if ENV["REGISTRATION_OPEN"] == "true"
    return false if code.blank?

    ENV.fetch("INVITE_CODES", "").split(",").map(&:strip).reject(&:empty?).any? do |allowed|
      ActiveSupport::SecurityUtils.secure_compare(allowed, code)
    end
  end
end
