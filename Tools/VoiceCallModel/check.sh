#!/bin/bash
set -euo pipefail

KNOWN_FINDINGS=()

JAVA_TOOL="java@temurin-25"
TLC_TOOL="http:tla2tools[url=https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar,checksum=sha256:936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88]@1.7.4"

here="$(cd "$(dirname "$0")" && pwd)"
config="${1:-$here/VoiceCall.cfg}"
[[ -f "$config" ]] || { echo "check.sh: no config at $config" >&2; exit 2; }

command -v mise >/dev/null || { echo "check.sh: needs mise (brew install mise)" >&2; exit 2; }
if ! java="$(mise which java --tool "$JAVA_TOOL" 2>/dev/null)" || ! tlc_dir="$(mise where "$TLC_TOOL" 2>/dev/null)"; then
    mise install "$JAVA_TOOL" "$TLC_TOOL" >&2 || { echo "check.sh: mise couldn't install Java and TLC" >&2; exit 2; }
    java="$(mise which java --tool "$JAVA_TOOL")"
    tlc_dir="$(mise where "$TLC_TOOL")"
fi
jar="$tlc_dir/tla2tools.jar"

out="$(mktemp -d "${TMPDIR:-/tmp}/voice-call-check.XXXXXX")"
cp "$here/VoiceCall.tla" "$out/"
cp "$config" "$out/run.cfg"

rules=()
while IFS= read -r rule; do rules+=("$rule"); done < <(
    awk '/^INVARIANTS?/ { on = 1; next } on && /^[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*$/ { print $1; next } on && NF { on = 0 }' "$config")
[[ ${#rules[@]} -gt 0 ]] || { echo "check.sh: no INVARIANTS in $config" >&2; exit 2; }

is_known() { local r; for r in ${KNOWN_FINDINGS[@]+"${KNOWN_FINDINGS[@]}"}; do [[ "$r" == "$1" ]] && return 0; done; return 1; }

broken=()
started=$SECONDS
while :; do
    log="$out/tlc-run-$(( ${#broken[@]} + 1 )).out"
    set +e
    (cd "$out" && "$java" -XX:+UseParallelGC -cp "$jar" tlc2.TLC -workers auto -metadir meta \
        -config run.cfg VoiceCall.tla) >"$log" 2>&1
    set -e
    rm -rf "$out/meta"
    rule="$(sed -n -e 's/^Error: Invariant \([A-Za-z0-9_]*\) is violated\.$/\1/p' \
        -e 's/^Error: Evaluating invariant \([A-Za-z0-9_]*\) failed\.$/\1/p' "$log" | head -1)"
    if [[ -z "$rule" ]]; then
        if ! grep -q "Model checking completed. No error has been found." "$log"; then
            echo "check.sh: TLC didn't finish. The end of its output ($log):" >&2
            tail -25 "$log" >&2
            exit 2
        fi
        break
    fi
    broken+=("$rule")
    sed '/^INVARIANTS\{0,1\}[[:space:]]*$/,$d' "$out/run.cfg" >"$out/$rule.cfg"
    printf 'INVARIANT\n    %s\n' "$rule" >>"$out/$rule.cfg"
    set +e
    (cd "$out" && "$java" -XX:+UseParallelGC -cp "$jar" tlc2.TLC -workers 1 -metadir meta \
        -config "$rule.cfg" VoiceCall.tla) >"$out/$rule.out" 2>&1
    set -e
    rm -rf "$out/meta" "$log"
    grep -v -x "[[:space:]]*$rule[[:space:]]*" "$out/run.cfg" >"$out/run.cfg.next"
    mv "$out/run.cfg.next" "$out/run.cfg"
done

is_broken() { local r; for r in ${broken[@]+"${broken[@]}"}; do [[ "$r" == "$1" ]] && return 0; done; return 1; }

echo "Voice call model: $(sed -n 's/.* \([0-9]*\) distinct states found.*/\1/p' "$log" | tail -1) distinct states, $(( SECONDS - started )) s."
echo "Bounds: $(awk '/^CONSTANTS?/ { on = 1; next } on && /=/ { gsub(/^[[:space:]]+/, ""); printf "%s  ", $0; next } on && NF { on = 0 }' "$config")"
echo
status=0
for rule in "${rules[@]}"; do
    if is_broken "$rule"; then
        if is_known "$rule"; then
            echo "BROKEN  $rule   (known finding)"
        else
            echo "BROKEN  $rule   (NEW: a bug in the code, or the model is out of step)"
            status=1
        fi
        sed -n 's/^State \([0-9]*\): <\([A-Za-z]*\)\(([^)]*)\)\{0,1\}.*/        \1. \2/p' "$out/$rule.out"
        echo "        full trace: $out/$rule.out"
    else
        if is_known "$rule"; then
            echo "holds   $rule   (was a known finding: take it off KNOWN_FINDINGS)"
            [[ $status -eq 0 ]] && status=3
        else
            echo "holds   $rule"
        fi
    fi
done
echo
echo "TLC output: $out"
exit $status
