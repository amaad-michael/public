#!/usr/bin/env bash
set -euo pipefail

ARCHIVE_DIR="${ARCHIVE_DIR:-$HOME/model-archive}"
MODEL_FILTER="${MODEL_FILTER:-}"
STAGE_DIR="$ARCHIVE_DIR/.staging"
FAILURES=0
STAMP="$(date +%Y%m%d-%H%M%S)"

MANIFEST=(
  "qwen2.5-coder-14b|Qwen/Qwen2.5-Coder-14B-Instruct-GGUF|d0a692ef765eefbf2fabb130b3cb2e8917e3d225|qwen2.5-coder-14b-instruct-q4_k_m.gguf|c1e659736d89ac1065fb495330fb824d94001974a4bfa78e7270e43476a8d940"
  "qwen2.5-coder-7b|Qwen/Qwen2.5-Coder-7B-Instruct-GGUF|13fb94bfda8c8cf22497dc57b78f391a9acb426a|qwen2.5-coder-7b-instruct-q4_k_m.gguf|509287f78cb4d4cf6b3843734733b914b2c158e43e22a7f4bf5e963800894d3c"
  "deepseek-r1-distill-14b|unsloth/DeepSeek-R1-Distill-Qwen-14B-GGUF|7b05b58b41f623e66fc74cd27b35475267b2f3e3|DeepSeek-R1-Distill-Qwen-14B-Q4_K_M.gguf|67a7933cf2ad596a393c8e13b30bc4da2d50b283e250b78554aed18817eca31c"
  "llama-3.1-8b|bartowski/Meta-Llama-3.1-8B-Instruct-GGUF|bf5b95e96dac0462e2a09145ec66cae9a3f12067|Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf|7b064f5842bf9532c91456deda288a1b672397a54fa729aa665952863033557c"
  "llama-3.2-3b|bartowski/Llama-3.2-3B-Instruct-GGUF|5ab33fa94d1d04e903623ae72c95d1696f09f9e8|Llama-3.2-3B-Instruct-Q4_K_M.gguf|6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff"
  "phi-4-mini|bartowski/microsoft_Phi-4-mini-instruct-GGUF|7ff82c2aaa4dde30121698a973765f39be5288c0|microsoft_Phi-4-mini-instruct-Q4_K_M.gguf|01999f17c39cc3074afae5e9c539bc82d45f2dd7faa3917c66cbef76fce8c0c2"
  "nomic-embed-text|nomic-ai/nomic-embed-text-v1.5-GGUF|0188c9bf409793f810680a5a431e7b899c46104c|nomic-embed-text-v1.5.Q4_K_M.gguf|d4e388894e09cf3816e8b0896d81d265b55e7a9fff9ab03fe8bf4ef5e11295ac"
  "granite-4.2-3b|ibm-granite/granite-4.2-3b-GGUF|c40945d71cd90f249a56985e8155551a9188dc30|granite-4.2-3b-Q4_K_M.gguf|e0406663965846ae22a403456eb826ccce5f450840491f71952f18a7cb78e7d5"
  "llava-v1.6-13b|cjpais/llava-v1.6-vicuna-13b-gguf|36d730eea0985f42371487c19821b8c251012467|llava-v1.6-vicuna-13b.Q4_K_M.gguf|3dc41611247c80cbe52172da8d82bf14cb3e762ad7b5617af3ecebc040fc7f05"
  "llava-v1.6-13b|cjpais/llava-v1.6-vicuna-13b-gguf|36d730eea0985f42371487c19821b8c251012467|mmproj-model-f16.gguf|9860fbc162d6df40d12f32211aed11ab4826e16e473e6fff595496b9943872e2"
  "qwen4-35b-a3b|unsloth/Qwen4-35B-A3B-GGUF|3260a77d6f04ad2a5b227b1915b6a1d148140fad|UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf|d37d19099ff3c2eebc58c0bea9e0919fb4a1a4697d61e6081660762489b5f433"
  "qwen4-35b-a3b|unsloth/Qwen4-35B-A3B-GGUF|3260a77d6f04ad2a5b227b1915b6a1d148140fad|UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf|419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4"
  "qwen4-35b-a3b|unsloth/Qwen4-35B-A3B-GGUF|3260a77d6f04ad2a5b227b1915b6a1d148140fad|mmproj-F16.gguf|3805de49141d2695d7d399ec67766b9f9d9b5f7b00050c1f3e78b3793be77ac6"
  "muse-glimmer-1.5-30b|meta-models/Muse-Glimmer-1.5-30B-GGUF|916bf4e6737f6e99751310a7d4c569f21da516aa|Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf|ded20b3bb3e98b9872a53e6e4c59b4b2e4c77d793c9559ac5c534d415addeb91"
  "muse-glimmer-1.5-30b|meta-models/Muse-Glimmer-1.5-30B-GGUF|916bf4e6737f6e99751310a7d4c569f21da516aa|mmproj-Muse-Glimmer-1.5-30B-INT4.gguf|7b7ccaf0d05732d42c6c41add16616086cffdf426c7c55b9460db82429da2827"
  "muse-glimmer-1.5-30b|meta-models/Muse-Glimmer-1.5-30B-GGUF|916bf4e6737f6e99751310a7d4c569f21da516aa|dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf|f60ab6dee1087d830cea161e8b9aa0190fe4e1dd857a78caa892aa2664f461d2"
)

hash_of() {
  sha256sum "$1" | awk '{print $1}'
}

scan_ok() {
  gguf-radar scan "$1" >/dev/null 2>&1
}

fail() {
  echo "FAIL: $1" >&2
  FAILURES=$((FAILURES + 1))
}

for tool in hf sha256sum gguf-radar; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing required tool: $tool" >&2
    echo "Nothing was downloaded. Install the tools first (see the guide)." >&2
    exit 2
  fi
done

mkdir -p "$ARCHIVE_DIR" "$STAGE_DIR"

for entry in "${MANIFEST[@]}"; do
  IFS='|' read -r subdir repo revision relpath expected <<< "$entry"
  if [ -n "$MODEL_FILTER" ]; then
    case "$subdir" in
      *"$MODEL_FILTER"*) ;;
      *) continue ;;
    esac
  fi
  dest_dir="$ARCHIVE_DIR/$subdir"
  dest="$dest_dir/$(basename "$relpath")"
  mkdir -p "$dest_dir"

  if [ -f "$dest" ]; then
    actual="$(hash_of "$dest")"
    if [ "$actual" = "$expected" ]; then
      if scan_ok "$dest"; then
        echo "OK (already archived, hash and scan pass): $subdir/$(basename "$relpath")"
        continue
      fi
      mv "$dest" "$dest.quarantine-$STAMP"
      fail "$subdir/$(basename "$relpath"): archived copy failed the safety scan; quarantined, not re-downloaded"
      continue
    fi
    mv "$dest" "$dest.bad-$STAMP"
    echo "Archived copy failed its hash check; moved aside as $(basename "$dest").bad-$STAMP and re-downloading: $subdir/$(basename "$relpath")"
  fi

  stage_sub="$STAGE_DIR/$subdir"
  rm -rf "$stage_sub"
  mkdir -p "$stage_sub"
  if ! hf download "$repo" "$relpath" --revision "$revision" --local-dir "$stage_sub" >/dev/null; then
    fail "$subdir/$(basename "$relpath"): download failed"
    rm -rf "$stage_sub"
    continue
  fi
  staged="$stage_sub/$relpath"
  if [ ! -f "$staged" ]; then
    fail "$subdir/$(basename "$relpath"): downloaded file not found where expected"
    rm -rf "$stage_sub"
    continue
  fi
  actual="$(hash_of "$staged")"
  if [ "$actual" != "$expected" ]; then
    fail "$subdir/$(basename "$relpath"): SHA-256 mismatch after download (expected $expected, got $actual); staged copy deleted, nothing archived"
    rm -rf "$stage_sub"
    continue
  fi
  if ! scan_ok "$staged"; then
    fail "$subdir/$(basename "$relpath"): failed the gguf-radar safety scan; staged copy deleted, nothing archived"
    rm -rf "$stage_sub"
    continue
  fi
  mv "$staged" "$dest"
  rm -rf "$stage_sub"
  echo "OK (downloaded, hash and scan pass): $subdir/$(basename "$relpath")"
done

rmdir "$STAGE_DIR" 2>/dev/null || true

sums_tmp="$ARCHIVE_DIR/.SHA256SUMS.tmp"
: > "$sums_tmp"
for entry in "${MANIFEST[@]}"; do
  IFS='|' read -r subdir _repo _revision relpath expected <<< "$entry"
  dest="$ARCHIVE_DIR/$subdir/$(basename "$relpath")"
  if [ -f "$dest" ] && [ "$(hash_of "$dest")" = "$expected" ]; then
    echo "$expected  $subdir/$(basename "$relpath")" >> "$sums_tmp"
  fi
done
mv "$sums_tmp" "$ARCHIVE_DIR/SHA256SUMS"

if [ "$FAILURES" -gt 0 ]; then
  echo "Finished with $FAILURES failure(s). The archive holds only verified files; see FAIL lines above." >&2
  exit 1
fi
echo "Finished: every requested model is archived and verified. Hashes are in $ARCHIVE_DIR/SHA256SUMS"
