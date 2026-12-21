#!/bin/zsh
# Downloads, checks and builds the libraries Quiltbit is built on, from their
# official source releases: Boost, OpenSSL, libtorrent and the parts of Qt it
# uses. build-release.sh uses the result, on a developer's Mac and on GitHub.
#
# Usage:
#   build-deps.sh          Build what is missing or out of date in
#                          <main checkout>/.deps/quiltbit.
#
# Homebrew's libraries are not used: they only support the macOS version they
# were installed on. No library may contain a path of the Mac it was built on,
# which would end up in the released app.
#
# Needs Xcode, CMake and Ninja.
set -euo pipefail

here=${0:A:h}
root=${here:h:h}
main_checkout=$(git -C $root rev-parse --path-format=absolute --git-common-dir)/..
out=${main_checkout:A}/.deps/quiltbit
source $here/deps-versions.sh

die() { print -u2 "error: $*"; exit 1; }
step() { print "==> $*"; }

# The dependencies only depend on these two scripts.
stamp=$(cat $here/deps-versions.sh ${0:A} | shasum -a 256 | awk '{print $1}')
if [[ -f $out/stamp && $(<$out/stamp) == $stamp ]]; then
  step "The dependencies in $out are up to date"
  exit 0
fi

downloads=$out/downloads
work=$out/work
prefix=$out/prefix
rm -rf $work $prefix $out/boost $out/qt $out/stamp
mkdir -p $downloads $work $prefix
jobs=$(sysctl -n hw.ncpu)
export MACOSX_DEPLOYMENT_TARGET=$macos_min

fetch() {
  local url=$1 sha=$2 file=$downloads/${1:t}
  if [[ ! -f $file ]]; then
    step "Downloading ${file:t}"
    curl -fsSL --retry 3 --proto '=https' --proto-redir '=https' -o $file.part $url
    mv $file.part $file
  fi
  print "$sha  $file" | shasum -a 256 -c --status || { rm -f $file; die "wrong checksum: ${file:t}"; }
  tar xf $file -C $work
}
fetch $boost_url $boost_sha256
fetch $openssl_url $openssl_sha256
fetch $libtorrent_url $libtorrent_sha256
fetch $qtbase_url $qtbase_sha256
fetch $qttools_url $qttools_sha256

# Homebrew's packages must not be picked up, by pkg-config either.
export PKG_CONFIG_LIBDIR=$work/no-packages
cmake_args=(
  -G Ninja
  -DCMAKE_OSX_ARCHITECTURES=arm64
  -DCMAKE_OSX_DEPLOYMENT_TARGET=$macos_min
  "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"
  "-DCMAKE_C_FLAGS=-ffile-prefix-map=$out/="
  "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$out/="
)

# "set -e" does not apply left of "||", hence the "&&" in these groups.
step "Preparing Boost $boost_version (headers only)"
(
  cd $work/boost_*(/) &&
  ./bootstrap.sh &&
  ./b2 stage --stagedir=./ --with-headers
) > $work/boost.log 2>&1 || { tail -40 $work/boost.log; die "Boost failed"; }
mkdir -p $out/boost/lib
mv $work/boost_*/boost $out/boost/boost
mv $work/boost_*/lib/cmake $out/boost/lib/cmake

# OpenSSL compiles its installation folders and compiler flags into the
# library. /etc/ssl is the system's, and only an administrator can write to it.
step "Building OpenSSL $openssl_version"
(
  cd $work/openssl-$openssl_version &&
  ./Configure darwin64-arm64-cc no-shared no-tests no-docs \
    --prefix=/etc/ssl --openssldir=/etc/ssl --libdir=lib &&
  make -j$jobs &&
  make install_dev DESTDIR=$work/openssl-stage
) > $work/openssl.log 2>&1 || { tail -40 $work/openssl.log; die "OpenSSL failed"; }
ditto $work/openssl-stage/etc/ssl/include $prefix/include
mkdir -p $prefix/lib
cp $work/openssl-stage/etc/ssl/lib/lib{crypto,ssl}.a $prefix/lib

openssl_args=(
  -DOPENSSL_USE_STATIC_LIBS=ON
  -DOPENSSL_INCLUDE_DIR=$prefix/include
  -DOPENSSL_CRYPTO_LIBRARY=$prefix/lib/libcrypto.a
  -DOPENSSL_SSL_LIBRARY=$prefix/lib/libssl.a
)

# RelWithDebInfo without the debug information.
step "Building libtorrent $libtorrent_version"
(
  cmake -S $work/libtorrent-rasterbar-$libtorrent_version -B $work/libtorrent-build $cmake_args $openssl_args \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo "-DCMAKE_CXX_FLAGS_RELWITHDEBINFO=-O2 -DNDEBUG" \
    -DCMAKE_CXX_STANDARD=20 -DBUILD_SHARED_LIBS=OFF -Ddeprecated-functions=OFF \
    -DBOOST_ROOT=$out/boost/lib/cmake -DCMAKE_INSTALL_PREFIX=$prefix &&
  cmake --build $work/libtorrent-build &&
  cmake --install $work/libtorrent-build
) > $work/libtorrent.log 2>&1 || { tail -40 $work/libtorrent.log; die "libtorrent failed"; }

# Only the modules Quiltbit links, with Qt's own copies of third-party code.
# Qt compiles its prefix into QtCore, so it gets a neutral one and is moved.
step "Building Qt $qt_version"
qt_prefix=/usr/local/Qt-$qt_version
qt_args=(-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$qt_prefix
  -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF)
(
  cmake -S $work/qtbase-everywhere-src-$qt_version -B $work/qtbase-build $cmake_args $openssl_args $qt_args \
    -DBUILD_SHARED_LIBS=ON -DFEATURE_framework=ON -DFEATURE_pkg_config=OFF \
    -DFEATURE_gui=OFF -DFEATURE_widgets=OFF -DFEATURE_dbus=OFF -DFEATURE_testlib=OFF -DFEATURE_concurrent=OFF \
    -DFEATURE_icu=OFF -DFEATURE_glib=OFF -DFEATURE_zstd=OFF -DFEATURE_brotli=OFF \
    -DFEATURE_system_pcre2=OFF -DFEATURE_system_doubleconversion=OFF -DFEATURE_system_libb2=OFF \
    -DFEATURE_system_sqlite=OFF -DFEATURE_sql_odbc=OFF -DFEATURE_sql_psql=OFF -DFEATURE_sql_mysql=OFF \
    -DINPUT_openssl=linked &&
  cmake --build $work/qtbase-build &&
  DESTDIR=$work/qt-stage cmake --install $work/qtbase-build &&
  mv $work/qt-stage$qt_prefix $out/qt &&
  # lrelease, for the translations.
  cmake -S $work/qttools-everywhere-src-$qt_version -B $work/qttools-build $cmake_args $qt_args \
    -DCMAKE_PREFIX_PATH=$out/qt -DFEATURE_clang=OFF -DFEATURE_assistant=OFF -DFEATURE_designer=OFF \
    -DFEATURE_qdoc=OFF -DFEATURE_qtdiag=OFF -DFEATURE_qtplugininfo=OFF &&
  cmake --build $work/qttools-build &&
  DESTDIR=$work/qttools-stage cmake --install $work/qttools-build &&
  ditto $work/qttools-stage$qt_prefix $out/qt
) > $work/qt.log 2>&1 || { tail -60 $work/qt.log; die "Qt failed"; }

step "Checking the libraries"
bad=()
for f in $prefix/lib/*.a $out/qt/lib/*.framework/Versions/A/Qt*(.) $out/qt/plugins/**/*.dylib(.); do
  for v in $(otool -l $f | awk '$1 == "minos" {print $2}' | sort -u); do
    [[ $v == $macos_min ]] || bad+=("$f was built for macOS $v")
  done
  # No pipe into grep -q, which would stop strings early.
  (( $(strings -a $f | LC_ALL=C grep -c -F $HOME/) == 0 )) || bad+=("$f contains a path in $HOME")
done
found=$(strings -a $out/qt/plugins/tls/libqopensslbackend.dylib | LC_ALL=C awk '/^OpenSSL [0-9]/ {print $2}' | sort -u)
[[ $found == $openssl_version ]] || bad+=("Qt contains OpenSSL ${found:-(none)}, not $openssl_version")
(( ${#bad} == 0 )) || { print -u2 -l -- $bad; die "the dependencies cannot be released"; }

rm -rf $work
print $stamp > $out/stamp
step "Built the dependencies in $out"
