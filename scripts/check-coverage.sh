#!/bin/bash
# Ratcheting coverage gate for OpenMountCore. Fails if overall line
# coverage drops below scripts/coverage-threshold.txt (percent, integer),
# if any untagged exclusion masks zero uncovered lines (stale pin), or if
# total excluded range-lines exceed EXCLUSION_CAP.
#
# Exclusions format: "path:start-end [flapping] justification" (or single
# line "path:line [flapping] justification"). Only genuinely timing- or
# attribution-flapping lines carry [flapping].
set -euo pipefail
cd "$(dirname "$0")/.."

EXCLUSION_CAP=55
REPO_ROOT="$(pwd)"

# Globals populated per run_gate call (bash 3.2 indexed arrays only).
EX_PATHS=()
EX_STARTS=()
EX_ENDS=()
EX_RANGES=()
EX_FLAPPING=()
EX_HITS=()
ex_count=0

mark_excluded() {
    local file="$1" lineno="$2"
    local i=0
    while [ "$i" -lt "$ex_count" ]; do
        if [ "${EX_PATHS[$i]}" = "$file" ]; then
            if [ "$lineno" -ge "${EX_STARTS[$i]}" ] && [ "$lineno" -le "${EX_ENDS[$i]}" ]; then
                EX_HITS[$i]=$(( ${EX_HITS[$i]} + 1 ))
                return 0
            fi
        fi
        i=$((i + 1))
    done
    return 1
}

is_digits() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

run_gate() {
    local lcov="$1"
    local exclusions="$2"
    local threshold="$3"
    local cap="$4"
    local check_completeness="$5"

    EX_PATHS=()
    EX_STARTS=()
    EX_ENDS=()
    EX_RANGES=()
    EX_FLAPPING=()
    EX_HITS=()
    ex_count=0

    local total_excluded_lines=0
    local cap_failed=0

    if [ -f "$exclusions" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [ -z "$line" ] && continue
            case "$line" in \#*) continue ;; esac
            local spec="${line%% *}"
            local rest=""
            if [ "$spec" != "$line" ]; then
                rest="${line#* }"
                while [ "${rest# }" != "$rest" ]; do
                    rest="${rest# }"
                done
            fi
            case "$spec" in
                *:*) ;;
                *)
                    echo "check-coverage: FAIL - invalid exclusion range: $spec" >&2
                    return 1
                    ;;
            esac
            local path="${spec%%:*}"
            local range="${spec#*:}"
            local start="" end=""
            case "$range" in
                *-*)
                    start="${range%%-*}"
                    end="${range#*-}"
                    case "$end" in
                        *-*)
                            echo "check-coverage: FAIL - invalid exclusion range: $spec" >&2
                            return 1
                            ;;
                    esac
                    ;;
                *)
                    start="$range"
                    end="$range"
                    ;;
            esac
            if [ -z "$path" ] || ! is_digits "$start" || ! is_digits "$end"; then
                echo "check-coverage: FAIL - invalid exclusion range: $spec" >&2
                return 1
            fi
            start=$((10#$start))
            end=$((10#$end))
            if [ "$start" -lt 1 ] || [ "$end" -lt "$start" ]; then
                echo "check-coverage: FAIL - invalid exclusion range: $spec" >&2
                return 1
            fi
            local flapping=0
            case "$rest" in
                "[flapping]"|"[flapping] "*) flapping=1 ;;
            esac
            EX_PATHS[$ex_count]="$path"
            EX_STARTS[$ex_count]="$start"
            EX_ENDS[$ex_count]="$end"
            EX_RANGES[$ex_count]="$range"
            EX_FLAPPING[$ex_count]="$flapping"
            EX_HITS[$ex_count]=0
            ex_count=$((ex_count + 1))
            total_excluded_lines=$(( total_excluded_lines + end - start + 1 ))
        done < "$exclusions"
    fi

    if [ "$total_excluded_lines" -gt "$cap" ]; then
        echo "EXCLUSION CAP EXCEEDED: $total_excluded_lines range-lines across $ex_count entries (cap: $cap)" >&2
        cap_failed=1
    fi

    if [ ! -f "$lcov" ]; then
        echo "check-coverage: FAIL - lcov file not found: $lcov" >&2
        return 1
    fi

    local total=0
    local covered=0
    local failures=0
    local current=""
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            SF:*)
                current="${line#SF:}"
                # Normalize to a repo-relative path so exclusions stay stable.
                if [ -z "${current##$REPO_ROOT/*}" ]; then
                    current="${current#$REPO_ROOT/}"
                fi
                ;;
            DA:*)
                local body="${line#DA:}"
                local lineno="${body%%,*}"
                local count="${body#*,}"
                count="${count%%,*}"
                total=$((total + 1))
                # String compare: llvm-cov can emit UINT64_MAX counts that
                # overflow bash's signed 64-bit arithmetic.
                if [ "$count" != "0" ] && [ -n "$count" ]; then
                    covered=$((covered + 1))
                elif mark_excluded "$current" "$lineno"; then
                    covered=$((covered + 1))
                else
                    failures=$((failures + 1))
                    if [ "$failures" -le 20 ]; then
                        echo "UNCOVERED: $current:$lineno"
                    fi
                fi
                ;;
        esac
    done < "$lcov"

    if [ "$total" -eq 0 ]; then
        echo "check-coverage: no DA lines found in $lcov" >&2
        return 1
    fi

    local stale=0
    local i=0
    while [ "$i" -lt "$ex_count" ]; do
        if [ "${EX_FLAPPING[$i]}" -eq 0 ] && [ "${EX_HITS[$i]}" -eq 0 ]; then
            echo "STALE EXCLUSION: ${EX_PATHS[$i]}:${EX_RANGES[$i]} (masked 0 uncovered lines; remove or tag [flapping])" >&2
            stale=$((stale + 1))
        fi
        i=$((i + 1))
    done

    # Completeness: every OpenMountCore source file must appear in the lcov.
    # Catches the hand-maintained source-list drift class (a new file missed
    # from scripts/test.sh would otherwise silently escape the gate).
    # Declaration-only files (protocols, types, constants) emit no lcov
    # regions at all, so "absent from lcov" is legitimate for them - but
    # only if they are actually compiled (listed in scripts/test.sh).
    local missing=0
    if [ "$check_completeness" -eq 1 ]; then
        while IFS= read -r src; do
            local rel="${src#Sources/OpenMountCore/}"
            if ! grep -qF "OpenMountCore/$rel" "$lcov"; then
                if ! grep -qF "$src" scripts/test.sh; then
                    echo "MISSING FROM COVERAGE: $rel (not in scripts/test.sh CORE_SOURCES)" >&2
                    missing=$((missing + 1))
                fi
            fi
        done < <(find Sources/OpenMountCore -name "*.swift" | sort)
    fi

    local percent=$(( covered * 10000 / total ))
    echo "Coverage: $covered/$total lines ($(( percent / 100 )).$(( percent % 100 ))%) [threshold $threshold%]"
    echo "Exclusions: $ex_count entries, $total_excluded_lines/$cap range-lines"

    local failed=0
    if [ "$missing" -gt 0 ]; then
        echo "check-coverage: FAIL - $missing source file(s) missing from coverage data" >&2
        failed=1
    fi
    if [ "$percent" -lt "$(( threshold * 100 ))" ]; then
        echo "check-coverage: FAIL - below threshold ($failures uncovered lines)" >&2
        failed=1
    fi
    if [ "$stale" -gt 0 ]; then
        echo "check-coverage: FAIL - $stale stale exclusion(s)" >&2
        failed=1
    fi
    if [ "$cap_failed" -gt 0 ]; then
        echo "check-coverage: FAIL - exclusion cap exceeded ($total_excluded_lines > $cap)" >&2
        failed=1
    fi
    if [ "$failed" -ne 0 ]; then
        return 1
    fi
    echo "check-coverage: OK"
}

assert_case() {
    local name="$1"
    local want_rc="$2"
    local want_sub="$3"
    local lcov="$4"
    local excl="$5"
    local out=""
    local rc=0
    set +e
    out="$(run_gate "$lcov" "$excl" 100 "$EXCLUSION_CAP" 0 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -ne "$want_rc" ]; then
        echo "SELF-TEST FAIL ($name): expected exit $want_rc, got $rc" >&2
        echo "$out" >&2
        return 1
    fi
    case "$out" in
        *"$want_sub"*) ;;
        *)
            echo "SELF-TEST FAIL ($name): output missing '$want_sub'" >&2
            echo "$out" >&2
            return 1
            ;;
    esac
}

self_test() {
    SELF_TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-coverage-test.XXXXXX")"
    local tmp="$SELF_TEST_TMP"
    trap 'rm -rf "$SELF_TEST_TMP"' EXIT

    # 1. clean-pass: single-line, multi-line partial-DA0, [flapping] hit & miss
    cat > "$tmp/1.lcov" <<'EOF'
SF:A.swift
DA:1,3
DA:5,1
DA:6,0
DA:11,0
DA:20,2
DA:21,0
DA:22,2
end_of_record
EOF
    cat > "$tmp/1.excl" <<'EOF'
# comment line
A.swift:5 [flapping] covered this run
A.swift:6 [flapping] uncovered this run
A.swift:11 single uncovered line
A.swift:20-22 multi-line range with one uncovered line
EOF
    assert_case "clean-pass" 0 "check-coverage: OK" "$tmp/1.lcov" "$tmp/1.excl"
    assert_case "clean-pass-summary" 0 "Exclusions: 4 entries, 6/55 range-lines" "$tmp/1.lcov" "$tmp/1.excl"

    # 2. stale-covered
    cat > "$tmp/2.lcov" <<'EOF'
SF:A.swift
DA:10,5
end_of_record
EOF
    cat > "$tmp/2.excl" <<'EOF'
A.swift:10 covered line without flapping tag
EOF
    assert_case "stale-covered" 1 "STALE EXCLUSION: A.swift:10" "$tmp/2.lcov" "$tmp/2.excl"

    # 3. stale-missing-from-lcov
    cat > "$tmp/3.excl" <<'EOF'
A.swift:99 absent from lcov
EOF
    assert_case "stale-missing-from-lcov" 1 "STALE EXCLUSION: A.swift:99" "$tmp/2.lcov" "$tmp/3.excl"

    # 4. stale-multiline-all-covered
    cat > "$tmp/4.lcov" <<'EOF'
SF:A.swift
DA:10,1
DA:11,2
DA:12,3
end_of_record
EOF
    cat > "$tmp/4.excl" <<'EOF'
A.swift:10-12 all lines covered
EOF
    assert_case "stale-multiline-all-covered" 1 "STALE EXCLUSION: A.swift:10-12" "$tmp/4.lcov" "$tmp/4.excl"

    # 5. stale-duplicate-entry
    cat > "$tmp/5.lcov" <<'EOF'
SF:A.swift
DA:10,0
end_of_record
EOF
    cat > "$tmp/5.excl" <<'EOF'
A.swift:10 first owner
A.swift:10 shadowed duplicate
EOF
    assert_case "stale-duplicate-entry" 1 "STALE EXCLUSION: A.swift:10" "$tmp/5.lcov" "$tmp/5.excl"

    # 6. cap-exceeded (56 > 55)
    cat > "$tmp/6.lcov" <<'EOF'
SF:A.swift
DA:1,0
end_of_record
EOF
    cat > "$tmp/6.excl" <<'EOF'
A.swift:1-56 over cap
EOF
    assert_case "cap-exceeded" 1 "EXCLUSION CAP EXCEEDED: 56 range-lines across 1 entries (cap: 55)" "$tmp/6.lcov" "$tmp/6.excl"

    # 7. cap-boundary-exact (55 == 55)
    cat > "$tmp/7.excl" <<'EOF'
A.swift:1-55 exact cap boundary
EOF
    assert_case "cap-boundary-exact" 0 "55/55 range-lines" "$tmp/6.lcov" "$tmp/7.excl"

    # 8. uncovered-line-fails (empty exclusions file, pins bash 3.2 set -u safety)
    : > "$tmp/8.excl"
    cat > "$tmp/8.lcov" <<'EOF'
SF:A.swift
DA:1,1
DA:11,0
end_of_record
EOF
    assert_case "uncovered-line-fails" 1 "UNCOVERED: A.swift:11" "$tmp/8.lcov" "$tmp/8.excl"

    # 9. invalid-range-fails
    cat > "$tmp/9.excl" <<'EOF'
A.swift:20-10 inverted range
EOF
    assert_case "invalid-range-fails" 1 "invalid exclusion range" "$tmp/6.lcov" "$tmp/9.excl"

    # 10. leading-zero-range (guards bash 3.2 octal interpretation of 08/09)
    cat > "$tmp/10.lcov" <<'EOF'
SF:A.swift
DA:8,0
DA:9,1
end_of_record
EOF
    cat > "$tmp/10.excl" <<'EOF'
A.swift:08-09 leading-zero range
EOF
    assert_case "leading-zero-range-ok" 0 "check-coverage: OK" "$tmp/10.lcov" "$tmp/10.excl"
    assert_case "leading-zero-range-summary" 0 "Exclusions: 1 entries, 2/55 range-lines" "$tmp/10.lcov" "$tmp/10.excl"

    echo "check-coverage self-test: OK (10 cases)"
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
else
    run_gate "${1:-build/tests/coverage.lcov}" "scripts/coverage-exclusions.txt" \
        "$(cat scripts/coverage-threshold.txt)" "$EXCLUSION_CAP" 1
fi
