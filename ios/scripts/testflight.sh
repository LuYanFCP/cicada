#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
ENV=~/.thoth-signing/ios-appstore.env
[[ -f $ENV ]] || { echo "no $ENV: ios/tools/provision.py appstore > $ENV"; exit 1; }
# shellcheck disable=SC1090
source "$ENV"
RELEASE=1 DEVICE=1 ios/scripts/build.sh
OUT=ios/build/testflight
rm -rf "$OUT" && mkdir -p "$OUT/Payload"
cp -R ios/build/device/Thoth.app "$OUT/Payload/"
(cd "$OUT" && zip -qry Thoth.ipa Payload)
echo "Packed $OUT/Thoth.ipa"
[[ "${1:-}" == --no-upload ]] && exit 0
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
API_PRIVATE_KEYS_DIR=~/.thoth-signing xcrun altool --validate-app -f "$OUT/Thoth.ipa" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
API_PRIVATE_KEYS_DIR=~/.thoth-signing xcrun altool --upload-app -f "$OUT/Thoth.ipa" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
