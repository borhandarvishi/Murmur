#!/bin/bash
# Fetches the speech engine and its models, and builds the engine. Safe to run again.
# Uses cargo from PATH if there is one; otherwise puts Rust in .toolchain/, inside this folder only.
set -euo pipefail
cd "$(dirname "$0")/.."

COMMIT=8bdecc4d2bdd3eb53f3c7961372f8b102ea86dd0
RUST=1.101.0 RUST_DATE=2026-12-24 RUST_TARGET=aarch64-apple-darwin
ENGINE=Vendor/tinyasr
MODELS="fa.tzf en-ru-uk.tzf silero_vad.onnx tinypar.tpar tinylid.bin"

[ "$(uname -sm)" = "Darwin arm64" ] || { echo "Murmur needs a Mac with Apple silicon." >&2; exit 1; }
xcode-select -p >/dev/null 2>&1 || { echo "Install the command line tools first: xcode-select --install" >&2; exit 1; }

fetch() {  # url file: resumes where a dropped connection stopped
  for _ in $(seq 40); do
    curl -sSfL --connect-timeout 20 --speed-limit 1000 --speed-time 30 -C - -o "$2" "$1" && return
    sleep 1
  done
  echo "Could not download $1" >&2; return 1
}

echo "== Engine source"
if [ ! -d $ENGINE/.git ]; then
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/dkaraush/tinyasr.git $ENGINE
fi
git -C $ENGINE sparse-checkout set --no-cone /Cargo.toml /src/ /include/ /README.md /LICENSE /LICENSE-EXCEPTION.md
if [ "$(git -C $ENGINE rev-parse HEAD)" != $COMMIT ]; then
  git -C $ENGINE fetch -q --depth 1 --filter=blob:none origin $COMMIT
  git -C $ENGINE checkout -q $COMMIT
fi

echo "== Models"
mkdir -p Models
get_model() {  # checked against the hash git has for the file in the pinned commit
  [ -f "Models/$1" ] && return
  local archive=Models/$1.gz want
  want=$(git -C $ENGINE rev-parse "HEAD:models/$1.gz")
  if [ ! -f "$archive" ] || [ "$(git hash-object "$archive")" != "$want" ]; then
    fetch "https://raw.githubusercontent.com/dkaraush/tinyasr/$COMMIT/models/$1.gz" "$archive"
  fi
  [ "$(git hash-object "$archive")" = "$want" ] || { rm "$archive"; echo "$1: wrong checksum, run again" >&2; return 1; }
  gunzip -c "$archive" > "Models/$1.part"
  mv "Models/$1.part" "Models/$1"
  rm "$archive"
  echo "   $1"
}
pids=()
for file in $MODELS; do get_model "$file" & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid"; done

echo "== Engine"
if [ ! -f $ENGINE/target/release/libtinyasr.a ]; then
  if [ -x .toolchain/bin/cargo ]; then
    export PATH="$PWD/.toolchain/bin:$PATH"
  elif ! command -v cargo >/dev/null; then
    get_rust() {
      local file=$1-$RUST-$RUST_TARGET.tar.xz url=https://static.rust-lang.org/dist/$RUST_DATE
      [ -f ".toolchain/dl/$file.sha256" ] || fetch "$url/$file.sha256" ".toolchain/dl/$file.sha256"
      (cd .toolchain/dl && shasum -a 256 -c "$file.sha256" >/dev/null 2>&1) || fetch "$url/$file" ".toolchain/dl/$file"
      (cd .toolchain/dl && shasum -a 256 -c "$file.sha256" && tar xf "$file")
    }
    mkdir -p .toolchain/dl
    pids=()
    for part in rustc cargo rust-std; do get_rust $part & pids+=($!); done
    for pid in "${pids[@]}"; do wait "$pid"; done
    for part in rustc cargo rust-std; do
      sh .toolchain/dl/$part-$RUST-$RUST_TARGET/install.sh --prefix="$PWD/.toolchain" --disable-ldconfig >/dev/null
    done
    rm -r .toolchain/dl
    export PATH="$PWD/.toolchain/bin:$PATH"
  fi
  (cd $ENGINE && MACOSX_DEPLOYMENT_TARGET=15.0 cargo rustc --release --features c-api --crate-type staticlib)
fi
echo "Ready. Next: Scripts/build.sh"
