#!/bin/bash
# public/office/samut_word and samut_slides, from the projects named in README.md
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out="$here/../../public/office"; work=$(mkdir -p "$1" && cd "$1" && pwd); cd "$work"
rustup target add wasm32-unknown-unknown
cargo install wasm-bindgen-cli --version 0.2.129 --root "$work/tools"
npm install --no-save --prefix "$work/tools" binaryen@134
export CARGO_TARGET_DIR="$work/target" CARGO_PROFILE_RELEASE_OPT_LEVEL=s CARGO_PROFILE_RELEASE_LTO=fat CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=abort CARGO_PROFILE_RELEASE_STRIP=debuginfo RUSTFLAGS='--cfg getrandom_backend="wasm_js"'
one() { # name, repository, commit
  git clone --filter=blob:none "$2" "$1"; git -C "$1" checkout -q "$3"; git -C "$1" apply "$here/$1.patch"
  (cd "$1" && cargo build --release --lib -p "samut-$1" --target wasm32-unknown-unknown)
  tools/bin/wasm-bindgen --remove-name-section --remove-producers-section --target web --out-dir "js-$1" "target/wasm32-unknown-unknown/release/samut_${1}.wasm"
  tools/node_modules/.bin/wasm-opt -O1 --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext --enable-mutable-globals --enable-reference-types --enable-multivalue --enable-simd "js-$1/samut_${1}_bg.wasm" -o "$out/samut_${1}.wasm"
  cp "js-$1/samut_${1}.js" "$out/"
}
one word https://github.com/storytold/wordcraft fe0abc2444c1a852357e7601a5fd8035bdce8dd1
one slides https://github.com/storytold/deckcraft 5cd454d0aa28015be27d60e14a7d46a175baa430
