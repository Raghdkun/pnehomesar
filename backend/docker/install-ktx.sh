#!/bin/sh
# Installs KTX-Software (Khronos): the "ktx" and "toktx" programs glTF
# Transform uses to compress textures for the HD copy.
#
# The package is fetched from the project's GitHub releases and checked
# against a checksum written here, not one fetched alongside it. To move to
# a newer release, change the version and both checksums together (each
# release publishes a ".deb.sha1" file beside every package).
set -eu

KTX_VERSION="4.4.2"

case "$(dpkg --print-architecture)" in
    arm64) arch="arm64";  sha1="672af5f38409058f09a84600fd5a0675d2354935" ;;
    amd64) arch="x86_64"; sha1="b7d4a0833a5aff570f01f56413e40ea8db291212" ;;
    *) echo "No KTX-Software package for this architecture." >&2; exit 1 ;;
esac

file="KTX-Software-${KTX_VERSION}-Linux-${arch}.deb"

cd /tmp
curl -fsSL -o "$file" "https://github.com/KhronosGroup/KTX-Software/releases/download/v${KTX_VERSION}/${file}"
echo "${sha1}  ${file}" | sha1sum -c -

apt-get update -qq
apt-get install -y -qq --no-install-recommends "./${file}"
rm -rf /var/lib/apt/lists/* "$file"

ktx --version
