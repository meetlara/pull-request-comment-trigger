#!/usr/bin/env bash
# Busca el trigger en el body del PR o del comentario y escribe los outputs.
# Todo llega por variables de entorno (ver action.yml): el body nunca se
# interpola en el script, así que un comentario no puede inyectar comandos.
set -euo pipefail

: "${GITHUB_OUTPUT:?}"
# Recorta espacios y saltos de línea en los extremos, como core.getInput.
trim() {
    local s=$1
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

TRIGGER="$(trim "${INPUT_TRIGGER:-}")"
REACTION="$(trim "${INPUT_REACTION:-}")"
PREFIX_ONLY="$(trim "${INPUT_PREFIX_ONLY:-false}")"
ALLOW_ARGUMENTS="$(trim "${INPUT_ALLOW_ARGUMENTS:-false}")"
BODY="${BODY:-}"

if [[ -z "$TRIGGER" ]]; then
    echo '::error::Input required and not supplied: trigger'
    exit 1
fi

# Parte el texto por cada espacio, igual que split(' ') en JS: conserva campos
# vacíos y no corta en saltos de línea. Deja el resultado en el array "words".
split_spaces() {
    local rest=$1
    words=()
    while [[ "$rest" == *" "* ]]; do
        words+=("${rest%% *}")
        rest="${rest#* }"
    done
    words+=("$rest")
}

if [[ -n "$REACTION" && -z "${GITHUB_TOKEN:-}" ]]; then
    echo '::error::If "reaction" is supplied, GITHUB_TOKEN is required'
    exit 1
fi

# Delimitador aleatorio: el body no puede cerrar el bloque multilínea antes de tiempo.
delimiter="EOF_$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
{
    echo "comment_body<<$delimiter"
    printf '%s\n' "$BODY"
    echo "$delimiter"
} >> "$GITHUB_OUTPUT"

# Un comentario en un issue (no en un PR) nunca dispara.
if [[ "$IS_PR" != "true" ]]; then
    echo "triggered=false" >> "$GITHUB_OUTPUT"
    exit 0
fi

if [[ "$ALLOW_ARGUMENTS" == "true" ]]; then
    # Cada " **" del trigger es un argumento: una palabra sin espacios.
    pattern="${TRIGGER// \*\*/ [^[:space:]]+}"
    if [[ "$PREFIX_ONLY" == "true" ]]; then
        pattern="^${pattern}\$"
    else
        pattern="${pattern}\$"
    fi
    [[ "$BODY" =~ $pattern ]] && matched=true || matched=false
else
    # Comparación literal y sensible a mayúsculas: el body tiene que empezar con el trigger.
    [[ "$BODY" == "$TRIGGER"* ]] && matched=true || matched=false
fi

echo "triggered=$matched" >> "$GITHUB_OUTPUT"
[[ "$matched" == "true" ]] || exit 0

if [[ "$ALLOW_ARGUMENTS" == "true" && "$TRIGGER" == *"**"* ]]; then
    split_spaces "$TRIGGER"; trigger_words=("${words[@]}")
    split_spaces "$BODY"; body_words=("${words[@]}")
    # Si el body tiene menos palabras que el trigger, JS devolvía null: lo mantenemos.
    arguments="[]"
    for i in "${!trigger_words[@]}"; do
        [[ "${trigger_words[$i]}" == "**" ]] || continue
        if [[ -n "${body_words[$i]+set}" ]]; then
            arguments="$(jq -c --arg v "${body_words[$i]}" '. + [$v]' <<< "$arguments")"
        else
            arguments="$(jq -c '. + [null]' <<< "$arguments")"
        fi
    done
    echo "arguments=$arguments" >> "$GITHUB_OUTPUT"
fi

[[ -n "$REACTION" ]] || exit 0

if [[ "$EVENT_NAME" == "issue_comment" ]]; then
    endpoint="repos/$REPO/issues/comments/$COMMENT_ID/reactions"
else
    endpoint="repos/$REPO/issues/$PR_NUMBER/reactions"
fi
GH_TOKEN="$GITHUB_TOKEN" gh api --method POST "$endpoint" -f content="$REACTION" --silent
