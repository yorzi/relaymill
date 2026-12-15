class ContactReport
  CHANNELS = %w[email phone slack feishu wecom dingtalk telegram].freeze
  COLUMNS = (%w[row language created_month_utc] + CHANNELS.map { |key| "#{key}_count" } + %w[subscribed_identity_count]).freeze
  HEADER = "\uFEFF#{COLUMNS.join(",")}\r\n".freeze
  SIZE = 500
  Page = Data.define(:last_id, :count, :digest, :csv)

  def initialize(context)
    raise RailsAiAdmin::AccessDenied unless context && AdminPolicyAdapter.new.contact_report?(context: context)

    @context = context
    @contacts = scope(:contacts, %i[id locale created_at])
    @identities = scope(:channel_identities, %i[contact_id channel_type subscribed])
  end

  def size_and_limit
    count, last = @contacts.pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(id)"))
    [ count, last.to_i ]
  end

  def page(after:, through:, offset:)
    contacts = @contacts.where(id: (after + 1)..through).order(:id).limit(SIZE).pluck(:id, :locale, :created_at)
    ids = contacts.map(&:first)
    counts = Hash.new { |hash, key| hash[key] = Array.new(CHANNELS.size + 1, 0) }
    @identities.where(contact_id: ids).group(:contact_id, :channel_type, :subscribed).count.each do |(id, type, subscribed), count|
      index = CHANNELS.index(type)
      next unless index
      counts[id][index] += count
      counts[id][-1] += count if subscribed
    end
    # Every cell is a number, a fixed locale or a UTC month. Never copy
    # arbitrary user text, identifiers or an address into this file.
    csv = +""
    contacts.each_with_index do |(id, locale, created), index|
      language = %w[en zh-CN].include?(locale) ? locale : "unknown"
      csv << [ offset + index + 1, language, created.utc.strftime("%Y-%m"), *counts[id] ].join(",") << "\r\n"
    end
    Page.new(ids.last, ids.size, Digest::SHA256.hexdigest([ ids, csv ].to_json), csv)
  end

  private

  def scope(key, fields)
    access = RailsAiAdmin::Authorization::Access.new(@context, RailsAiAdmin.registry.fetch(key.to_s))
    access.authorize!(:index)
    readable = access.fields(:read, nil, view: :show).map { |field| field.name.to_sym }
    raise RailsAiAdmin::AccessDenied unless (fields - readable).empty?
    access.relation.where(workspace_id: @context.tenant.id)
  end
end
