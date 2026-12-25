#!/bin/bash
# build.sh [swift arguments]: builds or tests the app's model on Linux.
cd "$(dirname "$0")" && python3 prepare.py && swift "$@"
