#!/bin/sh
# install.sh — install qdata into ~/.local (no root needed). Linux and macOS, x86-64 or arm64.
#
#   curl -fsSL https://cuiqanalytics.github.io/qdata/install.sh | sh
#
# Re-running it replaces the previous install (upgrade in place). QDATA_URL overrides the
# download location (a file:// URL works too, for testing a local build).
# On Windows, use install.ps1 instead.
set -eu

repo="cuiqanalytics/qdata"
lib_dir="${HOME}/.local/lib/qdata"
bin_dir="${HOME}/.local/bin"

case "$(uname -s)/$(uname -m)" in
	Linux/x86_64|Linux/amd64)   platform=linux-x86_64 ;;
	Linux/aarch64|Linux/arm64)  platform=linux-arm64 ;;
	Darwin/arm64)               platform=macos-arm64 ;;
	Darwin/x86_64)              platform=macos-x86_64 ;;
	*) echo "qdata has no build for $(uname -s) $(uname -m)."
	   echo "Builds exist for Linux and macOS (x86-64, arm64) and Windows x86-64 (install.ps1)."
	   exit 1 ;;
esac
name="qdata-cli-${platform}"
url="${QDATA_URL:-https://github.com/${repo}/releases/latest/download/${name}.tar.gz}"

echo "Downloading ${url}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 --retry-delay 2 "$url" | tar xz -C "$tmp"

rm -rf "$lib_dir"
mkdir -p "$(dirname "$lib_dir")"
mv "$tmp/$name" "$lib_dir"

# qdata finds its libduckdb next to the real binary, so a plain symlink is enough
mkdir -p "$bin_dir"
ln -sf "$lib_dir/qdata" "$bin_dir/qdata"

echo "Installed to $lib_dir"
echo "Linked $bin_dir/qdata -> $lib_dir/qdata"

case ":$PATH:" in
	*":$bin_dir:"*) ;;
	*) echo "Add $bin_dir to your PATH (e.g. in ~/.bashrc or ~/.zshrc): export PATH=\"$bin_dir:\$PATH\"" ;;
esac

"$bin_dir/qdata" --version
echo "Try it: cd $lib_dir/examples && qdata run sql_pipeline"
