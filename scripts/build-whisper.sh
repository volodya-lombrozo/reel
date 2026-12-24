#!/bin/bash
set -euo pipefail
version=1.9.6
digest=7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445
arch=$1
case "$arch" in
  arm64) metal=ON ;;
  x86_64) metal=OFF ;;
  *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac
mkdir -p .build/native
cd .build/native
archive="whisper-$version.tar.gz"
source_dir="whisper.cpp-$version"
build="$arch/build-$version"
if [[ ! -f "$archive" ]]; then
  curl -fL --retry 3 "https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v$version.tar.gz" -o "$archive.part"
  echo "$digest  $archive.part" | shasum -a 256 -c -
  mv "$archive.part" "$archive"
fi
echo "$digest  $archive" | shasum -a 256 -c -
if [[ ! -d "$source_dir" ]]; then
  tar -xzf "$archive"
fi
cmake -S "$source_dir" -B "$build" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=OFF \
  -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_METAL="$metal" -DGGML_METAL_EMBED_LIBRARY="$metal"
cmake --build "$build" --target whisper --parallel 4
mkdir -p include
cp "$source_dir"/ggml/include/*.h "$source_dir/include/whisper.h" include/
# Combine whisper and its statically built ggml backends for Swift's linker.
shopt -s nullglob
xcrun libtool -static -o "$arch/libreel-whisper.a" "$build/src/libwhisper.a" \
  "$build"/ggml/src/libggml*.a "$build"/ggml/src/*/libggml*.a
