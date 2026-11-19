#!/usr/bin/env bash
set -e

export ANDROID_HOME="$HOME/.android-sdk"
export PATH="$HOME/.local/flutter/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"

AVD_NAME="Pocket_Pixel_7"

if ! "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" list avd | grep -q "$AVD_NAME"; then
  echo "AVD $AVD_NAME not found. Creating..."
  echo "no" | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd -n "$AVD_NAME" -k "system-images;android-34;google_apis;x86_64" -d "pixel_7" --force
fi

echo "Launching Android Emulator ($AVD_NAME)..."
exec "$ANDROID_HOME/emulator/emulator" -avd "$AVD_NAME" -gpu auto "$@"

