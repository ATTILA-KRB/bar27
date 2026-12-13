#!/bin/bash
# Notarizes, then installs into /Applications on this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/notarize.sh
scripts/install.sh --no-build
