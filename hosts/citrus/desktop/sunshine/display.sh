width="${SUNSHINE_CLIENT_WIDTH:-1920}"
height="${SUNSHINE_CLIENT_HEIGHT:-1080}"

stream() {
  shojiwm-ipc citrus.stream "{\"only\": $1, \"width\": $width, \"height\": $height}" >/dev/null
}

case "${1:-}" in
  extend) stream false ;;
  only) stream true ;;
  mirror | restore) shojiwm-ipc citrus.stream >/dev/null ;;
  *)
    echo "usage: sunshine-display extend|only|mirror|restore" >&2
    exit 2
    ;;
esac
