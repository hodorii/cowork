#!/bin/sh
# 유닛 틀(ops/systemd/*.in)에 경로를 채워 사용자 systemd 로 설치한다. enable·restart 는 하지 않는다.
# usage: install-units.sh <운영 설정 파일> <작업 디렉터리> <점검 유닛 이름> <감시 유닛 이름> [<배달 유닛 이름>]
#   예: install-units.sh /path/repo/agent-ops.json /path/repo token-check event-watch event-deliver
#   점검은 <이름>.service/.timer, 감시·배달은 <이름>.service 로 쓴다. 같은 이름의 기존 유닛(링크 포함)은 교체한다.
set -eu
[ "$#" -ge 4 ] && [ "$#" -le 5 ] || { sed -n '2,5p' "$0" >&2; exit 2; }
ops_config=$(readlink -f "$1"); workdir=$(readlink -f "$2"); token_unit=$3; watch_unit=$4; deliver_unit=${5:-}
cowork_home=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
target_dir="$HOME/.config/systemd/user"
mkdir -p "$target_dir"
render() { # 틀 대상이름
  sed -e "s|@COWORK_HOME@|$cowork_home|g" -e "s|@OPS_CONFIG@|$ops_config|g" -e "s|@WORKDIR@|$workdir|g" \
      -e "s|@SERVICE_UNIT@|$token_unit.service|g" "$cowork_home/ops/systemd/$1" > "$target_dir/$2.new"
  mv -f "$target_dir/$2.new" "$target_dir/$2"
}
render token-check.service.in "$token_unit.service"
render token-check.timer.in "$token_unit.timer"
render event-watch.service.in "$watch_unit.service"
[ -z "$deliver_unit" ] || render event-deliver.service.in "$deliver_unit.service"
systemctl --user daemon-reload
echo "설치 완료(enable·restart 안 함): $token_unit.{service,timer} $watch_unit.service ${deliver_unit:+$deliver_unit.service}"
