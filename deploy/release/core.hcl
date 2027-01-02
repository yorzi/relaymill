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

target "core" {
  context    = "./source"
  dockerfile = "Dockerfile"
  platforms  = ["linux/amd64", "linux/arm64"]
  args = {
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
  }]
}
