#!/bin/sh
# Exercise optional-package loss without Docker or a registry.
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp package.json package-lock.json "$dir/"
cat > "$dir/npm" <<'SH'
#!/bin/sh
set -eu
case " $* " in
  *" --os=linux --cpu=$TEST_CPU --libc=glibc "*) ;;
  *) exit 10 ;;
esac
echo attempt >> calls
if [ "$TEST_MODE" = failure ]; then exit 1; fi
if [ "$TEST_MODE" = retry ] && [ "$(wc -l < calls)" -eq 1 ]; then exit 0; fi
ruby -rjson -rfileutils -e '
  packages = JSON.parse(File.read("package-lock.json")).fetch("packages")
  cpu = ENV.fetch("TEST_CPU")
  mode = ENV.fetch("TEST_MODE")
  ["@rolldown/binding", "lightningcss"].each do |base|
    next if mode == "missing" && base == "lightningcss"
    path = "node_modules/#{base}-linux-#{cpu}-gnu"
    FileUtils.mkdir_p(path)
    version = mode == "wrong" ? "0" : packages.fetch(path).fetch("version")
    File.write("#{path}/package.json", JSON.generate(version: version))
    File.write("#{path}/binding.node", mode == "empty" ? "" : "test")
  end
'
SH
chmod +x "$dir/npm"
run_case() {
  mode=$1 cpu=$2 attempts=$3 result=$4
  stage="$dir/$mode-$cpu"
  mkdir "$stage"
  cp "$dir/package.json" "$dir/package-lock.json" "$stage/"
  : > "$stage/calls"
  ruby -rjson - "$stage/package-lock.json" "$mode" <<'RUBY'
file, mode = ARGV
lock = JSON.parse(File.read(file))
packages = lock.fetch("packages")
entry = packages.fetch("node_modules/@rolldown/binding-linux-arm64-gnu")
case mode
when "origin" then entry["resolved"] = "https://mirror.invalid/test.tgz"
when "version" then entry["version"] = "latest"
when "digest" then entry.delete("integrity")
when "short" then entry["integrity"] = "sha512-YQ=="
when "root" then packages.fetch("").fetch("devDependencies")["vite"] = "*"
when "direct" then packages.delete("node_modules/vite")
when "nested" then packages["node_modules/../node_modules/@rolldown/binding-linux-arm64-gnu"] = entry
end
File.write(file, JSON.generate(lock))
RUBY
  actual=fail
  if TEST_MODE="$mode" TEST_CPU="$cpu" PATH="$dir:$PATH" ruby -r./scripts/preview_npm \
    -e 'PreviewNpm.prefetch(ARGV.first, ARGV.last, File.join(ARGV.first, "cache"))' "$stage" "$cpu" >"$stage/log" 2>&1; then
    actual=pass
  fi
  if [ "$actual" != "$result" ] || [ "$(wc -l < "$stage/calls")" -ne "$attempts" ]; then
    cat "$stage/log" >&2
    exit 1
  fi
  echo "PASS $mode $cpu ($attempts)"
}
run_case complete x64 1 pass
run_case retry arm64 2 pass
run_case missing x64 3 fail
run_case empty arm64 3 fail
run_case wrong x64 3 fail
run_case failure x64 1 fail
for invalid in origin version digest short root direct nested; do
  run_case "$invalid" x64 0 fail
done
for directory in . scripts/email-template tools/verify-message; do
  ruby -r./scripts/preview_npm -e 'puts "PASS #{ARGV.first} #{PreviewNpm.locked_packages(ARGV.first).size - 1} archives"' "$directory"
done
