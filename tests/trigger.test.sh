#!/usr/bin/env bash
# Tests de trigger.sh con eventos simulados. Correr: bash tests/trigger.test.sh
set -uo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/trigger.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/trigger-test.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT
failures=0

# Lee un output de GITHUB_OUTPUT (formato simple o multilínea con delimitador).
output() {
    awk -v key="$1" '
        $0 ~ "^" key "<<" { delim = substr($0, length(key) + 3); inblock = 1; value = ""; first = 1; next }
        inblock && $0 == delim { inblock = 0; print value; exit }
        inblock { value = first ? $0 : value "\n" $0; first = 0; next }
        index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }
    ' "$work/out"
}

# run <body> <trigger> [prefix_only] [allow_arguments] [is_pr]
run() {
    : > "$work/out"
    env -i PATH="$PATH" GITHUB_OUTPUT="$work/out" \
        BODY="$1" INPUT_TRIGGER="$2" INPUT_PREFIX_ONLY="${3:-false}" INPUT_ALLOW_ARGUMENTS="${4:-false}" \
        IS_PR="${5:-true}" EVENT_NAME=issue_comment REPO=o/r COMMENT_ID=1 \
        bash "$script" > "$work/log" 2>&1
    status=$?
}

check() { # check <descripción> <esperado> <obtenido>
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        echo "FAIL $1: esperaba '$2', obtuvo '$3'"
        failures=$((failures + 1))
    fi
}

run "run stg" "run stg" true
check "match exacto" true "$(output triggered)"

run "run stg ahora" "run stg" true
check "match con texto después" true "$(output triggered)"

run "Run stg" "run stg" true
check "distingue mayúsculas" false "$(output triggered)"

run " run stg" "run stg" true
check "tiene que estar al principio" false "$(output triggered)"

run $'hola\nrun stg' "run stg" true
check "no busca en otras líneas" false "$(output triggered)"

run "run stg" $'  run stg\n' true
check "recorta el trigger, como core.getInput" true "$(output triggered)"

run "run stg" "run stg" true false false
check "comentario en un issue no dispara" false "$(output triggered)"

# shellcheck disable=SC2016 # el body es literal a propósito
run 'run stg; $(touch /tmp/pwned) `id`' "run stg" true
check "el body no se ejecuta" true "$(output triggered)"
# shellcheck disable=SC2016
check "comment_body textual" 'run stg; $(touch /tmp/pwned) `id`' "$(output comment_body)"

run $'línea 1\nlínea 2' "x"
check "comment_body multilínea" $'línea 1\nlínea 2' "$(output comment_body)"

run "#deploy dev" "#deploy **" true true
check "argumentos: match" true "$(output triggered)"
check "argumentos: valor" '["dev"]' "$(output arguments)"

run $'Notes\n#deploy dev' "#deploy **" false true
check "argumentos en la última línea: match" true "$(output triggered)"
check "argumentos en la última línea: valor" '["dev"]' "$(output arguments)"

run "deploy on dev environment" "deploy on ** environment" true $' true\n'
check "argumentos en el medio, input con espacios" '["dev"]' "$(output arguments)"

run "#deploy dev extra" "#deploy **" true true
check "argumentos con prefix_only exige el comentario entero" false "$(output triggered)"

run "run stg" ""
check "trigger vacío falla" 1 "$status"

: > "$work/out"
env -i PATH="$PATH" GITHUB_OUTPUT="$work/out" BODY="run stg" INPUT_TRIGGER="run stg" INPUT_REACTION=rocket \
    IS_PR=true EVENT_NAME=issue_comment bash "$script" > /dev/null 2>&1
check "reaction sin GITHUB_TOKEN falla" 1 "$?"

echo
if [[ $failures -gt 0 ]]; then
    echo "$failures tests fallaron"
    exit 1
fi
echo "Todos los tests pasaron"
