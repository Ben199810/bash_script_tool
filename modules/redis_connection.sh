# 收集 Redis 連線資訊，並設定 redis-cli 使用的認證環境變數。
# 傳入 required 時要求輸入非空密碼，預設允許空白密碼。
redis_prompt_connection() {
  local password=""

  read -r -p "Redis IP [127.0.0.1]: " REDIS_HOST
  REDIS_HOST="${REDIS_HOST:-127.0.0.1}"

  read -r -p "Redis Port [6379]: " REDIS_PORT
  REDIS_PORT="${REDIS_PORT:-6379}"

  read -r -s -p "Redis Password (留空表示免密碼): " password
  printf '\n'

  if [[ -n "$password" ]]; then
    export REDISCLI_AUTH="$password"
  else
    unset REDISCLI_AUTH
  fi

  if [[ "${1:-optional}" == "required" && -z "$password" ]]; then
    echo "Redis password cannot be empty." >&2
    return 1
  fi
}
