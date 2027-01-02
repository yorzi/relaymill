variable "CORE_REVISION" {
  default = ""
  validation {
    condition = length(regexall("^[0-9a-f]{40}$", CORE_REVISION)) == 1
    error_message = "Provide the full source commit."
  }
}

variable "CORE_VERSION" {
  default = ""
  validation {
    condition = length(regexall("^(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)$", CORE_VERSION)) == 1
    error_message = "Provide a three-part version without a leading v."
  }
}

variable "CORE_EPOCH" {
  default = ""
  validation {
    condition = length(regexall("^[1-9][0-9]*$", CORE_EPOCH)) == 1
    error_message = "Provide the commit timestamp in seconds."
  }
}

// Bash command substitution drops the final newline. Check the entire input
// before replacing any instruction, so an upstream edit cannot bypass a pin.
variable "CORE_DOCKERFILE" {
  default = ""
  validation {
    condition = sha256("${CORE_DOCKERFILE}\n") == "7a13a27e1465289c157ca0ce6143c853052b589bd4331e8fa3d020aa1f18a39a"
    error_message = "Supply the reviewed Dockerfile from the source export."
  }
}

// Select the platform from each official multi-platform image index.
node = "docker.io/library/node:24-bookworm-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202"
ruby = "docker.io/library/ruby:4.0.10-slim-bookworm@sha256:dc55d62d20a2260a19b16a2a74d12ee2adff854401b132ed3e4d44b15f0d1662"
with_node = replace(CORE_DOCKERFILE, "FROM node:24-bookworm-slim", "FROM ${node}")
with_bases = replace(with_node, "FROM ruby:4.0.10-slim-bookworm", "FROM ${ruby}")

// Use only the signed snapshot in the disposable tools and encryption stages.
// Historical security metadata expires. Only this pinned source can replay it.
snapshot = "20270101T000000Z"
apt = "apt-get -o Dir::Etc::sourcelist=/tmp/core.list -o Dir::Etc::sourceparts=-"
lists = "/var/lib/apt/lists/snapshot.debian.org_archive"
install = trimspace(<<-EOF
  RUN printf '%s\n' \
      'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://snapshot.debian.org/archive/debian/${snapshot}/ bookworm main' \
      'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://snapshot.debian.org/archive/debian/${snapshot}/ bookworm-updates main' \
      'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg check-valid-until=no] https://snapshot.debian.org/archive/debian-security/${snapshot}/ bookworm-security main' > /tmp/core.list && \
      ${apt} update --error-on=any -qq && \
      printf '%s\n' \
      '77737fa4b34f2693e982cc9ee35736816c35a7778fc2d326cc1bbf5b301fe1aa  ${lists}_debian_${snapshot}_dists_bookworm_InRelease' \
      '4b8ac9b427d605133c352638c68a06d53da6bc6e924c913fbed2b16b81c017f7  ${lists}_debian_${snapshot}_dists_bookworm-updates_InRelease' \
      'dd0e0567c8fefacb070106ea5dd1f49197494a58dae9efd7f0e6b13d259f37b5  ${lists}_debian-security_${snapshot}_dists_bookworm-security_InRelease' | sha256sum --strict -c - && \
      ${apt} install
  EOF
)
with_snapshot = replace(with_bases, "RUN apt-get update -qq && apt-get install", install)

// Verify the installer before running it. Its own lockfile checks apply later.
bundler = "16ca64e20816a0cf151a948fb141d788602996d2b4d73577b74388fe84fa98bc"
bootstrap = trimspace(<<-EOF
  ADD --checksum=sha256:${bundler} https://rubygems.org/gems/bundler-4.0.24.gem /tmp/bundler-4.0.24.gem
  RUN --network=none grep -Fxq '  bundler (4.0.24) sha256=${bundler}' Gemfile.lock && \
      gem install --local /tmp/bundler-4.0.24.gem --no-document
  RUN bundle install
  EOF
)

target "core" {
  context    = "./source"
  dockerfile-inline = replace(with_snapshot, "RUN gem install bundler -v 4.0.24 --no-document && bundle install", bootstrap)
  platforms  = ["linux/amd64", "linux/arm64"]
  args = {
    BUILDKIT_MULTI_PLATFORM = "1"
    SOURCE_DATE_EPOCH = CORE_EPOCH
  }
  labels = {
    "org.opencontainers.image.title"    = "RelayMill Core"
    "org.opencontainers.image.version"  = CORE_VERSION
    "org.opencontainers.image.revision" = CORE_REVISION
  }
  output = [{
    type            = "oci"
    dest            = "./layout"
    tar             = false
    compression     = "gzip"
    oci-mediatypes  = true
    rewrite-timestamp = true
  }]
}
