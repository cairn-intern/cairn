#!/bin/sh
set -eu

# Cairn Code installer (Linux & macOS)
# Usage: curl -fsSL https://raw.githubusercontent.com/cairn/cairn/v0.4.1/install.sh | sh

REPO="cairn/cairn"
BINARY_NAME="cairn"
ASSET_NAME="cairn-code-linux-x86_64"

# The pin of the production release signing key: the SHA-256 of the
# key's raw 32-byte SLH-DSA-SHA2-128s public key, the same pin the
# updater embeds. The release's signature sidecar must name this pin.
SIGNING_KEY_SHA256="6b126d2ec3e88b5513d1b3d6c32be919872433b8545bc75fd3bbde24723d647c"

# Validate OS
OS="$(uname -s)"
ARCH="$(uname -m)"

case "$OS" in
    Linux)
        case "$ARCH" in
            x86_64|amd64)
                ASSET_NAME="cairn-code-linux-x86_64"
                ;;
            aarch64|arm64)
                ASSET_NAME="cairn-code-linux-aarch64"
                ;;
            *)
                echo "Error: Unsupported architecture '${ARCH}' on Linux." >&2
                exit 1
                ;;
        esac
        ;;
    Darwin)
        case "$ARCH" in
            arm64|aarch64)
                ASSET_NAME="cairn-code-macos-aarch64"
                ;;
            x86_64|amd64)
                ASSET_NAME="cairn-code-macos-x86_64"
                ;;
            *)
                echo "Error: Unsupported architecture '${ARCH}' on macOS." >&2
                exit 1
                ;;
        esac
        ;;
    *)
        echo "Error: Unsupported operating system '${OS}'. Cairn Code supports macOS and Linux." >&2
        exit 1
        ;;
esac

# Refuse to silently install over a Cargo development setup.
#
# Cairn's development builds are installed with `cargo install --path .`
# from the cairn-runtime and cairn-code checkouts, which puts `cairn` and
# `cairn-runtime` in Cargo's bin directory. The release and development
# builds share the `cairn` name, so with both installed, whichever
# directory comes first in PATH silently wins: a developer who runs this
# installer ends up testing the release build without knowing it (this
# has already happened), and the reverse order strands a release user on
# a development build. So when development builds are present, stop and
# offer the choice: delete the development builds and install the
# release build, or delete the release builds and keep the development
# ones. With no terminal to ask on, refuse and explain.
CARGO_BIN_DIR="${CARGO_HOME:-${HOME}/.cargo}/bin"
DEV_BINARIES=""
DEV_NEWEST_MTIME=0
for DEV_NAME in cairn cairn-runtime; do
    if [ -x "${CARGO_BIN_DIR}/${DEV_NAME}" ]; then
        DEV_BINARIES="${DEV_BINARIES}  ${CARGO_BIN_DIR}/${DEV_NAME}
"
        # stat is not portable: GNU uses -c %Y, BSD and macOS use -f %m.
        DEV_MTIME="$(stat -c %Y "${CARGO_BIN_DIR}/${DEV_NAME}" 2>/dev/null || stat -f %m "${CARGO_BIN_DIR}/${DEV_NAME}" 2>/dev/null || echo 0)"
        case "$DEV_MTIME" in
            ''|*[!0-9]*) DEV_MTIME=0 ;;
        esac
        if [ "$DEV_MTIME" -gt "$DEV_NEWEST_MTIME" ]; then
            DEV_NEWEST_MTIME="$DEV_MTIME"
        fi
    fi
done
# Switching to the development builds is only offered when they are
# recent (newest installed within the last 30 days). An old development
# build is exactly the stale-binary trap this guard exists to prevent,
# so a stale one is never offered as the build to keep.
DEV_RECENT=0
DEV_AGE_DAYS=""
if [ "$DEV_NEWEST_MTIME" -gt 0 ]; then
    DEV_AGE_DAYS=$(( ($(date +%s) - DEV_NEWEST_MTIME) / 86400 ))
    if [ "$DEV_AGE_DAYS" -le 30 ]; then
        DEV_RECENT=1
    fi
fi
if [ -n "$DEV_BINARIES" ]; then
    echo "Warning: you are trying to install a public release version of Cairn when" >&2
    echo "you seem to already have developer access. Development builds are already" >&2
    echo "installed in your PATH:" >&2
    printf '%s' "$DEV_BINARIES" >&2
    echo "Please update through git and cargo instead: pull your cairn-runtime and" >&2
    echo 'cairn-code checkouts and rebuild them with `cargo install --path .`.' >&2
    echo "The release and development builds share the cairn name, so with both" >&2
    echo "installed, whichever directory comes first in your PATH silently wins and" >&2
    echo "you end up running the other build without knowing it." >&2
    echo "" >&2
    if [ "$DEV_RECENT" -eq 0 ] && [ -n "$DEV_AGE_DAYS" ]; then
        echo "The newest development build here was installed ${DEV_AGE_DAYS} days ago," >&2
        echo "so switching to the development builds is not offered." >&2
        echo "" >&2
    fi
    CHOICE=""
    if [ -r /dev/tty ]; then
        echo "What would you like to do?"
        echo "  1) Remove the development builds and install the release build"
        if [ "$DEV_RECENT" -eq 1 ]; then
            echo "  2) Remove the release builds and keep the development builds"
            echo "  3) Cancel and change nothing"
            printf 'Choose [1/2/3]: '
        else
            echo "  2) Cancel and change nothing"
            printf 'Choose [1/2]: '
        fi
        read -r CHOICE < /dev/tty || CHOICE=""
    fi
    case "${CHOICE}:${DEV_RECENT}" in
        1:*)
            for DEV_NAME in cairn cairn-runtime; do
                rm -f "${CARGO_BIN_DIR}/${DEV_NAME}"
            done
            echo "Removed the development builds from ${CARGO_BIN_DIR}."
            echo "Continuing with the release install."
            ;;
        2:1)
            REMOVED_RELEASE=""
            for RELEASE_BIN in "${HOME}/.local/bin/cairn" "/usr/local/bin/cairn"; do
                # The release install also claims an `agent` alias next to
                # the binary; an alias pointing at this build goes with it.
                RELEASE_DIR="$(dirname "$RELEASE_BIN")"
                if [ -L "${RELEASE_DIR}/agent" ]; then
                    case "$(readlink "${RELEASE_DIR}/agent")" in
                        cairn|"${RELEASE_BIN}")
                            rm -f "${RELEASE_DIR}/agent" 2>/dev/null || true
                            ;;
                    esac
                fi
                if [ -e "$RELEASE_BIN" ]; then
                    if rm -f "$RELEASE_BIN" 2>/dev/null; then
                        REMOVED_RELEASE="${REMOVED_RELEASE}  ${RELEASE_BIN}
"
                    else
                        echo "Could not remove ${RELEASE_BIN}; remove it with:" >&2
                        echo "  sudo rm \"${RELEASE_BIN}\"" >&2
                    fi
                fi
            done
            if [ -n "$REMOVED_RELEASE" ]; then
                echo "Removed the release builds:"
                printf '%s' "$REMOVED_RELEASE"
            else
                echo "No release builds were found in ~/.local/bin or /usr/local/bin."
            fi
            echo "Keeping the development builds. Update them through git and cargo."
            exit 0
            ;;
        *)
            echo "Refusing to install alongside the development builds." >&2
            echo "" >&2
            echo "To install the release build instead, remove the development binaries first:" >&2
            echo "  rm \"${CARGO_BIN_DIR}/cairn\" \"${CARGO_BIN_DIR}/cairn-runtime\"" >&2
            echo "then run this installer again." >&2
            exit 1
            ;;
    esac
fi

# Require curl
if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required to download Cairn Code." >&2
    exit 1
fi

# Resolve "latest" to a pinned version tag before downloading anything.
# Fetching the binary and the checksum file from two separate "latest" URLs
# is a TOCTOU race: if a new release is published between the two downloads,
# the checksum will not match the binary and the install fails. Pinning both
# downloads to the same immutable release tag eliminates that window.
echo "Resolving latest release version..."
if ! RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest")"; then
    echo "Error: Failed to resolve the latest release version from the GitHub API." >&2
    exit 1
fi
TAG="$(printf '%s\n' "$RELEASE_JSON" | sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p')"
if [ -z "$TAG" ]; then
    echo "Error: Could not parse a release tag from the GitHub API response." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi
# The tag is interpolated into download URLs below; reject anything that
# does not look like a version tag.
case "$TAG" in
    *[!A-Za-z0-9._-]*)
        echo "Error: Refusing to use unexpected release tag '${TAG}'." >&2
        exit 1
        ;;
esac
echo "Latest release is ${TAG}."

# Determine install directory
if [ -n "${CAIRN_INSTALL_DIR:-}" ]; then
    INSTALL_DIR="$CAIRN_INSTALL_DIR"
elif [ -w "/usr/local/bin" ] && [ "$(id -u)" -eq 0 ]; then
    INSTALL_DIR="/usr/local/bin"
else
    INSTALL_DIR="${HOME}/.local/bin"
fi

mkdir -p "$INSTALL_DIR"

# Download the release's signed manifest and its signature sidecar,
# both pinned to the resolved tag, before the binary. The binary is
# verified below against the size and SHA-256 the manifest lists for
# it, and the sidecar must name the production signing key's pin.
#
# Honest limit: this script does not verify the manifest's SLH-DSA
# signature itself. A portable shell script has no SLH-DSA verifier
# among the tools it can rely on, and Cairn's signatures use the
# scheme's internal interface, which the external verifiers in
# standard tools do not check. So a release whose manifest and
# sidecar were both replaced together would pass here; the full
# signature check happens in `cairn update` and in the npm and PyPI
# launchers, which embed the key. What this script does guarantee is
# that the binary matches the manifest served with it, that the
# manifest names this release, and that the sidecar claims the
# production key.
MANIFEST_URL="https://github.com/${REPO}/releases/download/${TAG}/cairn-release-manifest.json"
SIDECAR_URL="https://github.com/${REPO}/releases/download/${TAG}/cairn-release-manifest.json.sig.json"
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET_NAME}"
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/cairn.XXXXXX")"
TMP_MANIFEST="$(mktemp "${TMPDIR:-/tmp}/cairn-manifest.XXXXXX")"
TMP_SIDECAR="$(mktemp "${TMPDIR:-/tmp}/cairn-sidecar.XXXXXX")"
trap 'rm -f "$TMP_FILE" "$TMP_MANIFEST" "$TMP_SIDECAR"' EXIT

echo "Downloading the signed release manifest from ${MANIFEST_URL}..."
if ! curl -fsSL "$MANIFEST_URL" -o "$TMP_MANIFEST"; then
    echo "Error: Failed to download cairn-release-manifest.json from ${MANIFEST_URL}." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi
if ! curl -fsSL "$SIDECAR_URL" -o "$TMP_SIDECAR"; then
    echo "Error: Failed to download the manifest signature sidecar from ${SIDECAR_URL}." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi

# The sidecar must be a schema 1 SLH-DSA-SHA2-128s sidecar naming the
# production key's pin.
SIDECAR_PIN="$(sed -n 's/.*"public_key_sha256":[[:space:]]*"\([0-9a-f]*\)".*/\1/p' "$TMP_SIDECAR" | head -n 1)"
if [ "$SIDECAR_PIN" != "$SIGNING_KEY_SHA256" ]; then
    echo "Error: The release signature sidecar does not name the production signing key." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi
if ! grep -q '"algorithm":[[:space:]]*"SLH-DSA-SHA2-128s"' "$TMP_SIDECAR"; then
    echo "Error: The release signature sidecar names an unexpected algorithm." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi

# The manifest must name the release being installed.
MANIFEST_VERSION="$(sed -n 's/.*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP_MANIFEST" | head -n 1)"
if [ "$MANIFEST_VERSION" != "${TAG#v}" ]; then
    echo "Error: The signed manifest names version '${MANIFEST_VERSION}', not ${TAG}." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi

# The signed size and SHA-256 for this platform's asset.
ASSET_JSON="$(sed -n "s/.*\"${ASSET_NAME}\":\({[^}]*}\).*/\1/p" "$TMP_MANIFEST" | head -n 1)"
EXPECTED="$(printf '%s' "$ASSET_JSON" | sed -n 's/.*"sha256":[[:space:]]*"\([0-9a-f]*\)".*/\1/p')"
EXPECTED_SIZE="$(printf '%s' "$ASSET_JSON" | sed -n 's/.*"size":[[:space:]]*\([0-9]*\).*/\1/p')"
case "$EXPECTED" in
    ????????????????????????????????????????????????????????????????)
        ;;
    *)
        echo "Error: No signed checksum found for ${ASSET_NAME} in the release manifest." >&2
        echo "Refusing to install an unverified binary." >&2
        exit 1
        ;;
esac
case "$EXPECTED_SIZE" in
    ''|*[!0-9]*)
        echo "Error: No signed size found for ${ASSET_NAME} in the release manifest." >&2
        echo "Refusing to install an unverified binary." >&2
        exit 1
        ;;
esac

echo "Downloading Cairn Code from ${DOWNLOAD_URL}..."
if ! curl -fsSL "$DOWNLOAD_URL" -o "$TMP_FILE"; then
    echo "Error: Failed to download ${ASSET_NAME} from ${DOWNLOAD_URL}." >&2
    if [ "$OS" = "Darwin" ]; then
        echo "macOS release binaries may not be published yet for release ${TAG}." >&2
    fi
    exit 1
fi

# Verify the binary against the signed size and checksum before installing
echo "Verifying against the signed manifest..."
ACTUAL_SIZE="$(wc -c < "$TMP_FILE" | tr -d ' ')"
if [ "$ACTUAL_SIZE" != "$EXPECTED_SIZE" ]; then
    echo "Error: Size mismatch for ${ASSET_NAME}." >&2
    echo "  Expected: ${EXPECTED_SIZE}" >&2
    echo "  Actual:   ${ACTUAL_SIZE}" >&2
    echo "The download may be corrupted or tampered with. Aborting." >&2
    exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL="$(sha256sum "$TMP_FILE" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
    ACTUAL="$(shasum -a 256 "$TMP_FILE" | awk '{print $1}')"
else
    echo "Error: Neither sha256sum nor shasum is available to verify the download." >&2
    echo "Refusing to install an unverified binary." >&2
    exit 1
fi

if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "Error: Checksum mismatch for ${ASSET_NAME}." >&2
    echo "  Expected: ${EXPECTED}" >&2
    echo "  Actual:   ${ACTUAL}" >&2
    echo "The download may be corrupted or tampered with. Aborting." >&2
    exit 1
fi
echo "Verified against the signed manifest."
chmod +x "$TMP_FILE"

DEST="${INSTALL_DIR}/${BINARY_NAME}"
mv -f "$TMP_FILE" "$DEST"
trap - EXIT

# Clean up the manifest files
rm -f "$TMP_MANIFEST" "$TMP_SIDECAR"

echo "Installed Cairn Code to ${DEST}"

# Claim the generic `agent` name in this directory too, the way the other
# terminal agents do: an `agent` symlink to the binary just installed, so
# the alias tracks `cairn update` instead of going stale the way a copy
# would. Only when the name is free or already ours: an `agent` that
# belongs to another tool, or anything else already there, is left
# exactly as found.
AGENT_LINK="${INSTALL_DIR}/agent"
if [ -L "$AGENT_LINK" ]; then
    case "$(readlink "$AGENT_LINK")" in
        "${BINARY_NAME}"|"${DEST}")
            ln -sf "$BINARY_NAME" "$AGENT_LINK"
            echo "Refreshed the agent alias: ${AGENT_LINK} -> ${BINARY_NAME}"
            ;;
        *)
            echo "Note: ${AGENT_LINK} already exists and is not Cairn's; leaving it as is."
            ;;
    esac
elif [ -e "$AGENT_LINK" ]; then
    echo "Note: ${AGENT_LINK} already exists and is not Cairn's; leaving it as is."
else
    ln -s "$BINARY_NAME" "$AGENT_LINK"
    echo "Also installed as ${AGENT_LINK} (alias for ${BINARY_NAME})"
fi

# Verify installation
if "$DEST" --version >/dev/null 2>&1; then
    VERSION="$("$DEST" --version)"
    echo "Successfully installed: ${VERSION}"
fi

# Check PATH
case ":${PATH}:" in
    *:"${INSTALL_DIR}":*)
        ;;
    *)
        echo ""
        echo "Note: '${INSTALL_DIR}' is not in your PATH."
        echo "Add it to your shell configuration (e.g. ~/.bashrc or ~/.zshrc):"
        echo "  export PATH=\"${INSTALL_DIR}:\$PATH\""
        ;;
esac
