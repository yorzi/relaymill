require_relative "../config/environment"
require "rails/test_help"
require_relative "upgrade/packaged_queue"
require_relative "upgrade/dispatch_upgrade"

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

  test "dispatch checks refuse image aliases or identical images" do
    image = "sha256:#{'a' * 64}"
    reject_dispatch("Expected two distinct images") { DispatchUpgrade.images(image, image) }
    reject_dispatch("Expected a full Core image ID") { DispatchUpgrade.images("previous", image) }
  end

  test "restart and fallback both consume the upgrade checkpoint" do
    out, = capture_io { exercise_dispatch }
    assert_includes out, "PASS reapply pending 61 to 3"
    reject_dispatch("Pending scans changed before fallback") do
      exercise_dispatch { |phase, line| phase == "fallback" ? line.sub("c" * 64, "d" * 64) : line }
    end
    reject_dispatch("Other queue rows changed during restart") do
      exercise_dispatch { |phase, line| phase == "restart" ? line.sub("f" * 64, "a" * 64) : line }
    end
  end

  test "dispatch results require a single exact phase and count" do
    [ ->(_line) { "" }, ->(line) { line.sub("upgrade", "seed") }, ->(line) { line * 2 } ].each do |change|
      reject_dispatch("Incomplete dispatch check during upgrade") do
        exercise_dispatch { |phase, line| phase == "upgrade" ? change.call(line) : line }
      end
    end
    reject_dispatch("Incomplete dispatch check during restart") do
      exercise_dispatch { |phase, line| phase == "restart" ? line.sub("3 3", "3 61") : line }
    end
  end

  private
    def reject_dispatch(reason, &block)
      _, error = capture_io { assert_raises(SystemExit, &block) }
      assert_equal reason, error.strip
    end

    def exercise_dispatch
      phases = {
        "seed" => [ "previous", "live", "0 61", "a", "b" ],
        "upgrade" => [ "candidate", "live", "61 3", "b", "c" ],
        "restart" => [ "candidate", "live", "3 3", "c", "d" ],
        "fallback" => [ "previous", "restored", "3 61", "c", "e" ],
        "reapply" => [ "candidate", "restored", "61 3", "e", "a" ]
      }
      DispatchUpgrade.exercise do |phase, version, branch|
        expected, store, counts, incoming, outgoing = phases.delete(phase)
        assert_equal [ expected, store ], [ version, branch ]
        line = "scan #{phase} #{counts} #{'f' * 64} #{incoming * 64} #{outgoing * 64}\n"
        block_given? ? yield(phase, line) : line
      end
      assert_empty phases
    end

    def reject_files(files, reason)
      packed = PackagedUpgrade.pack_files(files)
      _, error = capture_io do
        assert_raises(SystemExit) { PackagedUpgrade.unpack_stores(packed) }
      end
      assert_equal reason, error.strip
    end
end
