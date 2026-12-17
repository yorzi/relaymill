require_relative "../config/environment"
require "rails/test_help"
require_relative "upgrade/packaged_queue"

class PackagedUpgradeTest < ActiveSupport::TestCase
  test "only the four closed stores pass between isolated boots" do
    files = PackagedUpgrade::STORES.to_h { |name| [ name, "SQLite format 3\0#{name}".b ] }
    packed = PackagedUpgrade.pack_files(files)
    assert_equal files.transform_keys { |name| "stores/#{name}" }, PackagedUpgrade.unpack_stores(packed)

    queue = "production_queue.sqlite3"
    reject_files(files.except(queue), "Missing store")
    reject_files(files.merge(queue => "invalid"), "Invalid store")
    reject_files(files.merge("#{queue}-wal" => "pending"), "Unexpected store")
    reject_files(files.to_a + [ [ queue, files.fetch(queue) ] ], "Unexpected store")
  end

  test "the packaged queue rehearsal requires two different image IDs" do
    image = "sha256:#{'a' * 64}"
    _, error = capture_io do
      assert_raises(SystemExit) { PackagedQueue.run(image, image) }
    end
    assert_equal "Expected two distinct images", error.strip
  end

  private
    def reject_files(files, reason)
      packed = PackagedUpgrade.pack_files(files)
      _, error = capture_io do
        assert_raises(SystemExit) { PackagedUpgrade.unpack_stores(packed) }
      end
      assert_equal reason, error.strip
    end
end
