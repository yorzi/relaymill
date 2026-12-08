# Dependency findings

## Brakeman 8.1.1 flags a receiverless call to a local formatter named group

**Status.** Reproduced in an isolated fixture on Ruby 4.0.10. The fixture has one plain Ruby class and no models or SQL. This is a candidate for an upstream false-positive regression test. No upstream report has been filed.

**Impact.** A private helper in the segment predicate compiler triggered a medium-confidence SQL injection warning. Renaming it to `compile_group` cleared the warning. The compiler still binds query values and validates every field and operator. The project keeps the SQL check enabled.

**Reproduce.** From this checkout with the locked bundle installed, run the following. The fixture can also be used in a standalone project with Brakeman 8.1.1 installed.

```sh
fixture_dir=$(mktemp -d)
mkdir -p "$fixture_dir/app/services" "$fixture_dir/config"
echo 'gem "rails", "8.1.4.1"' > "$fixture_dir/Gemfile"
echo 'module Example; class Application < Rails::Application; end; end' > "$fixture_dir/config/application.rb"
cat > "$fixture_dir/app/services/outline.rb" <<'RUBY'
class Outline
  def label(path, index)
    group("#{path}.rules[#{index}]")
  end

  private

  def group(label)
    label.upcase
  end
end
RUBY
bundle exec brakeman --no-pager -q -t SQL -f json -p "$fixture_dir"
```

**Observed.** The report contains one `SQL Injection` warning for `group("#{path}.rules[#{index}]")`. Rename both instances of `group(` to `format_label(` and rerun the same command. The report then has zero warnings. Both scans completed without scanner errors.

**Contribution lead.** The SQL check includes calls with an implicit receiver, and `group` is among its query methods. A regression fixture could distinguish a resolvable class-local formatter from Active Record grouping. Include a genuine query-method positive control in any proposed scanner change. [Brakeman](https://github.com/presidentbeef/brakeman)

## sqlite3-ruby 2.10.2 binds out-of-range Ruby Integers as SQLite REAL

**Status.** Reproduced with the x86_64 Linux native gem, SQLite 3.54.1 and Ruby 4.0.10. The native implementation explicitly falls through to double binding when an Integer cannot fit in a signed 64-bit value. This is a documentation and boundary-test candidate. Changing binding behavior would need a compatibility decision from the maintainers.

**Reproduce.** This uses an in-memory database with two bound parameters and no application data.

```sh
bundle exec ruby -rsqlite3 -e '
  db = SQLite3::Database.new(":memory:")
  p [RUBY_VERSION, SQLite3::VERSION, SQLite3::SQLITE_VERSION]
  [2**63-1, 2**63, 2**63+1].each do |n|
    p db.get_first_row("SELECT typeof(?), ?", [n, n])
  end
  p db.get_first_value("SELECT ? = ?", [2**63, 2**63+1])
'
```

**Observed.** The largest signed 64-bit integer returns `["integer", 9223372036854775807]`. Both larger integers return `["real", 9.223372036854776e+18]`. The final equality returns `1`. The precision loss can change which contacts a numeric custom-attribute rule matches.

**Project handling.** The server rejects out-of-range integer operands in scalar and list comparisons. Long identifiers can be stored and compared as text. The browser additionally rejects integers outside JavaScript’s safe integer range before transmitting a rule. The segment suite covers both signed boundaries on the rejection path.

**Contribution lead.** A binding guide example can show the integer limit, the equality result and when to bind text for an exact identifier. The relevant native branch is `case T_BIGNUM` in `ext/sqlite3/statement.c`. [sqlite3-ruby](https://github.com/sparklemotion/sqlite3-ruby)

## Ruby json 3.2.0 canonicalizes distinct large integers to the same number

On Ruby 4.0.10 the RFC 8785 encoder follows binary64 number serialization. Adjacent Ruby integers can therefore yield identical canonical JSON. Reproduce inside the locked bundle with synthetic values.

```sh
bundle exec ruby -rjson -e 'p [2**53, 2**53+1].map { |n| JSON.generate(n, rfc8785: true) }'
```

Both results are `"9007199254740992"`. Feeding those encodings into SHA-256 would give the same fingerprint for two distinct integer predicates. RelayMill checks integer operands against the safe range before signing an approval and serializes frozen recipient identifiers as decimal strings. The approval suite exercises the rejection path.

An upstream documentation example could show the rounding boundary and how to preserve exact identifiers as strings. The observed behavior follows the canonicalization standard. [Ruby json](https://github.com/ruby/json) · [RFC 8785, Appendix D](https://www.rfc-editor.org/rfc/rfc8785#appendix-D)

## rails_ai_admin 1.0.0.pre.1 doctor flags the host mount helper name

On Rails 8.1.4.1 with Ruby 4.0.10, a single static mount at `/admin` using `as: :admin` produces a `[review] mount` diagnostic. The doctor checks the list of route helper names against `["rails_ai_admin"]`. The host's browser check separately verifies navigation, form submission and record history under its configured helper.

```sh
bin/rails rails_ai_admin:doctor
bundle exec bin/test-browser-s0 --admin-resources
```

A documentation contribution could give the diagnostic's expected output for a single custom helper and identify which integrations require the conventional helper. Coverage here is limited to the exercised web routes and host pairing. [Rails AI Admin](https://github.com/yorzi/rails_ai_admin)

## rails_ai_admin 1.0.0.pre.1 offers two CSV write workflows

With Rails 8.1.4.1 and Ruby 4.0.10, the native CSV screen offers an immediate import after a successful check of more than 100 rows. It also supports creating a review draft and confirming the reviewed selection. These choices matter to hosts that require recorded human confirmation. RelayMill routes the immediate contact import action into the same review draft and uses the engine's existing confirmation, row receipts and recovery scan.

Reproduce the host behavior with `bin/rails test test/admin_contact_import_test.rb`. The repeated-address case submits the immediate action and observes a draft before any writes. A possible upstream contribution is a per-resource setting that requires review and presents the same workflow on the upload screen. No upstream issue has been filed. [Rails AI Admin](https://github.com/yorzi/rails_ai_admin)
