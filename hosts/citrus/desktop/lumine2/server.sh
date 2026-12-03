state=${LUMINE2_HOME:-$HOME/.local/share/lumine2}
repo=${LUMINE2_MODEL_REPO:-LumineResearch/Lumine2-EN}
model=${LUMINE2_MODEL:-$state/models/${repo##*/}}

if [[ ! -f "$model/config.json" ]]; then
    hf download "$repo" --local-dir "$model"
fi

mkdir -p "$state/server"
rsync -rltp --delete --chmod=u+w \
    --exclude=/.venv --exclude=/.install-cache --exclude='*.egg-info' --exclude=__pycache__ \
    "$LUMINE2_SERVER_SRC/" "$state/server/"
cd "$state/server" || exit

stamp=.install-cache/installed-from
if [[ "$(cat "$stamp" 2>/dev/null)" != "$LUMINE2_SERVER_SRC $model" ]]; then
    MAX_JOBS=${MAX_JOBS:-2} TORCH_CUDA_ARCH_LIST=12.0 FLASH_ATTN_CUDA_ARCHS=120 \
        bash install.sh --model-path "$model"
    printf '%s %s\n' "$LUMINE2_SERVER_SRC" "$model" >"$stamp"
fi

export MODEL_PATH=$model
export SERVER_HOST=127.0.0.1
export PORT=${LUMINE2_PORT}
export MAX_LEN=${MAX_LEN:-32768}
systemctl stop gpu-workloads.target
trap 'gamemoded -s | grep -q " active" || systemctl start --no-block gpu-workloads.target' EXIT
cache=$PWD/.install-cache
export XDG_CACHE_HOME=$cache/xdg HF_HOME=$cache/huggingface TORCH_EXTENSIONS_DIR=$cache/torch-extensions
export TRITON_CACHE_DIR=$cache/triton CUDA_CACHE_PATH=$cache/cuda TMPDIR=$cache/tmp
mkdir -p "$TMPDIR"
export PATH=$CUDA_HOME/bin:$PATH
export PYTHONPATH=$PWD:$LUMINE2_ENGINE_SRC
.venv/bin/python -m lumine2_tier --host "$SERVER_HOST" --port "$PORT" --idle-reset-secs 3600 "$@"
