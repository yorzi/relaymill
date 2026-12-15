require "ipaddr"

module RelayMill
  module PublicAddress
    RESERVED_V4 = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16
      172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16
      198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3].map { |range| IPAddr.new(range) }.freeze
    GLOBAL_V6 = IPAddr.new("2000::/3").freeze
    RESERVED_V6 = %w[2001::/23 2001:db8::/32 2002::/16 3fff::/20].map { |range| IPAddr.new(range) }.freeze

    def self.allowed?(address)
      return RESERVED_V4.none? { |range| range.include?(address) } if address.ipv4?

      GLOBAL_V6.include?(address) && RESERVED_V6.none? { |range| range.include?(address) }
    end
  end
end
