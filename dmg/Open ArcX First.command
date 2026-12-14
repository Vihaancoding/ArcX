#!/bin/bash
# Double-click this once after downloading ArcX. It copies ArcX into Applications, clears the
# "downloaded from the internet" block that macOS puts on apps Apple has not notarized, and opens it.
cd "$(dirname "$0")" || exit 1
echo "Installing ArcX into Applications..."
rm -rf /Applications/ArcX.app
cp -R ArcX.app /Applications/ArcX.app || { echo "Could not copy ArcX to Applications."; exit 1; }
xattr -dr com.apple.quarantine /Applications/ArcX.app
open /Applications/ArcX.app
echo "Done. You can close this window."
