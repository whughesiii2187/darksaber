#!/usr/bin/env bash

# Remove BlueBuild's build-time leftovers. Runs as the last module.

set -oue pipefail

# The BlueBuild CLI is only needed while building; nothing in the image
# calls it at runtime
rm -f /usr/bin/bluebuild

# Keep nushell itself: the default-flatpaks boot services
# (system-flatpak-setup, user-flatpak-setup) are nushell scripts. Its
# bundled plugins are unused
rm -f /usr/libexec/bluebuild/nu/nu_plugin_*

# Unused at runtime: cosign (bootc and podman verify image signatures
# without it) and the AWS Python SDK that the base image pulls in
dnf -y remove cosign python3-boto3 python3-s3transfer python3-botocore

# Host Vulkan drivers for AMD/Intel: niri, Quickshell and Ghostty render
# with OpenGL, and Flatpaks bring their own Mesa. Layer it back
# (`rpm-ostree install mesa-vulkan-drivers`) for Vulkan apps on the host.
# The NVIDIA image gets Vulkan from the NVIDIA driver instead
dnf -y remove mesa-vulkan-drivers

# ibus and its CJK input engines; only needed for typing non-Latin scripts
dnf -y remove 'ibus*'

for pkg in cosign python3-botocore mesa-vulkan-drivers ibus; do
  if rpm -q "$pkg"; then
    echo "$pkg is still installed" >&2
    exit 1
  fi
done

# Fail the build if the first-boot Flatpak setup can no longer run
/usr/libexec/bluebuild/nu/nu --version
test -x /usr/libexec/bluebuild/default-flatpaks/system-flatpak-setup
if rpm -q firefox; then
  echo "firefox is still installed" >&2
  exit 1
fi
