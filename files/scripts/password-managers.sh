#!/usr/bin/env bash

# Install Bitwarden and Proton Pass from their vendors' RPMs.
#
# Not Flatpaks: both apps copy through Wayland's data-control protocol, which
# niri hides from sandboxed apps, so copying from the Flatpaks does nothing.
#
# The RPMs aren't signed and neither vendor has a dnf repo, so this checks
# each download against the SHA-512 the vendor publishes, then tells rpm to
# skip the signature check. Every build picks up the current versions.

set -oue pipefail

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

fetch() {
  curl -fsSL --proto '=https' --retry 5 --retry-all-errors "$@"
}

# download_rpm <url> <sha512 in hex> <output file>
download_rpm() {
  if [[ ! "$2" =~ ^[0-9a-f]{128}$ ]]; then
    echo "No valid SHA-512 published for $1" >&2
    exit 1
  fi
  echo "Downloading $1"
  fetch -o "$3" "$1"
  echo "$2  $3" | sha512sum --check --strict
}

## Bitwarden ##
# The checksum comes from Bitwarden's update server; the download link
# redirects to the current RPM on GitHub. If a release reaches one before the
# other, the checksum won't match and the build fails; just rerun it later
fetch -o "$workdir/bitwarden.yml" https://artifacts.bitwarden.com/desktop/latest-linux.yml
bw_version="$(awk '$1 == "version:" { print $2; exit }' "$workdir/bitwarden.yml")"
bw_rpm="Bitwarden-${bw_version}-x86_64.rpm"
bw_sha512="$(awk -v rpm="$bw_rpm" '
  $1 == "-" && $2 == "url:" { found = ($3 == rpm) }
  found && $1 == "sha512:" { print $2; exit }
' "$workdir/bitwarden.yml" | base64 -d | od -An -v -tx1 | tr -d ' \n')"
download_rpm \
  "https://bitwarden.com/download/?app=desktop&platform=linux&variant=rpm" \
  "$bw_sha512" "$workdir/bitwarden.rpm"

## Proton Pass ##
# The newest stable release that has finished its gradual rollout
fetch -o "$workdir/proton.json" https://proton.me/download/PassDesktop/linux/x64/version.json
read -r pass_url pass_sha512 < <(jq -r '
  [.Releases[] | select(.CategoryName == "Stable" and .RolloutPercentage == 1)][0]
  | .File[] | select(.Url | endswith(".rpm"))
  | "\(.Url) \(.Sha512CheckSum)"
' "$workdir/proton.json")
download_rpm "$pass_url" "$pass_sha512" "$workdir/proton-pass.rpm"

## Install ##
# Dependencies first, so they still get their signatures checked
mapfile -t deps < <(
  rpm -qp --nosignature --requires "$workdir/bitwarden.rpm" "$workdir/proton-pass.rpm" |
    grep -vE '^(rpmlib\(|/bin/sh)' | sort -u
)
dnf -y install "${deps[@]}"
# Everything left is the two local files; no repos, so nothing unsigned can
# be pulled in alongside them
rpm -U --nosignature "$workdir/bitwarden.rpm" "$workdir/proton-pass.rpm"

# Bitwarden's installer makes this setuid root when user namespaces don't work,
# which is the case in the build container but not on the installed system
chmod 0755 /opt/Bitwarden/chrome-sandbox

# Fail the build early if either app is missing
rpm -q bitwarden proton-pass
test -x /opt/Bitwarden/bitwarden
test -x "/usr/lib/proton-pass/Proton Pass"
test -f /usr/share/applications/bitwarden.desktop
test -f /usr/share/applications/proton-pass.desktop
