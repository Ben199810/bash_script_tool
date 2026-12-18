# 功能：統計 Redis Cluster 各節點的已連線客戶端、maxclients 使用率及拒絕連線數。
# 用途：檢查 Master、Replica 與全叢集的連線容量，協助排查連線耗盡或拒絕連線。

read -r -s -p "Redis Password: " REDISCLI_AUTH && echo && export REDISCLI_AUTH
read -r -p "Redis seed host [127.0.0.1]: " SEED_HOST
SEED_HOST="${SEED_HOST:-127.0.0.1}"
read -r -p "Redis seed port [6379]: " SEED_PORT
SEED_PORT="${SEED_PORT:-6379}"

redis-cli -h "$SEED_HOST" -p "$SEED_PORT" CLUSTER NODES \
  | awk '{split($2, a, "@"); print a[1], $3}' \
  | while read -r addr role; do
      host="${addr%:*}"
      port="${addr##*:}"

      cnt=$(redis-cli -h "$host" -p "$port" INFO clients \
        | awk -F: '/^connected_clients:/ {gsub("\r","",$2); print $2}')

      maxc=$(redis-cli -h "$host" -p "$port" CONFIG GET maxclients \
        | awk 'NR==2 {gsub("\r",""); print $0}')

      rej=$(redis-cli -h "$host" -p "$port" INFO stats \
        | awk -F: '/^rejected_connections:/ {gsub("\r","",$2); print $2}')

      kind="other"
      if [[ "$role" == *master* ]]; then
        kind="master"
      elif [[ "$role" == *slave* || "$role" == *replica* ]]; then
        kind="replica"
      fi

      printf "%s\t%s\t%s\t%s\t%s\t%s\n" \
        "$kind" "$host:$port" "$role" "${cnt:-ERR}" "${maxc:-ERR}" "${rej:-ERR}"
    done \
  | awk -F'\t' '
      BEGIN {
        printf "%-22s %-14s %-8s %10s %10s %8s %10s\n",
          "NODE", "ROLE", "KIND", "CONNECTED", "MAX", "UTIL%", "REJECTED"
        print "--------------------------------------------------------------------------------"
      }
      {
        kind=$1; node=$2; role=$3; cnt=$4; maxc=$5; rej=$6
        if (cnt ~ /^[0-9]+$/ && maxc ~ /^[0-9]+$/ && maxc > 0) {
          util = (cnt / maxc) * 100
          printf "%-22s %-14s %-8s %10d %10d %7.2f%% %10s\n",
            node, role, kind, cnt, maxc, util, rej

          total_cnt += cnt
          total_max += maxc
          if (kind == "master") {
            m_cnt += cnt; m_max += maxc
          } else if (kind == "replica") {
            r_cnt += cnt; r_max += maxc
          }
          if (rej ~ /^[0-9]+$/) total_rej += rej
        } else {
          printf "%-22s %-14s %-8s %10s %10s %8s %10s\n",
            node, role, kind, cnt, maxc, "ERR", rej
          err_cnt++
        }
      }
      END {
        print "--------------------------------------------------------------------------------"
        m_util = (m_max > 0) ? (m_cnt / m_max) * 100 : 0
        r_util = (r_max > 0) ? (r_cnt / r_max) * 100 : 0
        t_util = (total_max > 0) ? (total_cnt / total_max) * 100 : 0

        printf "Master 合計:   %d / %d (%.2f%%)\n", m_cnt, m_max, m_util
        printf "Replica 合計:  %d / %d (%.2f%%)\n", r_cnt, r_max, r_util
        printf "全叢集總數:    %d / %d (%.2f%%) | 累計拒絕: %d\n",
          total_cnt, total_max, t_util, total_rej
        if (err_cnt > 0) printf "查詢失敗節點:  %d\n", err_cnt
      }'