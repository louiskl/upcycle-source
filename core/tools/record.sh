#!/bin/sh
# Fills "out" in core/testdata/*.json from the iOS app (the reference), then re-normalises the files.
set -e
cd "$(dirname "$0")/../.."
python3 core/tools/vectors.py >/dev/null
TEST_RUNNER_UPCYCLE_RECORD=1 xcodebuild test -scheme PitPatBridge -destination 'id=2C33F6B9-45F7-4FC8-9E14-17F6F64A2C5E' \
  -derivedDataPath build/test-dd STRAVA_CLIENT_ID= STRAVA_CLIENT_SECRET= -only-testing:PitPatBridgeTests/VectorTests | grep -E "error:|TEST "
python3 core/tools/vectors.py
