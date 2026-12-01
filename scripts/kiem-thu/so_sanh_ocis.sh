#!/bin/bash
# So sánh có số liệu: Nextcloud 34 (đang chạy) và ownCloud Infinite Scale (oCIS, dựng TẠM) trên CÙNG vps-app.
# Cả hai được gọi trực tiếp qua WebDAV trên máy (bỏ qua nginx/Cloudflare để chỉ đo phần mềm), cùng bộ dữ liệu,
# (oCIS bắt buộc HTTPS nội bộ, Nextcloud là HTTP nội bộ -> oCIS chịu thêm chi phí TLS),
# cùng công cụ curl, 3 lượt xen kẽ, lấy trung vị. Xong thì XÓA sạch oCIS và tài khoản đo thử.
# Chạy bằng root trên vps-app:  sudo bash so_sanh_ocis.sh      Kết quả: /srv/so-sanh/ketqua.json + log.txt
set -uo pipefail
W=/srv/so-sanh
rm -rf "$W"; mkdir -p "$W/du-lieu/nho"; cd "$W"
exec > >(tee -a "$W/log.txt") 2>&1
IMG=owncloud/ocis:latest
LUOT=3
NC=http://127.0.0.1:8080/remote.php/dav/files/bench-tam
OC=https://localhost:9200/remote.php/dav/files/admin
echo "== $(date '+%F %T') bat dau | $(nproc) vCPU, $(free -m | awk '/Mem/{print $2}') MB RAM"

# ---- dữ liệu thử: 100 tệp 100 KB + 1 tệp 200 MiB (ngẫu nhiên, không nén được)
for i in $(seq -w 1 100); do head -c 102400 /dev/urandom > "$W/du-lieu/nho/t$i.bin"; done
head -c 209715200 /dev/urandom > "$W/du-lieu/lon.bin"

# ---- tài khoản đo thử TẠM trên Nextcloud (mật khẩu ngẫu nhiên, không in ra)
PW_NC=$(openssl rand -hex 16)
docker exec -e OC_PASS="$PW_NC" -u www-data nextcloud php occ user:add --password-from-env --display-name "Do thu tam" bench-tam >/dev/null

# ---- dựng TẠM oCIS (chỉ nghe 127.0.0.1, giới hạn 1 GB RAM)
PW_OC=$(openssl rand -hex 16)
docker pull -q "$IMG" >/dev/null
docker volume create ocis-thu-cfg >/dev/null; docker volume create ocis-thu-data >/dev/null
docker run --rm -v ocis-thu-cfg:/etc/ocis "$IMG" init --insecure yes --admin-password "$PW_OC" >/dev/null 2>&1
T0=$(date +%s.%N)
docker run -d --name ocis-thu --memory 1g -p 127.0.0.1:9200:9200 \
  -v ocis-thu-cfg:/etc/ocis -v ocis-thu-data:/var/lib/ocis \
  -e OCIS_INSECURE=true -e OCIS_URL=https://localhost:9200 \
  -e PROXY_ENABLE_BASIC_AUTH=true -e OCIS_ADD_RUN_SERVICES=auth-basic -e OCIS_LOG_LEVEL=error "$IMG" >/dev/null
for _ in $(seq 1 240); do
  [ "$(curl -ks -o /dev/null -w '%{http_code}' -u "admin:$PW_OC" -X PROPFIND -H 'Depth: 0' "$OC/")" = "207" ] && break
  sleep 0.5
done
KHOI_DONG_OC=$(echo "$(date +%s.%N) - $T0" | bc)
echo "oCIS san sang sau ${KHOI_DONG_OC}s | $(docker exec ocis-thu ocis version 2>/dev/null | grep -m1 -i version | tr -s ' ')"

# ---- lấy mẫu RAM mỗi 2 giây trong suốt bài đo
( while :; do docker stats --no-stream --format '{{.Name}} {{.MemUsage}}' nextcloud redis ocis-thu 2>/dev/null \
    | awk -v t="$(date +%s)" '{print t, $1, $2}'; sleep 2; done ) > "$W/ram.txt" &
LAYMAU=$!

do_luot() {  # $1 nhãn, $2 gốc WebDAV, $3 user:pass  -> in "nhan up_nho up_lon down_lon down_nho liet_ke"
  local nh=$1 goc=$2 au=$3 t a b
  curl -ks -o /dev/null -u "$au" -X DELETE "$goc/bench" ; curl -ks -f -o /dev/null -u "$au" -X MKCOL "$goc/bench" || echo "MKCOL loi $nh"
  a=$(date +%s.%N); for f in "$W"/du-lieu/nho/*; do curl -ks -f -o /dev/null -u "$au" -T "$f" "$goc/bench/$(basename "$f")" || echo "up loi $f"; done
  b=$(date +%s.%N); up_nho=$(echo "$b - $a" | bc)
  a=$(date +%s.%N); curl -ks -f -o /dev/null -u "$au" -T "$W/du-lieu/lon.bin" "$goc/bench/lon.bin" || echo "up lon loi"
  b=$(date +%s.%N); up_lon=$(echo "$b - $a" | bc)
  a=$(date +%s.%N); curl -ks -f -o /dev/null -u "$au" "$goc/bench/lon.bin" || echo "down lon loi"
  b=$(date +%s.%N); down_lon=$(echo "$b - $a" | bc)
  a=$(date +%s.%N); for f in "$W"/du-lieu/nho/*; do curl -ks -f -o /dev/null -u "$au" "$goc/bench/$(basename "$f")"; done
  b=$(date +%s.%N); down_nho=$(echo "$b - $a" | bc)
  a=$(date +%s.%N); curl -ks -f -o /dev/null -u "$au" -X PROPFIND -H 'Depth: 1' "$goc/bench/"
  b=$(date +%s.%N); liet_ke=$(echo "$b - $a" | bc)
  curl -ks -o /dev/null -u "$au" -X DELETE "$goc/bench"
  echo "$nh $up_nho $up_lon $down_lon $down_nho $liet_ke"
}

: > "$W/luot.txt"
for l in $(seq 1 $LUOT); do
  do_luot nextcloud "$NC" "bench-tam:$PW_NC" | tee -a "$W/luot.txt"
  do_luot ocis "$OC" "admin:$PW_OC" | tee -a "$W/luot.txt"
done
kill $LAYMAU 2>/dev/null

ANH_NC=$(docker image inspect nextcloud:34-apache --format '{{.Size}}')
ANH_OC=$(docker image inspect "$IMG" --format '{{.Size}}')
V_OC=$(docker exec ocis-thu ocis version 2>/dev/null)   # lấy hết rồi mới lọc, tránh SIGPIPE với pipefail
PB_OC=$(grep -m1 -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$V_OC")
PB_NC=$(docker exec -u www-data nextcloud php occ status --output=json | python3 -c 'import sys,json;print(json.load(sys.stdin)["versionstring"])')

python3 - "$W" "$KHOI_DONG_OC" "$ANH_NC" "$ANH_OC" "$PB_NC" "$PB_OC" <<'PY'
import json, statistics, sys, re
W, kd, anh_nc, anh_oc, pb_nc, pb_oc = sys.argv[1:7]
cot = ["tai_len_100_tep_nho_s", "tai_len_1_tep_200MB_s", "tai_xuong_1_tep_200MB_s", "tai_xuong_100_tep_nho_s", "liet_ke_thu_muc_s"]
so = {"nextcloud": [], "ocis": []}
for d in open(f"{W}/luot.txt"):
    p = d.split()
    if len(p) == 6 and p[0] in so:
        so[p[0]].append([float(x) for x in p[1:]])
def mib(s):
    m = re.match(r"([\d.]+)(\w+)", s); v, u = float(m.group(1)), m.group(2)
    return v * {"B": 1/1048576, "KiB": 1/1024, "MiB": 1, "GiB": 1024}.get(u, 1)
ram = {}
for d in open(f"{W}/ram.txt"):
    p = d.split()
    if len(p) >= 3:
        ram.setdefault(p[1], []).append(mib(p[2]))
kq = {"phien_ban": {"nextcloud": pb_nc, "ocis": pb_oc},
      "so_luot": {k: len(v) for k, v in so.items()},
      "trung_vi": {k: {c: round(statistics.median(r[i] for r in v), 2) for i, c in enumerate(cot)} for k, v in so.items() if v},
      "ram_dinh_MiB": {k: round(max(v)) for k, v in ram.items()},
      "anh_docker_MB": {"nextcloud": round(int(anh_nc) / 1e6), "ocis": round(int(anh_oc) / 1e6)},
      "ocis_khoi_dong_s": round(float(kd), 1)}
for k in kq["trung_vi"]:
    t = kq["trung_vi"][k]
    t["toc_do_tai_len_MiBps"] = round(200 / t["tai_len_1_tep_200MB_s"], 1)     # tệp 200 MiB
    t["toc_do_tai_xuong_MiBps"] = round(200 / t["tai_xuong_1_tep_200MB_s"], 1)
json.dump(kq, open(f"{W}/ketqua.json", "w"), ensure_ascii=False, indent=1)
print(json.dumps(kq, ensure_ascii=False, indent=1))
PY

# ---- dọn sạch: xóa oCIS, tài khoản đo thử, dữ liệu thử
docker rm -f ocis-thu >/dev/null; docker volume rm ocis-thu-cfg ocis-thu-data >/dev/null; docker rmi "$IMG" >/dev/null 2>&1
docker exec -u www-data nextcloud php occ user:delete bench-tam >/dev/null
rm -rf "$W/du-lieu"; unset PW_NC PW_OC
echo "== $(date '+%F %T') XONG, da xoa oCIS va tai khoan bench-tam"
