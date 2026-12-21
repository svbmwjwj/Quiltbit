# Building Quiltbit

Needs a Mac with Apple silicon.

## Dependencies

Install Xcode, and CMake and Ninja from Homebrew:

```sh
brew install cmake ninja
```

Build the libraries once. The script downloads the official source releases of Boost, OpenSSL, libtorrent and Qt, checks them against the checksums in `dist/mac/deps-versions.sh`, and builds them in `.deps/quiltbit` at the repository root; it does nothing if they are up to date:

```sh
dist/mac/build-deps.sh
```

## Build and install

Run `dist/mac/build-release.sh` to configure a Release `arm64` build targeting macOS 14.4, bundle Qt with `macdeployqt`, ad-hoc sign the bundle, and replace `/Applications/Quiltbit.app`:

```sh
dist/mac/build-release.sh
```

Other options:

- `dist/mac/build-release.sh --test [1-9]` builds a test copy under `build/test-<slot>` without installing; run it with `--profile=<folder>` so it does not touch your installed settings and data.
- `dist/mac/build-release.sh --dmg` builds the app and writes a disk image to `build/dmg/`.

## Build without bundling

For a plain developer configure without bundling or installing:

```sh
cmake -S . -B build/native -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.4 \
  -DCMAKE_PREFIX_PATH="$PWD/.deps/quiltbit/prefix;$PWD/.deps/quiltbit/qt" \
  -DBOOST_ROOT="$PWD/.deps/quiltbit/boost/lib/cmake" \
  -DOPENSSL_USE_STATIC_LIBS=ON \
  -DOPENSSL_INCLUDE_DIR="$PWD/.deps/quiltbit/prefix/include" \
  -DOPENSSL_CRYPTO_LIBRARY="$PWD/.deps/quiltbit/prefix/lib/libcrypto.a" \
  -DOPENSSL_SSL_LIBRARY="$PWD/.deps/quiltbit/prefix/lib/libssl.a" \
  -DGUI=OFF \
  -DMACOS_NATIVE_UI=ON
cmake --build build/native
```

## Versions

The version and the build number are set in `src/app/CMakeLists.txt`.

- Release: `0.1.0`. The last number goes up for fixes, the middle one for new features.
- Beta: `0.2.0-beta.1`, a test version of the release it names. GitHub shows it as a pre-release.
- Development: `0.2.0-dev`, the code after a release. It is never published.
- Build number: goes up by one with every beta and release, and never starts over. The app writes it to its log but does not show it.

Trackers and peers do not see this version: they see the version of the qBittorrent core.

## Releases

Releases are built on GitHub's Macs, not on a developer's: the [Release workflow](../.github/workflows/release.yml) runs the same two scripts and puts the disk image in a draft release. Each disk image has a signed attestation of the commit and workflow it was built from; check yours with the [GitHub CLI](https://cli.github.com):

```sh
gh attestation verify Quiltbit-*.dmg --repo svbmwjwj/Quiltbit
```
