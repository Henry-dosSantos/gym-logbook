#!/bin/bash
# Puts the other three branches of tonight onto this checkout, for the shared run only. Never pushed.
set -euo pipefail
git config user.name "QA merge"; git config user.email "qa@localhost"
for sha in 19838a6efbd719ef5f79f6f2d5d73a475fc4b1eb d33a170be22642a06afc9cb22ff559b1c7097fad 688bafed495f93f75d077068d498f811ae28350c; do
  git merge --no-edit "$sha" > /dev/null || {
    # The one known conflict: the end of AppModel.saveNow, where both sides add to the same line.
    [ "$(git diff --name-only --diff-filter=U)" = ios/DossierTap/Sources/AppModel.swift ] || { git status; exit 1; }
    python3 - <<'PY'
import re
f = "ios/DossierTap/Sources/AppModel.swift"
s = open(f).read()
s, n = re.subn(r"<<<<<<< HEAD\n            onSaved\?\(persisted\)\n            return true\n=======\n"
               r"            onSaved\?\(persisted, setupBackup\(\)\)\n>>>>>>> \S+\n",
               "            onSaved?(persisted, setupBackup())\n            return true\n", s)
assert n == 1 and "<<<<<<<" not in s
open(f, "w").write(s)
PY
    git commit -qam "Shared QA merge"
  }
  echo "QA merged $sha"
done
