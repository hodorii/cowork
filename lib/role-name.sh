# role-name.sh — cowork 체크리스트의 역할 이름 규칙 (SSoT).
# tmux-agent 와 herdr wrapper 양쪽이 이 파일을 source 해서 같은 규칙을 강제한다.
# 이 파일 단독으로는 아무것도 하지 않는다 — die()/json_string() 은 호출자가 이미 정의했다고 가정.

# 형식 + 역할 접두사를 검사한다. 실패하면 die 로 종료한다(exit 5).
# probe-/spec-/impl-/review-<주제>, 또는 조정역 pm, 검증역 adversary 만 허용.
validate_role_name() {
    local name="$1"
    printf '%s' "$name" | grep -qE '^[a-z][a-z0-9_-]{0,31}$' \
        || die "이름은 [a-z][a-z0-9_-]{0,31} 여야 한다: $name"
    printf '%s' "$name" | grep -qE '^(probe|spec|impl|review)-[a-z0-9_-]+$|^(pm|adversary)$' \
        || die "이름은 역할 접두사를 따라야 한다: probe-<주제> · spec-<주제> · impl-<주제> · review-<주제> · pm · adversary (cowork 체크리스트): $name" 5
}
