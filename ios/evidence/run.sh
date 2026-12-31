#!/bin/bash
# Temporary: runs one flow on one simulator against a fake ABS server, saving shots and video.
OUT=/tmp/earmark-shots; mkdir -p $OUT
python3 evidence/mock_abs.py > $OUT/server.log 2>&1 &
SIM=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
print(next(x['udid'] for k,v in json.load(sys.stdin)['devices'].items() if 'iOS' in k for x in v if x['name']==sys.argv[1]))" "$1")
xcrun simctl boot $SIM; ARGS=(-project Earmark.xcodeproj -scheme EarmarkUI -destination "id=$SIM" CODE_SIGNING_ALLOWED=NO)
xcodebuild build-for-testing "${ARGS[@]}" > $OUT/build.log 2>&1 || { grep error: $OUT/build.log; exit 1; }
xcrun simctl bootstatus $SIM > /dev/null; xcrun simctl ui $SIM appearance light
xcrun simctl io $SIM recordVideo --codec h264 --force $OUT/flow.mp4 & REC=$!
TEST_RUNNER_SHOTS=$OUT xcodebuild test-without-building "${ARGS[@]}" -only-testing:EarmarkUITests/Tour/$2 > $OUT/uitest.log 2>&1; RC=$?
kill -INT $REC; wait $REC
grep -E "error:|Test Case|NOTE" $OUT/uitest.log; grep -E "PROGRESS|AUDIO" $OUT/server.log | uniq | head -30
exit $RC
