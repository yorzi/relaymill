require "aws-sdk-sesv2"

module Ses
  # Installed only on RelayMill's regional SES client. Check the wire response
  # before the SDK coerces JSON values or builds a provider error from them.
  class ResponseGuard < Seahorse::Client::Handler
    class Invalid < StandardError; end

    REJECTIONS = [ 400, 401, 403, 404, 429 ].freeze

    def call(context)
      @handler.call(context).on(200..599) { check!(context) }
    end

    private

    def check!(context)
      http = context.http_response
      status = http.status_code
      raise Invalid unless status == 200 || REJECTIONS.include?(status)

      bytes = http.body_contents
      data = bytes.empty? ? {} : JSON.parse(bytes, allow_duplicate_key: false)
      raise Invalid unless data.is_a?(Hash)

      if status == 200
        raise Invalid if http.headers["x-amzn-errortype"] || data.key?("__type") || data.key?("code")
        check_shape!(context.operation.output.shape, data)
      else
        raise Invalid if data.key?("MessageId")
        codes = [ data["__type"], data["code"], http.headers["x-amzn-errortype"] ].compact
        raise Invalid unless codes.all? { |code| code.is_a?(String) && code.match?(/\A(?:[\w.-]+#)?[\w.-]+(?::.*)?\z/) }
        raise Invalid if codes.map { |code| code.split(":", 2).first.split("#").last }.uniq.size > 1
        raise Invalid unless data.values_at("message", "Message", "error_description").compact.all?(String)
      end
    rescue JSON::ParserError
      raise Invalid, cause: nil
    end

    # Validate modeled fields only. New fields may arrive before an SDK update.
    def check_shape!(shape, value)
      case shape
      when Seahorse::Model::Shapes::StructureShape
        raise Invalid unless value.is_a?(Hash)
        value.each do |key, child|
          _, member = shape.member_by_location_name(key)
          check_shape!(member.shape, child) if member && !child.nil?
        end
      when Seahorse::Model::Shapes::ListShape
        raise Invalid unless value.is_a?(Array)
        value.each { |item| check_shape!(shape.member.shape, item) }
      when Seahorse::Model::Shapes::MapShape
        raise Invalid unless value.is_a?(Hash)
        value.each_value { |item| check_shape!(shape.value.shape, item) }
      when Seahorse::Model::Shapes::StringShape
        raise Invalid unless value.is_a?(String)
      when Seahorse::Model::Shapes::BooleanShape
        raise Invalid unless value == true || value == false
      when Seahorse::Model::Shapes::FloatShape
        raise Invalid unless value.is_a?(Numeric) || %w[Infinity -Infinity NaN].include?(value)
      when Seahorse::Model::Shapes::TimestampShape
        raise Invalid unless value.is_a?(Numeric) && value.finite?
      end
    end
  end
end
