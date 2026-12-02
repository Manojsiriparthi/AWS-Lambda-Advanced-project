#!/usr/bin/env bash
set -Eeuo pipefail

MIN_TERRAFORM_VERSION="1.11.0"
CHECK_ONLY=0

usage() {
  cat <<'EOF'
Install AWS CLI v2 and Terraform, then print their versions.

Usage:
  ./scripts/install-aws-tools.sh [--check-only]

Options:
  --check-only  Verify installations and versions without installing anything.
  -h, --help    Show this help.

Supported installation methods:
  - Ubuntu/Debian: AWS CLI v2 official installer and HashiCorp APT repository.
  - macOS: Homebrew.
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

version_at_least() {
  local actual="$1"
  local minimum="$2"
  local actual_major actual_minor actual_patch
  local minimum_major minimum_minor minimum_patch

  IFS=. read -r actual_major actual_minor actual_patch <<<"$actual"
  IFS=. read -r minimum_major minimum_minor minimum_patch <<<"$minimum"

  actual_patch="${actual_patch:-0}"
  minimum_patch="${minimum_patch:-0}"

  (( actual_major > minimum_major )) && return 0
  (( actual_major < minimum_major )) && return 1
  (( actual_minor > minimum_minor )) && return 0
  (( actual_minor < minimum_minor )) && return 1
  (( actual_patch >= minimum_patch ))
}

aws_version() {
  command -v aws >/dev/null 2>&1 || return 0

  local output
  output="$(aws --version 2>&1)" || die "Could not read the AWS CLI version."
  if [[ "$output" =~ aws-cli/([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  else
    die "Unrecognized AWS CLI version output: $output"
  fi
}

terraform_version() {
  command -v terraform >/dev/null 2>&1 || return 0

  local output
  output="$(terraform version 2>&1)" || die "Could not read the Terraform version."
  if [[ "$output" =~ Terraform[[:space:]]v([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  else
    die "Unrecognized Terraform version output: $output"
  fi
}

install_aws_cli_linux() {
  local architecture
  case "$(uname -m)" in
    x86_64 | amd64) architecture="x86_64" ;;
    aarch64 | arm64) architecture="aarch64" ;;
    *) die "Unsupported Linux architecture: $(uname -m)" ;;
  esac

  command -v sudo >/dev/null 2>&1 || die "sudo is required to install AWS CLI."
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl unzip

  local temp_dir
  temp_dir="$(mktemp -d)"
  trap 'rm -rf "$temp_dir"' EXIT

  curl --fail --silent --show-error --location \
    "https://awscli.amazonaws.com/awscli-exe-linux-${architecture}.zip" \
    --output "$temp_dir/awscliv2.zip"
  unzip -q "$temp_dir/awscliv2.zip" -d "$temp_dir"

  if command -v aws >/dev/null 2>&1; then
    sudo "$temp_dir/aws/install" --update
  else
    sudo "$temp_dir/aws/install"
  fi
}

install_terraform_debian() {
  command -v sudo >/dev/null 2>&1 || die "sudo is required to install Terraform."
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl gpg

  local codename architecture keyring
  codename="$(
    . /etc/os-release
    printf '%s' "${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
  )"
  [[ -n "$codename" ]] || die "Could not determine the Debian/Ubuntu release codename."

  architecture="$(dpkg --print-architecture)"
  keyring="/usr/share/keyrings/hashicorp-archive-keyring.gpg"

  sudo apt-get update
  sudo apt-get install -y ca-certificates curl gpg
  curl --fail --silent --show-error --location \
    https://apt.releases.hashicorp.com/gpg |
    gpg --dearmor |
    sudo tee "$keyring" >/dev/null
  printf 'deb [arch=%s signed-by=%s] https://apt.releases.hashicorp.com %s main\n' \
    "$architecture" "$keyring" "$codename" |
    sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y terraform
}

install_missing_tools() {
  local os
  os="$(uname -s)"

  if [[ "$os" == "Darwin" ]]; then
    command -v brew >/dev/null 2>&1 ||
      die "Homebrew is required on macOS. Install it from https://brew.sh and rerun this script."
    if [[ -z "$current_aws_version" ]]; then
      brew install awscli
    elif [[ "$current_aws_version" != 2.* ]]; then
      brew upgrade awscli
    fi
    if [[ -z "$current_terraform_version" ]] ||
      ! version_at_least "$current_terraform_version" "$MIN_TERRAFORM_VERSION"; then
      if brew list --versions terraform >/dev/null 2>&1; then
        brew upgrade terraform
      else
        brew install terraform
      fi
    fi
  elif [[ "$os" == "Linux" ]]; then
    if [[ -z "$current_aws_version" ]] || [[ "$current_aws_version" != 2.* ]]; then
      if [[ -f /etc/os-release ]] && grep -Eq '^ID=(ubuntu|debian)$' /etc/os-release; then
        install_aws_cli_linux
      else
        die "Automatic AWS CLI installation supports Ubuntu/Debian or macOS with Homebrew."
      fi
    fi

    if [[ -z "$current_terraform_version" ]] ||
      ! version_at_least "$current_terraform_version" "$MIN_TERRAFORM_VERSION"; then
      if [[ -f /etc/os-release ]] && grep -Eq '^ID=(ubuntu|debian)$' /etc/os-release; then
        install_terraform_debian
      else
        die "Automatic Terraform installation supports Ubuntu/Debian or macOS with Homebrew."
      fi
    fi
  else
    die "Unsupported operating system: $os. Run this script in Ubuntu/Debian, macOS, or WSL."
  fi
}

while (($#)); do
  case "$1" in
    --check-only) CHECK_ONLY=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "Unknown option: $1" ;;
  esac
  shift
done

current_aws_version="$(aws_version)"
current_terraform_version="$(terraform_version)"
aws_needs_install=0
terraform_needs_install=0

if [[ -z "$current_aws_version" ]] || [[ "$current_aws_version" != 2.* ]]; then
  aws_needs_install=1
fi
if [[ -z "$current_terraform_version" ]] ||
  ! version_at_least "$current_terraform_version" "$MIN_TERRAFORM_VERSION"; then
  terraform_needs_install=1
fi

if ((aws_needs_install || terraform_needs_install)); then
  if ((CHECK_ONLY)); then
    [[ "$aws_needs_install" -eq 0 ]] ||
      printf 'AWS CLI v2 is missing or outdated (detected: %s).\n' "${current_aws_version:-not installed}" >&2
    [[ "$terraform_needs_install" -eq 0 ]] ||
      printf 'Terraform %s or newer is required (detected: %s).\n' \
        "$MIN_TERRAFORM_VERSION" "${current_terraform_version:-not installed}" >&2
    exit 1
  fi

  install_missing_tools
fi

current_aws_version="$(aws_version)"
current_terraform_version="$(terraform_version)"

[[ "$current_aws_version" == 2.* ]] ||
  die "AWS CLI v2 is required; detected ${current_aws_version:-not installed}."
[[ -n "$current_terraform_version" ]] ||
  die "Terraform is not installed or is not available on PATH."
version_at_least "$current_terraform_version" "$MIN_TERRAFORM_VERSION" ||
  die "Terraform $MIN_TERRAFORM_VERSION or newer is required; detected $current_terraform_version."

printf 'AWS CLI:  %s\n' "$current_aws_version"
printf 'Terraform: %s\n' "$current_terraform_version"
printf 'Both tools are installed and meet the project requirements.\n'
