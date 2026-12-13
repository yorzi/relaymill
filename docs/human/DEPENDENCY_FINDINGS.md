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

**Resolved for this host in 1.0.0.pre.2.** The revised diagnostic identifies the features that use the conventional helper. Core now mounts once with `as: :rails_ai_admin` at the same `/admin` URL and retains the original `admin_path` URL helper for host callers. The doctor reports `[ok] mount`. A request test verifies that the query value is filtered from the admin request path and parameters. [Rails AI Admin](https://github.com/yorzi/rails_ai_admin)

## Contact CSV confirmation is supported upstream in rails_ai_admin 1.0.0.pre.2

Version 1.0.0.pre.1 offered an immediate CSV write after checking more than 100 rows. RelayMill previously redirected that action into a draft with a controller prepend. Version 1.0.0.pre.2 adds the per-resource `require_import_review` declaration. Core now declares it on `ContactAdmin` and has removed the prepend. After checking a large upload, the form offers review and hides the immediate write action. A client submitting the earlier action still receives a review draft.

**Verified on Ruby 4.0.10.** Run `bin/rails test test/admin_contact_import_test.rb test/admin_resources_test.rb` for the 125-row check, legacy action, workspace isolation, interruption, replay and existing opt-outs. Run `bundle exec bin/test-browser-s0 --contact-import` for confirmation in Chromium and the final Solid Queue receipt. [Published package](https://rubygems.org/gems/rails_ai_admin/versions/1.0.0.pre.2)

## Assistant model selection in rails_ai_admin 1.0.0.pre.2

Source inspection of `RailsAiAdmin::Assistant.create_chat!` shows that new chats take their model and provider from the instance configuration. The host adapter can provide a RubyLLM context for the current actor and tenant. RelayMill's model settings support a different active preset in each workspace. A candidate upstream extension is an adapter hook for choosing the model and provider when a chat starts. The two-workspace chat and confirmation path still needs runtime qualification. [Published package](https://rubygems.org/gems/rails_ai_admin/versions/1.0.0.pre.2)

## MJML template compiler · 2026-12-10

MJML 5.4.1 compiled the fixed Studio letter layout successfully on Node 24.22.3. Installing its CLI also emitted deprecation notices for `glob@13.0.7` and `whatwg-encoding@3.1.1`. The isolated compiler lockfile's npm audit returned 43 moderate package findings, including transitive dependents, with no high or critical findings. Advisory entries originate in `css-what`, `glob` and `minimatch`. Test resolution with MJML 5.4.0 still reported 43 moderate findings. This is a dependency audit observation, with no exploit or runtime incident reproduced.

Run `npm ci --prefix scripts/email-template`, `npm --prefix scripts/email-template audit` and `npm --prefix scripts/email-template ls css-what glob minimatch` to recheck the current advisory data and dependency paths. A candidate upstream contribution is to qualify updates against the compiler's CLI and CSS fixtures. RelayMill uses MJML for the repository-owned template at maintenance time. The deployed application loads its checked-in HTML and renders recipient data with Ruby. [MJML](https://github.com/mjmlio/mjml)

### Compiler audit follow-up · 2026-12-13

MJML 5.4.1 still resolves older major versions through the CLI, formatter and selector libraries. The isolated compiler now overrides [css-what](https://github.com/advisories/GHSA-4x64-245j-54h4) to 8.1.0, [glob](https://github.com/advisories/GHSA-c6wh-w8c3-cv3g) to 14.0.9 and [minimatch](https://github.com/advisories/GHSA-c859-jr93-m5j4) to 11.0.13. These pins exceed the parent packages' declared ranges. Remove each override when a clean resolution without it passes the audit and reproduces the template.

On Node 24.21.0 and npm 11.19.0 the following checks passed with zero audit findings. The CLI also expanded the file pattern successfully. The checked-in HTML was byte-identical after rebuilding on Node 22.22.3 and 24.21.0. The existing `whatwg-encoding` deprecation remains. Both the previous and current clean installs warn about an optional CSS minifier when explicitly enabling minification. The repository build leaves that option off.

```sh
npm ci --prefix scripts/email-template --engine-strict --ignore-scripts
npm --prefix scripts/email-template audit
npm --prefix scripts/email-template ls css-what glob minimatch
scripts/email-template/node_modules/.bin/mjml -v 'app/email_templates/*.mjml'
npm --prefix scripts/email-template run build
git diff --exit-code -- app/email_templates/studio_letter.html
```
