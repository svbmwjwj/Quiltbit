#!/bin/zsh
# Checks that no test build of Quiltbit is left behind, and removes what can
# safely be removed. Every test session must run it before it ends, and end
# only once it reports nothing left (exit status 0).
#
# Usage:
#   check-test-cleanup.sh          Report leftovers, change nothing.
#   check-test-cleanup.sh --clean  Also boot out test launch agents and delete
#                                  test app bundles and preference files that
#                                  no process runs from.
#   check-test-cleanup.sh --slot N [--clean]
#                                  Only check (and clean) test slot N (1-9) of
#                                  build-release.sh --test N, identifier
#                                  io.github.svbmwjwj.quiltbit.test-N. A
#                                  session ends with this one, so that it never
#                                  deletes the test apps of other sessions.
#
# A test build is one under any bundle identifier other than the installed
# app's, io.github.svbmwjwj.quiltbit (build-release.sh --test). Since
# early versions, test builds run the core in the app and register nothing with the
# system; older ones registered a launch agent. Checked:
#   - background items in `sfltool dumpbtm` for a test identifier;
#   - test app bundles in the build folders of every worktree and in the
#     session temporary folders;
#   - processes running from a test app bundle;
#   - test launch agents loaded in launchd;
#   - preference files of a test identifier in ~/Library/Preferences, which
#     a test build writes even when run with --profile.
#
# The installed app, /Applications/Quiltbit.app, its processes, its launch
# agent and its background items are never touched. Running test apps are
# never quit: they may belong to another session that is still testing.
# Background items cannot be removed one by one (`sfltool resetbtm` resets
# those of every app): once their app bundle is deleted they run nothing, and
# macOS drops them at the next restart or login.
set -uo pipefail

clean=false
slot=
while (( $# )); do
  case $1 in
    --clean) clean=true ;;
    --slot)
      [[ ${2:-} == [1-9] ]] || { print -u2 -- "--slot needs a slot number, 1-9"; exit 2 }
      slot=$2
      shift ;;
    *) print -u2 "unknown option: $1"; exit 2 ;;
  esac
  shift
done

release_id=io.github.svbmwjwj.quiltbit
installed=/Applications/Quiltbit.app
here=${0:A:h}
root=${here:h:h}
uid=$(id -u)
left=0

section() { print "\n== $*"; }
leftover() { print "  $*"; (( left++ )); }

# Whether a bundle identifier is a test build's: mentions Quiltbit, and is
# neither the installed app's nor its broker's. With --slot, only that slot's.
is_test_id() {
  local id=${1:l}
  if [[ -n $slot ]]; then
    [[ $id == $release_id.test-$slot || $id == $release_id.test-$slot.broker ]]
    return
  fi
  [[ $id == *quiltbit* && $id != $release_id && $id != $release_id.broker ]]
}

[[ -n $slot ]] && print "Test slot $slot only: $release_id.test-$slot"

# 1. Processes running from any Quiltbit bundle but the installed one.
section "Test processes"
typeset -A running_apps running_ids
while read -r pid exe; do
  [[ $exe == */Contents/MacOS/Quiltbit(|Core|Broker) ]] || continue
  app=${exe%/Contents/MacOS/*}
  [[ $app == $installed ]] && continue
  id=$(plutil -extract CFBundleIdentifier raw $app/Contents/Info.plist 2>/dev/null) || id=
  # With --slot, a process whose bundle cannot be read is reported anyway.
  [[ -n $slot && -n $id ]] && ! is_test_id $id && continue
  running_apps[$app]=1
  [[ -n $id ]] && running_ids[${id:l}]=1
  leftover "pid $pid: $exe"
  print "    stop it: kill $pid"
done < <(ps -axo pid=,comm=)

# 2. Test app bundles in the build folders and session temporary folders.
section "Test app bundles"
search=()
for wt in ${(f)"$(git -C $root worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')"}; do
  search+=($wt/build(N/))
done
search+=(/private/tmp/claude-$uid(N/))
[[ -n ${TMPDIR:-} && -d $TMPDIR ]] && search+=(${TMPDIR%/})
apps=()
if (( ${#search} )); then
  apps=(${(f)"$(find $search -name '*.app' -type d -prune 2>/dev/null)"})
fi
for app in $apps; do
  [[ -f $app/Contents/Info.plist ]] || continue
  id=$(plutil -extract CFBundleIdentifier raw $app/Contents/Info.plist 2>/dev/null) || continue
  is_test_id $id || continue
  if [[ -n ${running_apps[$app]:-} ]]; then
    leftover "$app ($id), in use; quit it first"
  elif $clean; then
    # Its launch agent first, while launchd still knows where it is.
    launchctl bootout gui/$uid/$id.broker 2>/dev/null && print "  booted out $id.broker"
    rm -rf $app && print "  deleted $app ($id)"
  else
    leftover "$app ($id)"
    print "    delete it: rm -rf ${(q)app}"
  fi
done

# 3. Test launch agents loaded in launchd. Labels starting with
# "application." are those of running apps, listed above as processes.
section "Test launch agents"
for label in ${(f)"$(launchctl list | awk 'NR > 1 {print $3}')"}; do
  [[ $label == application.* ]] && continue
  is_test_id $label || continue
  if $clean && (( ${#running_apps} == 0 )); then
    launchctl bootout gui/$uid/$label 2>/dev/null && print "  booted out $label" && continue
  fi
  leftover "$label"
  print "    unload it: launchctl bootout gui/$uid/$label"
done

# 4. Preference files of test identifiers. cfprefsd caches them, so they
# are deleted through defaults before the file goes.
section "Test preference files"
for plist in ~/Library/Preferences/*.plist(N); do
  id=${plist:t:r}
  is_test_id $id || continue
  if [[ -n ${running_ids[${id:l}]:-} ]]; then
    leftover "$plist, in use; quit its app first"
  elif $clean; then
    defaults delete $id 2>/dev/null
    rm -f $plist && print "  deleted $plist"
  else
    leftover "$plist"
    print "    delete it: defaults delete $id; rm -f ${(q)plist}"
  fi
done

# 5. Background items, as System Settings shows under Login Items.
section "Background items (sfltool dumpbtm)"
if ! dump=$(sfltool dumpbtm 2>/dev/null); then
  leftover "sfltool dumpbtm failed; check System Settings > General > Login Items & Extensions"
else
  # One record per block, from "#n:" to the next one: printed when any of its
  # identifiers is a test build's.
  records=$(print -r -- $dump | awk -v release=$release_id -v slot=$slot '
    function flush() {
      if (record != "" && test) print record
      record = ""; test = 0
    }
    function check(id) {
      id = tolower(id)
      sub(/^[0-9]+\./, "", id)
      if (slot != "") {
        if (id == release ".test-" slot || id == release ".test-" slot ".broker") test = 1
      } else if (id ~ /quiltbit/ && id != release && id != release ".broker") test = 1
    }
    /^ *#[0-9]+:/ { flush(); record = $0; next }
    record != "" {
      record = record "\n" $0
      if ($1 == "Identifier:" || $1 == "Bundle" || $1 == "Parent") check($NF)
    }
    END { flush() }')
  if [[ -n $records ]]; then
    leftover "background items of test builds; they run nothing once their app is deleted, and go at the next restart or login:"
    print -r -- $records | sed 's/^/    /'
  fi
fi

section "Result"
if (( left )); then
  print "$left left over"
  exit 1
fi
print "nothing left over"
