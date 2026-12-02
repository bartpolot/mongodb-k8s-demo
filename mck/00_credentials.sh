#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.env"
TEMPLATES_DIR="${SCRIPT_DIR}/templates"

if [[ ! -f "${CONFIG_FILE}" ]]; then
  echo "Error: ${CONFIG_FILE} not found." >&2
  echo "Copy the example file first and adjust values as needed:" >&2
  echo "  cp ${SCRIPT_DIR}/config.env.example ${CONFIG_FILE}" >&2
  exit 1
fi

# shellcheck source=/dev/null
source "${CONFIG_FILE}"

for var in USERNAME PASSWORD FIRST_NAME LAST_NAME; do
  if [[ -z "${!var:-}" ]]; then
    echo "Error: ${var} must be set in ${CONFIG_FILE}." >&2
    exit 1
  fi
done

escape_sed() {
  printf '%s' "$1" | sed -e 's/[\/&|]/\\&/g'
}

ESC_USERNAME="$(escape_sed "${USERNAME}")"
ESC_PASSWORD="$(escape_sed "${PASSWORD}")"
ESC_FIRST_NAME="$(escape_sed "${FIRST_NAME}")"
ESC_LAST_NAME="$(escape_sed "${LAST_NAME}")"

for tpl in "${TEMPLATES_DIR}"/*.yaml; do
  out_file="${SCRIPT_DIR}/$(basename "${tpl}")"
  sed \
    -e "s|PLACEHOLDER_USERNAME|${ESC_USERNAME}|g" \
    -e "s|PLACEHOLDER_PASSWORD|${ESC_PASSWORD}|g" \
    -e "s|PLACEHOLDER_FIRST_NAME|${ESC_FIRST_NAME}|g" \
    -e "s|PLACEHOLDER_LAST_NAME|${ESC_LAST_NAME}|g" \
    "${tpl}" > "${out_file}"
  echo "Generated ${out_file}"
done
