#!/bin/zsh
# Builds Quiltbit from a clean configure (Release, arm64) and
# installs it as /Applications/Quiltbit.app. The app keeps its settings in
# ~/Library/Preferences/Quiltbit and its data in
# ~/Library/Application Support/Quiltbit.
#
# Usage:
#   build-release.sh                   Build, then replace the installed app and
#                                      open it.
#   build-release.sh --test [1-9]      Build for testing, without installing, in
#                                      test slot 1 (the default) to 9; sessions
#                                      that test at the same time use different
#                                      slots. Run it with --profile=<folder> so
#                                      that it never uses the installed app's
#                                      settings and data. A test build runs the
#                                      core in the app and registers no
#                                      background item.
#   build-release.sh --dmg             Build and package a distributable .dmg in
#                                      build/dmg/ without touching
#                                      /Applications/Quiltbit.app. Optionally
#                                      re-signs with QUILTBIT_DEVELOPER_ID and
#                                      notarizes with QUILTBIT_NOTARY_PROFILE.
#
# A slot's test builds all have the bundle identifier
# io.github.svbmwjwj.quiltbit.test-<slot>, the path
# <main checkout>/build/test-<slot>/Quiltbit.app and an Apple Development
# signature: macOS never drops an app from its Local Network list, and would
# add every build with a new identity to it.
#
# Every test session must end by running
# check-test-cleanup.sh --slot <slot> --clean, and end only once it reports
# nothing left over; without --slot it would delete other sessions' test apps.
#
# Needs the libraries that build-deps.sh builds.
set -euo pipefail

test_slot=
build_dmg=
while (( $# )); do
  case $1 in
    --test)
      test_slot=1
      if [[ ${2:-} == [1-9] ]]; then
        test_slot=$2
        shift
      fi ;;
    --dmg)
      build_dmg=1 ;;
    *) print -u2 "unknown option: $1"; exit 2 ;;
  esac
  shift
done

if [[ -n $build_dmg && -n $test_slot ]]; then
  print -u2 "error: --dmg and --test cannot be used together"
  exit 2
fi

here=${0:A:h}
root=${here:h:h}
main_checkout=$(git -C $root rev-parse --path-format=absolute --git-common-dir)/..
main_checkout=${main_checkout:A}
deps=$main_checkout/.deps/quiltbit
prefix=$deps/prefix
boost=$deps/boost
qt=$deps/qt
source $here/deps-versions.sh
build_dir=$root/build/release

die() { print -u2 "error: $*"; exit 1; }
step() { print "==> $*"; }

[[ -f $deps/stamp ]] || die "no dependencies in $deps; run dist/mac/build-deps.sh first"

if [[ -n $test_slot ]]; then
  test_app=$main_checkout/build/test-$test_slot/Quiltbit.app
  if pgrep -f "^$test_app/Contents/MacOS/" > /dev/null; then
    die "the test app in slot $test_slot is running; quit it or use another slot"
  fi
  sign_identity=$(security find-identity -v -p codesigning | awk '/"Apple Development: / {print $2; exit}')
  [[ -n $sign_identity ]] || die "no Apple Development certificate in the keychain; create one in Xcode > Settings > Accounts"
else
  sign_identity=-
fi

# 1. Clean configure and build.
step "Configuring in $build_dir"
rm -rf $build_dir
cmake_args=(
  -S $root -B $build_dir -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_OSX_ARCHITECTURES=arm64
  -DCMAKE_OSX_DEPLOYMENT_TARGET=$macos_min
  "-DCMAKE_PREFIX_PATH=$prefix;$qt"
  -DBOOST_ROOT=$boost/lib/cmake
  # Homebrew's libraries must not be picked up: its OpenSSL is another version
  # than the one libtorrent was built with.
  "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"
  -DOPENSSL_USE_STATIC_LIBS=ON
  -DOPENSSL_INCLUDE_DIR=$prefix/include
  -DOPENSSL_CRYPTO_LIBRARY=$prefix/lib/libcrypto.a
  -DOPENSSL_SSL_LIBRARY=$prefix/lib/libssl.a
  -DGUI=OFF -DMACOS_NATIVE_UI=ON
  # The released app must not contain this Mac's paths.
  "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$deps/= -ffile-prefix-map=$root/="
  "-DCMAKE_OBJCXX_FLAGS=-ffile-prefix-map=$deps/= -ffile-prefix-map=$root/="
  "-DCMAKE_Swift_FLAGS=-file-prefix-map $root/="
)
[[ -n $test_slot ]] && cmake_args+=(-DQUILTBIT_BUNDLE_ID=io.github.svbmwjwj.quiltbit.test-$test_slot)
PKG_CONFIG_LIBDIR=$build_dir/no-packages cmake $cmake_args
if grep -E -o '(/opt/homebrew|/usr/local)/([^ ;]*\.(a|dylib|tbd)|include[^ ;]*)' $build_dir/build.ninja | sort -u | grep .; then
  die "the build would use the libraries above, which are not from build-deps.sh"
fi
step "Building"
cmake --build $build_dir

# 2. Bundle Qt into a copy of the app.
stage=$build_dir/stage
app=$stage/Quiltbit.app
rm -rf $stage
mkdir -p $stage
ditto $build_dir/Quiltbit.app $app
version=$(plutil -extract CFBundleShortVersionString raw $app/Contents/Info.plist)
build_number=$(plutil -extract CFBundleVersion raw $app/Contents/Info.plist)
step "Deploying Qt into Quiltbit $version ($build_number)"
# -no-strip keeps the app's own symbols, which the hang log
# (logs/ui-hangs.log) names the functions of its call stacks by.
$qt/bin/macdeployqt $app -executable=$app/Contents/MacOS/QuiltbitCore -no-strip > $build_dir/macdeployqt.log 2>&1 || true
# The core runs as a QCoreApplication, and the user interface is AppKit:
# Qt's image-format, platform, style and icon plugins are never loaded.
rm -rf $app/Contents/PlugIns/{imageformats,platforms,styles,iconengines}
# Then drop the frameworks and libraries that only those plugins needed.
# Resolves a library reference of file $1 to a path in the bundle.
resolve_dep() {
  local p
  case $2 in
    @rpath/*) p=$app/Contents/Frameworks/${2#@rpath/} ;;
    @loader_path/*) p=${1:h}/${2#@loader_path/} ;;
    @executable_path/*) p=$app/Contents/MacOS/${2#@executable_path/} ;;
    *) return 0 ;;
  esac
  print -r -- ${p:a}
}
frameworks=${app:A}/Contents/Frameworks
typeset -A keep
queue=($app/Contents/MacOS/*(.) $app/Contents/PlugIns/**/*.dylib(N.))
while (( ${#queue} )); do
  f=${queue[1]}; shift queue
  for dep in $(otool -L $f | tail -n +2 | awk '{print $1}'); do
    target=$(resolve_dep ${f:A} $dep)
    [[ $target == $frameworks/* && -e $target ]] || continue
    rel=${target#$frameworks/}
    [[ -n ${keep[${rel%%/*}]:-} ]] && continue
    keep[${rel%%/*}]=1
    queue+=($target)
  done
done
for entry in $frameworks/*(N); do
  [[ -n ${keep[${entry:t}]:-} ]] || rm -rf $entry
done
# macdeployqt leaves the linker's rpath to the Qt build in the executables.
for exe in Quiltbit QuiltbitCore; do
  for rp in $(otool -l $app/Contents/MacOS/$exe | awk '$1 == "path" && $2 ~ "^/" && $2 !~ "^/usr/lib" {print $2}'); do
    install_name_tool -delete_rpath $rp $app/Contents/MacOS/$exe
  done
done

# 3. Nothing may load from outside the bundle but the system's libraries, every
# library the bundle refers to must be in it and support the oldest macOS that
# the app does, and no file may contain a path of the Mac it was built on.
step "Checking library references"
app_min=$(plutil -extract LSMinimumSystemVersion raw $app/Contents/Info.plist)
[[ $app_min == $macos_min.0 ]] || bad_min="Info.plist asks for macOS $app_min, not $macos_min"
bad=(${bad_min:-})
while IFS= read -r -d '' f; do
  # No pipe into grep -q, which would stop strings early.
  (( $(strings -a $f | LC_ALL=C grep -c -F $HOME/) == 0 )) || bad+=("$f contains a path in $HOME")
  file -b $f | grep -q Mach-O || continue
  f_min=$(otool -l $f | awk '$1 == "minos" {print $2}' | sort -u)
  [[ $f_min == $macos_min ]] || bad+=("$f was built for macOS $f_min, not $macos_min")
  for dep in $(otool -L $f | tail -n +2 | awk '{print $1}'); do
    case $dep in
      /System/*|/usr/lib/*) ;;
      @*) [[ -e $(resolve_dep ${f:A} $dep) ]] || bad+=("$f links $dep, which is not in the bundle") ;;
      *) bad+=("$f links $dep") ;;
    esac
  done
  for rp in $(otool -l $f | awk '$1 == "path" && $2 ~ "^/" && $2 !~ "^/usr/lib" {print $2}'); do
    bad+=("$f has an rpath into $rp")
  done
done < <(find $app/Contents -type f -print0)
(( ${#bad} == 0 )) || { print -u2 -l -- $bad; die "the bundle has bad library references"; }
for f in $app/Contents/MacOS/{Quiltbit,QuiltbitCore} $app/Contents/PlugIns/tls/libqopensslbackend.dylib; do
  found=$(strings -a $f | LC_ALL=C awk '/^OpenSSL [0-9]/ {print $2}' | sort -u)
  [[ $found == $openssl_version ]] || bad+=("$f contains OpenSSL ${found:-(none)}, not $openssl_version")
done
(( ${#bad} == 0 )) || { print -u2 -l -- $bad; die "the bundle has the wrong OpenSSL"; }
for exe in Quiltbit QuiltbitCore QuiltbitBroker; do
  [[ -x $app/Contents/MacOS/$exe ]] || die "missing Contents/MacOS/$exe"
done

# 4. Sign, the installed app ad hoc. A broken seal makes the broker's
# registration fail.
step "Signing"
codesign --force --deep --sign $sign_identity $app
codesign --verify --deep --strict $app || die "signature check failed"

if [[ -n $test_slot ]]; then
  rm -rf $test_app
  mkdir -p ${test_app:h}
  mv $app $test_app
  step "Test build of Quiltbit $version ($build_number) in $test_app"
  exit 0
fi

if [[ -n $build_dmg ]]; then
  # 5. Optional Developer ID signing (there is no Apple Developer
  # account yet). Untested path; hardened runtime may need entitlements.
  if [[ -n ${QUILTBIT_DEVELOPER_ID:-} ]]; then
    step "Re-signing with Developer ID"
    codesign --force --deep --options runtime --timestamp --sign "$QUILTBIT_DEVELOPER_ID" $app
    codesign --verify --deep --strict $app || die "Developer ID signature check failed"
  else
    step "Skipping Developer ID signing and notarization (QUILTBIT_DEVELOPER_ID not set)"
  fi

  # 6. Stage disk image contents inside the build directory.
  dmg_stage=$build_dir/dmg-stage
  rm -rf $dmg_stage
  mkdir -p $dmg_stage/Licenses
  step "Staging disk image contents"
  ditto $app $dmg_stage/Quiltbit.app
  ln -s /Applications $dmg_stage/Applications
  cp $root/COPYING $dmg_stage/Licenses/COPYING
  cp $root/LICENSES/COPYING.GPLv2 $dmg_stage/Licenses/COPYING.GPLv2
  cp $root/LICENSES/COPYING.GPLv3 $dmg_stage/Licenses/COPYING.GPLv3
  cp $here/COPYING.LGPLv3 $dmg_stage/Licenses/Qt-LGPLv3.txt

  qt_parts=(${(s:.:)qt_version})
  (( ${#qt_parts} >= 2 )) || die "unexpected Qt version: $qt_version"
  qt_major_minor=${qt_parts[1]}.${qt_parts[2]}
  cat > $dmg_stage/Licenses/Qt-source-offer.txt <<EOF
Quiltbit includes the Qt $qt_version libraries as dynamic frameworks in
Quiltbit.app/Contents/Frameworks under the GNU Lesser General Public License
version 3 (see Qt-LGPLv3.txt). Users may replace these frameworks with their
own compatible builds of Qt.

The corresponding Qt $qt_version source code is available from:
  https://download.qt.io/official_releases/qt/$qt_major_minor/$qt_version/

It is also available on request from the Quiltbit maintainers via:
  https://github.com/svbmwjwj/Quiltbit/issues
for at least three years from the distribution of this release.

Quiltbit's own source code is available at:
  https://github.com/svbmwjwj/Quiltbit
EOF

  # 7. Create the disk image outside build/release (which is deleted every run).
  dmg_dir=$root/build/dmg
  mkdir -p $dmg_dir
  dmg=$dmg_dir/Quiltbit-$version-arm64.dmg
  step "Creating disk image $dmg"
  # hdiutil create is deprecated, but diskutil image create cannot build an
  # image from a folder, so it stays until diskutil can.
  hdiutil create -volname "Quiltbit $version" -srcfolder $dmg_stage -fs APFS -format UDZO -ov $dmg

  # 8. Optional Developer ID dmg signing and notarization (untested path; see
  # note on step 5 above).
  if [[ -n ${QUILTBIT_DEVELOPER_ID:-} ]]; then
    if [[ -n ${QUILTBIT_NOTARY_PROFILE:-} ]]; then
      step "Signing and notarizing $dmg"
      codesign --force --timestamp --sign "$QUILTBIT_DEVELOPER_ID" $dmg
      xcrun notarytool submit $dmg --keychain-profile "$QUILTBIT_NOTARY_PROFILE" --wait
      xcrun stapler staple $dmg
    else
      step "Skipping dmg signing and notarization (QUILTBIT_NOTARY_PROFILE not set)"
    fi
  fi

  # 9. Verify the app signature inside the finished disk image.
  step "Verifying $dmg"
  dmg_mount=$(mktemp -d "${${TMPDIR:-/tmp}%/}/quiltbit-dmg.XXXXXX")
  dmg_attached=
  cleanup_dmg_mount() {
    if [[ -n $dmg_attached ]]; then
      hdiutil detach -quiet $dmg_mount 2>/dev/null || hdiutil detach -force -quiet $dmg_mount || true
      dmg_attached=
    fi
    if [[ -n $dmg_mount && -d $dmg_mount ]]; then
      rmdir $dmg_mount 2>/dev/null || true
    fi
  }
  trap cleanup_dmg_mount EXIT
  trap 'cleanup_dmg_mount; exit 130' INT
  trap 'cleanup_dmg_mount; exit 143' TERM
  diskutil image attach --readOnly --nobrowse --mountPoint $dmg_mount $dmg > /dev/null
  dmg_attached=1
  verify_rc=0
  codesign --verify --deep --strict $dmg_mount/Quiltbit.app || verify_rc=$?
  cleanup_dmg_mount
  trap - EXIT INT TERM
  (( verify_rc == 0 )) || die "signature check failed inside $dmg"

  step "Built $dmg"
  shasum -a 256 $dmg
  exit 0
fi

# 5. Replace /Applications/Quiltbit.app.
installed=/Applications/Quiltbit.app
ui_exe=$installed/Contents/MacOS/Quiltbit
core_exe=$installed/Contents/MacOS/QuiltbitCore
# This script's own folder, apart from the app's settings and data.
backups=$HOME/.config/quiltbit/backups

# Matches a process by its full executable path, never by name, so test
# builds and other copies are left alone.
pids_of() { pgrep -f "^$1( |\$)" || true; }
wait_gone() {
  local exe=$1 seconds=$2
  while (( seconds-- > 0 )); do
    [[ -z $(pids_of $exe) ]] && return 0
    sleep 1
  done
  return 1
}

for pid in $(pids_of $ui_exe); do
  step "Quitting Quiltbit (pid $pid)"
  # Quits this process only, the way ⌘Q does; any bundle ID lookup could
  # pick another copy of the app.
  osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate" > /dev/null
done
wait_gone $ui_exe 60 || die "Quiltbit did not quit; quit it yourself and run again"
for pid in $(pids_of $core_exe); do
  step "Stopping the background core (pid $pid)"
  kill -TERM $pid
done
# The core saves resume data before it exits.
wait_gone $core_exe 180 || die "the background core is still running; quit it with Quit Quiltbit Completely and run again"

if [[ -d $installed ]]; then
  mkdir -p $backups
  chmod 700 $HOME/.config/quiltbit
  backup=$backups/app_bak_$(date +%Y%m%d-%H%M%S).zip
  step "Backing up the previous app to $backup"
  # Zipped, so Launch Services never finds a second app with this bundle ID.
  ditto -c -k --keepParent $installed $backup
  # Keep only the latest backup.
  for old in $backups/app_bak_*.zip(N); do
    [[ $old == $backup ]] || rm -f $old
  done
  rm -rf $installed
fi
step "Installing $installed"
ditto $app $installed
codesign --verify --deep --strict $installed || die "signature check failed after install"
open $installed
step "Installed Quiltbit $version ($build_number)"
