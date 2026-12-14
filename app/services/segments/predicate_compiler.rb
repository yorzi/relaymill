module Segments
  class PredicateCompiler
    TEXT_FIELDS = %w[contacts.name contacts.email_domain contacts.locale].freeze
    COMPARISONS = { "eq" => "=", "neq" => "!=", "gt" => ">", "gte" => ">=", "lt" => "<", "lte" => "<=" }.freeze

    def initialize(predicate, now: Time.current)
      @binds = []
      @now = now
      @sql = compile_group(predicate, 1, "predicate")
    end

    def matches(workspace)
      Contact.where(workspace_id: workspace.id).where(Arel.sql(@sql, *@binds))
    end

    private

    def error(path, key)
      raise InvalidPredicateError.new(path, I18n.t!("segments.errors.#{key}"))
    end

    def compile_group(node, depth, path)
      error(path, :depth) if depth > 3
      unless node.is_a?(Hash) && node.keys.sort == %w[op rules] && %w[AND OR].include?(node["op"])
        error(path, :group)
      end
      rules = node["rules"]
      error(path, :size) unless rules.is_a?(Array) && rules.size.between?(1, 20)

      fragments = rules.each_with_index.map do |child, index|
        child_path = "#{path}.rules[#{index}]"
        if child.is_a?(Hash) && child.key?("op")
          compile_group(child, depth + 1, child_path)
        else
          rule(child, child_path)
        end
      end
      "(" + fragments.join(node["op"] == "AND" ? " AND " : " OR ") + ")"
    end

    def rule(node, path)
      unless node.is_a?(Hash) && (node.keys - %w[field operator value]).empty?
        error(path, :rule)
      end
      field, op, value = node.values_at("field", "operator", "value")
      error(path, :field) unless field.is_a?(String)
      case field
      when *TEXT_FIELDS
        scalar(field, op, value, path, :text)
      when "contacts.created_at"
        scalar("contacts.created_at", op, value, path, :time)
      when /\Acustom\.([a-z][a-z0-9_]{0,63})\z/
        custom_rule("$.#{$1}", op, value, path)
      when "contacts.tags"
        return presence("json_array_length(contacts.tags) > 0", op, value, path) if %w[exists not_exists].include?(op)
        error(path, :tags) unless op == "contains" && value.is_a?(String)
        @binds << value
        "EXISTS (SELECT 1 FROM json_each(contacts.tags) tag WHERE tag.value = ?)"
      when /\Achannel\.([a-z]+)\.active\z/
        type = $1
        error(path, :channel) unless ChannelIdentity::CHANNELS.key?(type)
        @binds << type
        active = "EXISTS (SELECT 1 FROM channel_identities ci WHERE ci.workspace_id = contacts.workspace_id AND ci.contact_id = contacts.id AND ci.channel_type = ? AND ci.subscribed = 1)"
        return presence(active, op, value, path) if %w[exists not_exists].include?(op)
        error(path, :boolean) unless %w[eq neq].include?(op) && [ true, false ].include?(value)
        (op == "eq") == value ? active : "NOT (#{active})"
      else
        error(path, :unknown)
      end
    end

    def custom_rule(json_path, op, value, path)
      extract = "json_extract(contacts.custom_attributes, ?)"
      if %w[in not_in].include?(op)
        error(path, :list) unless value.is_a?(Array) && !value.empty?
        values = value.map { |item| operand(item, :custom, path) }
        # json_extract returns 1 and 0 for booleans. Preserve the JSON type when testing membership.
        @binds.push(json_path, JSON.generate(values))
        member = "EXISTS (SELECT 1 FROM json_each(?) item WHERE item.atom = attr.atom AND " \
          "(item.type = attr.type OR (item.type IN ('integer', 'real') AND attr.type IN ('integer', 'real'))))"
        return "EXISTS (SELECT 1 FROM json_tree(contacts.custom_attributes, ?) attr WHERE attr.parent IS NULL " \
          "AND attr.type IN ('text', 'integer', 'real', 'true', 'false') AND #{op == "in" ? member : "NOT #{member}"})"
      end

      if %w[exists not_exists].include?(op)
        @binds << json_path
        return presence("#{extract} IS NOT NULL", op, value, path)
      end
      types = case value
      when Numeric then "('integer', 'real')"
      when true, false then "('true', 'false')"
      else "('text')"
      end
      @binds.push(json_path, json_path)
      comparison = scalar(extract, op, value, path, :custom)
      "(json_type(contacts.custom_attributes, ?) IN #{types} AND #{comparison})"
    end

    def presence(expression, op, value, path)
      error(path, :presence) unless value.nil?
      op == "exists" ? expression : "NOT (#{expression})"
    end

    def scalar(expression, op, value, path, kind)
      case op
      when "exists", "not_exists"
        presence("#{expression} IS NOT NULL", op, value, path)
      when "within_days"
        error(path, :days) unless kind == :time && value.is_a?(Integer) && value.between?(1, 365_000)
        @binds.push((@now - value.days).utc, @now.utc)
        "#{expression} BETWEEN ? AND ?"
      when "contains"
        error(path, :contains) unless kind != :time && value.is_a?(String)
        @binds << value
        "instr(#{expression}, ?) > 0"
      when "in", "not_in"
        error(path, :list) unless value.is_a?(Array) && !value.empty?
        # A bound JSON array uses one SQLite variable even for a long list.
        values = value.map { |item| operand(item, kind, path) }
        @binds << JSON.generate(values)
        "#{expression} #{op == "in" ? "IN" : "NOT IN"} (SELECT value FROM json_each(?))"
      else
        comparison = COMPARISONS[op] || error(path, :comparison)
        @binds << operand(value, kind, path)
        "#{expression} #{comparison} ?"
      end
    end

    def operand(value, kind, path)
      if kind == :time
        error(path, :zone) unless value.is_a?(String) && value.match?(/(?:Z|[+-]\d\d:\d\d)\z/)
        time = Time.iso8601(value).utc
        return time.strftime("%Y-%m-%d %H:%M:%S") + (time.usec.zero? ? "" : time.strftime(".%6N"))
      end
      return value if value.is_a?(String)
      if kind == :custom && value.is_a?(Integer)
        error(path, :integer) unless (-(2**63)...2**63).cover?(value)
        return value
      end
      return value if kind == :custom && ((value.is_a?(Float) && value.finite?) || [ true, false ].include?(value))
      error(path, :type)
    rescue ArgumentError => exception
      raise if exception.is_a?(InvalidPredicateError)
      error(path, :time)
    end
  end
end
