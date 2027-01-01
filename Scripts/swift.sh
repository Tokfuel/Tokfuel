#!/bin/bash
# 使える Xcode を選んでから swift を呼ぶ。例: bash Scripts/swift.sh test
# make にしないのは、/usr/bin/make も Xcode 経由で動き、壊れた Xcode が選ばれていると起動しないため。
# PATH の swift（swiftly など）は Xcode の SDK と版が合わないことがあるので、xcrun 経由で呼ぶ。
set -euo pipefail

source "$(dirname "$0")/xcode.sh"
exec xcrun swift "$@"
