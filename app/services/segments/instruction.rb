require "strscan"

module Segments
  # Only fixed vocabulary and numbered references may leave the application.
  # Literal text (including unrecognized words) and custom field names remain
  # local for the lifetime of this request.
  class Instruction
    class Invalid < StandardError; end

    WORDS = {
      "contacts.locale" => %w[language locale 语言 语种],
      "contacts.name" => %w[name named 姓名 名字],
      "contacts.email_domain" => [ "email domain", "domain", "邮箱域名", "域名" ],
      "contacts.created_at" => [ "created", "joined", "registered", "signed up", "注册", "加入", "创建" ],
      "contacts.tags" => %w[tag tags tagged 标签],
      "channel.email.active" => %w[email emails newsletter 邮件 电子邮件 邮箱],
      "channel.phone.active" => %w[phone 手机 电话],
      "channel.feishu.active" => %w[feishu 飞书],
      "channel.wecom.active" => %w[wecom 企业微信],
      "channel.dingtalk.active" => %w[dingtalk 钉钉],
      "channel.slack.active" => %w[slack], "channel.telegram.active" => %w[telegram],
      "AND" => %w[and also 和 与 而且 并且 且 同时 以及],
      "OR" => %w[or 或者 或 任一],
      "NOT" => %w[not except excluding 排除 不含 不包括],
      "eq" => %w[is are equals = 等于 为 是], "neq" => [ "is not", "!=", "不等于", "不是" ],
      "contains" => %w[contain contains includes 包含 含有],
      "exists" => %w[exists present 有 存在], "not_exists" => [ "missing", "absent", "没有", "不存在" ],
      "gt" => [ "over", "greater than", ">", "超过", "大于" ], "lt" => [ "under", "less than", "<", "小于" ],
      "gte" => [ "at least", ">=", "至少", "大于等于" ], "lte" => [ "at most", "<=", "至多", "小于等于" ],
      "in" => [ "one of", "in", "属于", "其中" ], "within_days" => %w[within last past recent 最近 过去 近],
      "days" => %w[day days 天 日],
      "en" => %w[english en 英文 英语], "zh-CN" => %w[chinese zh-cn 中文 汉语 简体中文],
      "active" => %w[active subscribed subscribers 已订阅 订阅 活跃],
      "inactive" => %w[inactive unsubscribed 未订阅 不活跃],
      "yes" => %w[true], "no" => %w[false],
      "," => %w[, ， 、], "(" => %w[( （], ")" => %w[) ）],
      nil => %w[show find select all me with who whose the a to of have has that for readers contacts people users
        查找 找出 选择 筛选 选出 所有 显示 联系人 读者 用户 的 了 在 内 为我 。]
    }.freeze
    TERMS = WORDS.flat_map { |canonical, words| words.map { |word| [ word, canonical ] } }.to_h.freeze
    # Match complete Latin words. Chinese terms may be adjacent without spaces.
    TOKEN = Regexp.union(TERMS.keys.sort_by { |word| -word.size }.map do |word|
      suffix = word.match?(/[a-z]\z/) ? "(?![a-z0-9_.-])" : ""
      /#{Regexp.escape(word)}#{suffix}/i
    end)
    MAX_INTEGER = (2**53) - 1

    def initialize(brief)
      raise Invalid unless brief.is_a?(String) && brief.valid_encoding? && brief.strip.length.between?(1, 1000)

      @fields = {}
      @values = {}
      @terms = []
      scanner = StringScanner.new(brief.strip)
      until scanner.eos?
        next if scanner.skip(/\s+/)

        if scanner.scan(/custom\.([a-z][a-z0-9_]{0,63})(?![A-Za-z0-9_-])/)
          key = "field#{@fields.size}"
          @fields[key] = scanner.matched
          @terms << key
        elsif scanner.scan(/"([^"\r\n]+)"|“([^”\r\n]+)”/)
          literal(scanner[1] || scanner[2])
        elsif (word = scanner.scan(TOKEN))
          keyword(TERMS.fetch(word.downcase) { raise Invalid })
        elsif (word = scanner.scan(/-?\d+(?:\.\d+)?(?![a-zA-Z0-9._-])/))
          number = JSON.parse(word)
          raise Invalid unless number.finite? && number.abs <= MAX_INTEGER
          literal(number)
        elsif (word = scanner.scan(/[a-zA-Z0-9_][a-zA-Z0-9_.-]*/))
          raise Invalid if word.start_with?("custom.")
          literal(word)
        else
          raise Invalid
        end
        raise Invalid if @terms.size > 100 || @values.size > 40
      end
      raise Invalid if @fields.empty?
    rescue JSON::ParserError
      raise Invalid
    end

    def payload
      JSON.generate(terms: @terms, fields: @fields.keys, values: @values.transform_values do |value|
        case value
        when Numeric then "number"
        when true, false then "boolean"
        else "text"
        end
      end)
    end

    def resolve(output)
      raise Invalid unless output.is_a?(String) && output.bytesize <= 16_384

      tree = JSON.parse(output, allow_duplicate_key: false, max_nesting: 10)
      used_fields, used_values = Set.new, Set.new
      restore(tree, used_fields, used_values)
      raise Invalid unless used_fields == @fields.keys.to_set && used_values == @values.keys.to_set

      PredicateCompiler.new(tree)
      tree
    rescue JSON::ParserError
      raise Invalid
    end

    private

    def keyword(term)
      return if term.nil?

      case term
      when "en", "zh-CN"
        keyword("contacts.locale") unless @fields.key?("contacts.locale")
        literal(term)
      when "active", "inactive", "yes", "no"
        literal(%w[active yes].include?(term))
      else
        @fields[term] = term if term.start_with?("contacts.", "channel.")
        @terms << term
      end
    end

    def literal(value)
      key = "v#{@values.size}"
      @values[key] = value
      @terms << key
    end

    def restore(node, fields, values)
      raise Invalid unless node.is_a?(Hash)
      if node.key?("rules")
        raise Invalid unless node.keys.sort == %w[op rules] && node["rules"].is_a?(Array)
        node["rules"].each { |rule| restore(rule, fields, values) }
        return
      end

      field = node["field"]
      raise Invalid unless @fields.key?(field)
      fields.add(field)
      node["field"] = @fields.fetch(field)
      return unless node.key?("value")

      lookup = lambda do |id|
        raise Invalid unless @values.key?(id)
        values.add(id)
        @values.fetch(id)
      end
      value = node["value"]
      node["value"] = value.is_a?(Array) ? value.map(&lookup) : lookup.call(value)
    end
  end
end
