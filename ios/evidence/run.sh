#!/bin/bash
# Temporary: runs one flow on one simulator against a fake ABS server, saving shots.
OUT=/tmp/earmark-shots; mkdir -p $OUT
SIM=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
def want(n): return n==sys.argv[1] if sys.argv[1]!='any' else n.startswith('iPhone') and 'Duo' not in n and '18 Pro' not in n
print(next(x['udid'] for k,v in json.load(sys.stdin)['devices'].items() if 'iOS' in k for x in v if want(x['name'])))" "$1")
xcrun -sdk iphonesimulator clang -arch arm64 -mios-simulator-version-min=17.0 -O2 -o /tmp/duo_fold evidence/duo_fold.c -framework IOKit -framework CoreFoundation && codesign -f -s - /tmp/duo_fold
SIM=$SIM python3 evidence/mock_abs.py > $OUT/server.log 2>&1 &
xcrun simctl list devices available | grep iPhone; echo "using $SIM"
ARGS=(-project Earmark.xcodeproj -scheme EarmarkUI -destination "id=$SIM" CODE_SIGNING_ALLOWED=NO)
xcodebuild build-for-testing "${ARGS[@]}" > $OUT/build.log 2>&1 || { grep error: $OUT/build.log; exit 1; }
xcrun simctl bootstatus $SIM -b | tail -2; xcrun simctl ui $SIM appearance light
xcrun simctl io $SIM enumerate > $OUT/displays.txt 2>&1
if [ "$2" = testFlow ]; then
  INNER=$(python3 -c "import re;print(next(re.search(r'UUID: (\S+)',p)[1] for p in open('$OUT/displays.txt').read().split('Port:') if 'Default width: 2007' in p))")
  xcrun simctl io $SIM recordVideo --codec h264 --display=$INNER --force $OUT/flow.mp4 > $OUT/video.log 2>&1 & REC=$!
fi
TEST_RUNNER_SHOTS=$OUT xcodebuild test-without-building "${ARGS[@]}" -only-testing:EarmarkUITests/Tour/$2 > $OUT/uitest.log 2>&1; RC=$?
[ -n "$REC" ] && kill -INT $REC && wait $REC
grep -E "error:|Test Case|NOTE" $OUT/uitest.log; grep -E "SIMCTL (spawn|io .*shot)" $OUT/server.log
exit $RC
