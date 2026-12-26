#!/usr/bin/env bash
# Pruebas del módulo HASH4ME (hash4me.sh).
# No necesita root ni terminal interactiva.
# Uso: bash tests/hash4me.sh

set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../hash4me.sh
source "$DIR/hash4me.sh"

pass=0
fail=0
ok()   { printf '  \033[32mPASS\033[0m %s\n' "$1"; pass=$((pass + 1)); }
ko()   { printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=$((fail + 1)); }
true_if() { if eval "$1"; then ok "$2"; else ko "$2"; fi; }

TMP_TEST=$(mktemp -d "${TMPDIR:-/tmp}/stk-hash4me-test.XXXXXX")
trap 'rm -rf "$TMP_TEST"' EXIT
LOG_FILE="$TMP_TEST/stk.log"

ARCHIVO="$TMP_TEST/archivo con espacios.iso"
printf 'contenido de prueba de integridad\n' > "$ARCHIVO"
SHA256=$(sha256sum -- "$ARCHIVO" | awk '{print $1}')
SHA512=$(sha512sum -- "$ARCHIVO" | awk '{print $1}')
MD5=$(md5sum -- "$ARCHIVO" | awk '{print $1}')

echo "== 1. Detección de algoritmo por longitud =="
true_if '[ "$(h4me_algoritmo_por_longitud "$MD5")" = md5 ]'       "32 hex -> md5"
true_if '[ "$(h4me_algoritmo_por_longitud "$(printf "%040d" 0)")" = sha1 ]' "40 hex -> sha1"
true_if '[ "$(h4me_algoritmo_por_longitud "$SHA256")" = sha256 ]' "64 hex -> sha256"
true_if '[ "$(h4me_algoritmo_por_longitud "$SHA512")" = sha512 ]' "128 hex -> sha512"
true_if '! h4me_algoritmo_por_longitud "deadbeef"'                 "longitud inválida rechazada"
true_if '! h4me_algoritmo_por_longitud "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"' "no-hex rechazado"

echo "== 2. Preferencia de algoritmo fuerte =="
true_if '[ "$(h4me_algoritmo_fuerte md5 sha1 sha256 sha512)" = sha512 ]' "sha512 > sha256 > md5"
true_if '[ "$(h4me_algoritmo_fuerte md5 sha1)" = sha1 ]'               "sha1 > md5"

echo "== 3. Parser de formatos pegados =="
true_if '[ "$(h4me_extraer_hashes "$SHA256")" = "$SHA256" ]' "hex suelto"
true_if '[ "$(h4me_extraer_hashes "${SHA256^^}")" = "$SHA256" ]' "mayúsculas normalizadas"
true_if '[ "$(h4me_extraer_hashes "sha256: $SHA256")" = "$SHA256" ]' "prefijo sha256:"
true_if '[ "$(h4me_extraer_hashes "SHA256 (archivo.iso) = $SHA256")" = "$SHA256" ]' "formato BSD"
true_if '[ "$(h4me_extraer_hashes "$SHA256  archivo.iso")" = "$SHA256" ]' "formato sha256sum"
BLOQUE=$(printf "%s  a.iso\n%s  b.iso\n" "$SHA256" "$SHA512")
true_if '[ "$(h4me_extraer_hashes "$BLOQUE")" = "$(printf "%s\n%s" "$SHA256" "$SHA512")" ]' "bloque multilínea"
true_if '[ -z "$(h4me_extraer_hashes "texto sin hash")" ]' "texto sin hash ignorado"

echo "== 4. Cálculo de hash =="
true_if '[ "$(h4me_calcular_hash "$ARCHIVO" sha256)" = "$SHA256" ]' "sha256 en archivo con espacios"
true_if '[ "$(h4me_calcular_hash "$ARCHIVO" sha512)" = "$SHA512" ]' "sha512"
true_if '[ "$(h4me_calcular_hash "$ARCHIVO" md5)" = "$MD5" ]'       "md5"
true_if '! h4me_calcular_hash "$TMP_TEST/inexistente" sha256'        "archivo inexistente falla"

echo "== 5. Comparación y veredicto =="
true_if 'h4me_verificar "$ARCHIVO" "$SHA256" >/dev/null 2>&1'              "coincidencia exacta -> 0"
true_if 'h4me_verificar "$ARCHIVO" "${SHA256^^}" >/dev/null 2>&1'          "coincidencia en mayúsculas -> 0"
true_if 'h4me_verificar "$ARCHIVO" "SHA256 (x) = $SHA256" >/dev/null 2>&1' "formato BSD -> 0"
true_if 'h4me_verificar "$ARCHIVO" "$SHA512" >/dev/null 2>&1'              "detecta sha512 por longitud -> 0"
true_if 'h4me_verificar "$ARCHIVO" "$(printf "%064d" 0)" >/dev/null 2>&1; [ $? -eq 1 ]' "hash distinto -> 1"
true_if 'h4me_verificar "$ARCHIVO" "no-es-un-hash" >/dev/null 2>&1; [ $? -eq 1 ]' "entrada inválida -> 1"
true_if '[ "$(wc -l < "$LOG_FILE")" -ge 4 ]' "resultados registrados en bitácora"

echo "== 6. Panel visual y comparación carácter a carácter =="
LISTA=$(printf '%s\n%s\n%s' "$MD5" "$SHA256" "$SHA512")
true_if '[ "$(h4me_algoritmo_de_lista "$LISTA")" = sha512 ]' "algoritmo fuerte de una lista"
true_if '[ "$(h4me_contar_iguales "$SHA256" "$SHA256")" = 64 ]' "64/64 caracteres iguales"
SUFIJO="ffff"
[ "${SHA256:60:4}" = "ffff" ] && SUFIJO="0000"
IGUALES=$(h4me_contar_iguales "$SHA256" "${SHA256:0:60}$SUFIJO")
true_if '[ "$IGUALES" = 60 ]' "60/64 caracteres iguales"
true_if '[ "$(h4me_formatear_hex "$SHA512" 64 | wc -l)" -eq 2 ]' "sha512 se parte en 2 líneas"
MARCAS=$(h4me_linea_marcas "abcd" "abxd" | sed 's/\x1b\[[0-9;]*m//g')
true_if '[ "$MARCAS" = "··^·" ]' "marca ^ en la posición distinta"
PANEL=$(h4me_panel_comparacion "$ARCHIVO" sha256 "$SHA256" "$SHA256" "prueba" 1 | sed 's/\x1b\[[0-9;]*m//g')
true_if '[[ "$PANEL" == *"COMPARACIÓN DE HASH"* && "$PANEL" == *"$SHA256"* && "$PANEL" == *"100%"* ]]' "panel muestra cabecera, hash y porcentaje"

echo ""
printf 'RESULTADO: %d PASS, %d FAIL\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
