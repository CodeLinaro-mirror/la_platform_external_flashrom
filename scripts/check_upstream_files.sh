#!/usr/bin/env bash

# Check if any of the files in the current commit exist in the upstream repository.
# The upstream version is identified from the METADATA file.

set -o errexit
set -o errtrace
set -o pipefail
set -o nounset

IFS=$' \n\t'

trap 'echo "Aborting due to errexit on line $LINENO. Exit code: $?" >&2' ERR

PARENT_COUNT=$(git rev-list --parents -n 1 ${PREUPLOAD_COMMIT} | wc -w)

# In 'git rev-list --parents', the first hash is the commit itself.
# 2 hashes = 1 parent (normal), 3+ hashes = 2+ parents (merge).
if [ "$PARENT_COUNT" -gt 2 ]; then
    # Skip upstream checks for merge commits.
    exit 0
fi

# Extract the upstream commit/version from METADATA.
# We are looking for the version field in the identifier block.
UPSTREAM_VERSION="$(grep -A 5 "identifier {" METADATA | grep "version:" | sed 's/.*"\(.*\)".*/\1/' | head -n 1)"

if [ -z "${UPSTREAM_VERSION}" ]; then
    echo "Error: Could not find upstream version in METADATA."
    exit 1
fi

# Get the list of files in the upstream version.
# Try to use local objects first.
UPSTREAM_FILES="$(git ls-tree -r "${UPSTREAM_VERSION}" --name-only 2>/dev/null || true)"

if [ -z "${UPSTREAM_FILES}" ]; then
    echo "Warning: Could not list files for upstream version ${UPSTREAM_VERSION} locally."
    echo "Attempting to fetch only the specified commit from the URL in METADATA..."
    UPSTREAM_URL="$(grep "value:" METADATA | grep "https" | sed 's/.*"\(.*\)".*/\1/' | head -n 1)"
    if [ -z "${UPSTREAM_URL}" ]; then
        echo "Error: Could not find upstream URL in METADATA."
        exit 1
    fi

    # Fetch only the specific commit with depth 1 to minimize data transfer.
    git fetch --depth=1 "${UPSTREAM_URL}" "${UPSTREAM_VERSION}"
    UPSTREAM_FILES="$(git ls-tree -r "${UPSTREAM_VERSION}" --name-only)"
fi

# Preupload files are provided by repo upload as arguments.
EXIT_CODE=0
for file in "$@"; do
    # Skip potential empty tokens
    [ -z "${file}" ] && continue

    if grep -Fxq "${file}" <<< "${UPSTREAM_FILES}"; then
        echo "Error: File '${file}' exists in upstream repository and should not be modified."
        EXIT_CODE=1
    fi
done

exit ${EXIT_CODE}
