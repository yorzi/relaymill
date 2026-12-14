require_relative "../config/environment"
require "rails/test_help"
require "open3"

class OneClickHeadersTest < ActiveSupport::TestCase
  setup do
    @signer = "d=sender.example.test; s=key1;"
    @signature = "DKIM-Signature: v=1; a=rsa-sha256; #{@signer} b=synthetic; bh=synthetic;"
    @names = "From:List-Unsubscribe:List-Unsubscribe-Post"
    @url = "https://studio.example.test/unsubscribe?token=private_sample"
    @prefix = "From: sender@sender.example.test\r\nList-Unsubscribe:\r\n <#{@url}>\r\n" \
      "List-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n"
    @headers = "#{@prefix}#{@signature}\r\n\th=#{@names};\r\n"
  end

  test "one verified selector lists both fields on the same signature and the body is ignored" do
    other = @signature.sub("key1", "key2")
    message = "#{other} h=From;\r\n#{@headers}\r\nList-Unsubscribe: <other>\r\n"
    check(message, match: true)
    check(message.gsub("\r\n", "\n").sub(@names, "from:\n list-unsubscribe:\n LIST-UNSUBSCRIBE-POST"), match: true)
  end

  test "separate signatures, a claimed pass and message body cannot supply missing coverage" do
    other = @signature.sub("key1", "key2")
    partial = @headers.sub(@names, "From:List-Unsubscribe")
    check("#{other} h=From:List-Unsubscribe-Post;\r\n#{partial}\r\n")
    check("#{@headers}#{@signature} h=#{@names};\r\n\r\n")
    check("Authentication-Results: example.test; dkim=pass\r\n#{@prefix}\r\n#{@headers}")
    check(@headers.sub(@names, "List-Unsubscribe:List-Unsubscribe-Post") + "\r\n")
    check(@headers.sub("key1", "key2") + "\r\n")
    check(@headers.sub(@signer, "d=unrelated.example.test; s=key1;") + "\r\n")
    check(@headers.sub("h=#{@names}", "h=from; h=#{@names}") + "\r\n")
  end

  test "ambiguous, truncated or unexpected one-click fields fail with private diagnostics" do
    check(@headers)
    check(@headers + "List-Unsubscribe: <#{@url}>\r\n\r\n")
    check(@headers.sub("https:", "http:") + "\r\n")
    check(@headers.sub("studio.", "other.") + "\r\n")
    check(@headers.sub(@url, "#{@url}&extra=1") + "\r\n")
    check(@headers.sub("One-Click", "Unexpected") + "\r\n")
    check("X-Large: #{"a" * 131_072}\r\n#{@headers}\r\n")
  end

  private

  def check(message, match: false)
    stdout, stderr, status = Open3.capture3(Rails.root.join("bin/check-one-click-headers").to_s,
      "sender.example.test", "key1", "studio.example.test", stdin_data: message)
    assert_equal match, status.success?, stderr
    assert_equal 1, status.exitstatus unless match
    assert_includes stdout, "independent verification" if match
    refute_match(/private_sample|sender@|synthetic|example\.test|\.rb:/, stdout + stderr)
  end
end
