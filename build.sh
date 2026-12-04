#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

make clean
make
codesign --force --sign - --entitlements config/cs-debugger.plist bin/PolytoriaDumper
codesign --verify --strict bin/PolytoriaDumper
printf 'Built and signed: %s/bin/PolytoriaDumper\n' "$PWD"
