#!/bin/zsh
# Captures the windows of the running test build in one test slot to PNG
# files, without bringing it to the front: the window server draws each
# window by its number (screencapture -l), so the capture works while the
# window is behind others or the user is in another Space. It fails for a
# window in Stage Manager's strip, of which the window server keeps only a
# thumbnail; a test app opened in the background (open -g) with Stage
# Manager on lands there.
#
# Usage:
#   capture-test-window.sh --slot N [--title TEXT] <output.png>
#
# Captures every window of the test app in slot N (build-release.sh --test N)
# whose title contains TEXT (all its windows without --title). With one
# window the image goes to <output.png>; with more, to <output>-1.png,
# <output>-2.png and so on, in front-to-back order. Prints each image's path
# with its window's title and size in points; the images are at the screen's
# pixel scale, without the window shadow.
#
# Needs Screen Recording permission for the app that runs this script.
# A minimized window cannot be captured.
set -uo pipefail

slot=
title=
out=
while (( $# )); do
  case $1 in
    --slot)
      [[ ${2:-} == [1-9] ]] || { print -u2 -- "--slot needs a slot number, 1-9"; exit 2 }
      slot=$2
      shift ;;
    --title)
      (( $# > 1 )) || { print -u2 -- "--title needs a text"; exit 2 }
      title=$2
      shift ;;
    -*) print -u2 -- "unknown option: $1"; exit 2 ;;
    *) out=$1 ;;
  esac
  shift
done
[[ -n $slot && -n $out ]] || { print -u2 "usage: ${0:t} --slot N [--title TEXT] <output.png>"; exit 2 }

here=${0:A:h}
root=${here:h:h}
main_checkout=$(git -C $root rev-parse --path-format=absolute --git-common-dir)/..
main_checkout=${main_checkout:A}
exe=$main_checkout/build/test-$slot/Quiltbit.app/Contents/MacOS/Quiltbit

die() { print -u2 "error: $*"; exit 1; }

pid=$(pgrep -f "^$exe( |\$)" | head -1)
[[ -n $pid ]] || die "the test app in slot $slot is not running ($exe)"

# The app's windows in the normal layer, front to back: number, width and
# height in points, whether on screen (1 or 0), title. CoreGraphics is reached through the Swift
# interpreter, as no command-line tool lists windows.
windows=$(swift - $pid <<'EOF'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where w[kCGWindowOwnerPID as String] as? Int == pid && w[kCGWindowLayer as String] as? Int == 0 {
    let bounds = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    let name = (w[kCGWindowName as String] as? String ?? "").replacingOccurrences(of: "\t", with: " ")
    let onScreen = w[kCGWindowIsOnscreen as String] as? Bool ?? false
    print("\(w[kCGWindowNumber as String]!)\t\(Int(bounds["Width"] ?? 0))\t\(Int(bounds["Height"] ?? 0))\t\(onScreen ? 1 : 0)\t\(name)")
}
EOF
) || die "could not list the windows"

# Windows with no title that are small or off screen are the app's helper
# windows, such as the toolbar's, a status item's or an unshown panel.
matches=()
for line in ${(f)windows}; do
  parts=("${(@ps:\t:)line}")
  name=${parts[5]:-}
  [[ -z $name ]] && (( parts[2] < 100 || parts[3] < 100 || parts[4] == 0 )) && continue
  [[ -n $title && $name != *$title* ]] && continue
  matches+=($line)
done
(( ${#matches} )) || die "no window${title:+ with \"$title\" in its title} in slot $slot; the app may be starting, or its windows minimized"

mkdir -p ${out:h}
n=0
for line in $matches; do
  parts=("${(@ps:\t:)line}")
  (( n++ ))
  file=$out
  (( ${#matches} > 1 )) && file=${out:r}-$n.png
  screencapture -x -o -l ${parts[1]} $file 2>/dev/null && [[ -s $file ]] \
    || die "could not capture window ${parts[1]} (${parts[5]:-untitled}, ${parts[2]}x${parts[3]} pt): a window in Stage Manager's strip is only a thumbnail and cannot be captured until it is on the stage; otherwise check Screen Recording permission"
  print "$file: ${parts[5]:-untitled}, ${parts[2]}x${parts[3]} pt"
done
