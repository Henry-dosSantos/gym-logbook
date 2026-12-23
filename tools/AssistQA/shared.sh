#!/bin/bash
# The assisted lift, import and backup checks one after another on one Mac. The first two use the same Release builds.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
export QA_BASE BACKUP_BEFORE=$QA_BASE
part=$1
shared=/tmp/sharedqa
if [ "$part" = build ]; then
  mkdir -p "$shared"; git -C "$root" worktree add -q "$shared/before" "$QA_BASE" || exit 1
  for v in after before; do
    src=$root; [ $v = before ] && src="$shared/before"
    cp "$root/tools/AssistQA/AssistQA.swift" "$root/tools/ImportQA/ImportQA.swift" "$src/ios/DossierTap/UITests/"
    (cd "$src/ios/DossierTap" && xcodegen generate > /dev/null && xcodebuild -scheme DossierTap -configuration Release \
      -destination "generic/platform=iOS Simulator" -derivedDataPath "$shared/dd-$v" build-for-testing > "$shared/$v.log" 2>&1) || {
        echo "QA build $v failed"; grep -E "error:" "$shared/$v.log" | sort -u | head -60; tail -20 "$shared/$v.log"; exit 1; }
    echo "QA built $v $(date +%T)"
    for qa in assistqa importqa; do mkdir -p /tmp/$qa; ln -sfn "$shared/dd-$v" "/tmp/$qa/dd-$v"; done
  done
  exit 0
fi
# These builds are already there.
xcodebuild() {
  case "$*" in *"/dd-after build-for-testing"* | *"/tmp/assistqa/dd-before build-for-testing"* | *"/tmp/importqa/dd-before build-for-testing"*) return 0 ;; esac
  command xcodebuild "$@"
}
export -f xcodebuild
bash "$root/tools/$part/run-ci.sh"; status=$?
command xcrun simctl shutdown all
exit $status
