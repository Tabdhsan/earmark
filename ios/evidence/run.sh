#!/bin/bash
# Temporary: drives the app in the simulator against a fake ABS server, saving shots and video.
OUT=/tmp/earmark-shots; mkdir -p $OUT
xcrun simctl list devices available | grep -E 'iOS|iPhone' | tee $OUT/devices.txt
python3 evidence/mock_abs.py > $OUT/server.log 2>&1 &
UDIDS=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=[x for k,v in json.load(sys.stdin)['devices'].items() if 'iOS' in k for x in v if x['name'].startswith('iPhone')]
pick=[d[0]]+[x for x in d[1:] if any(w in x['name'] for w in ('Duo','Fold','Ultra'))][:1]
print(' '.join(x['udid'] for x in pick))")
RC=0; n=0
for SIM in $UDIDS; do
  n=$((n+1)); mkdir -p $OUT/dev$n
  xcrun simctl boot $SIM 2>/dev/null; xcrun simctl bootstatus $SIM > /dev/null
  xcrun simctl ui $SIM appearance light
  xcrun simctl io $SIM recordVideo --codec h264 --force $OUT/dev$n/flow.mp4 & REC=$!
  TEST_RUNNER_SHOTS=$OUT/dev$n xcodebuild test -project Earmark.xcodeproj -scheme EarmarkUI -destination "id=$SIM" CODE_SIGNING_ALLOWED=NO > $OUT/dev$n/uitest.log 2>&1 || RC=1
  kill -INT $REC; wait $REC
  grep -E "error:|Test Case|NOTE" $OUT/dev$n/uitest.log | head -60
  xcrun simctl shutdown $SIM
done
cat $OUT/server.log | head -40
exit $RC
