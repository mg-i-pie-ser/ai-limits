#!/bin/bash
# Builds AI Limits on this Mac, copies it to Applications and starts it.
cd "$(dirname "$0")" || exit 1
{
  set -e
  if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Installing the Apple Command Line Tools. Run this file again when done."
    xcode-select --install
    exit 1
  fi
  bash build.sh
  pkill -x AILimits || true
  rm -rf "/Applications/AI Limits.app"
  cp -R "build/AI Limits.app" "/Applications/"
  open "/Applications/AI Limits.app"
  echo "DONE: look at the menu bar. You can close this window."
} 2>&1 | tee build.log
