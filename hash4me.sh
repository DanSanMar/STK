#!/usr/bin/env bash

# ==============================================================================
# HASH4ME - Gestor de comprobación de hash de descargas
# ==============================================================================
# Flujo directo: elegir archivo -> calcular hash -> pegar el hash esperado
# (manualmente o desde el portapapeles) -> comparar y mostrar veredicto.
# El algoritmo se detecta automáticamente por la longitud del hash pegado
# (MD5, SHA1, SHA224, SHA256, SHA384, SHA512).
# Solo lectura: nunca modifica el archivo ni ejecuta el texto pegado.
# Se ejecuta solo (bash hash4me.sh [archivo] [hash]) o desde STK (Herramientas).
# ==============================================================================

DESCRIPCION="Comprobación rápida y fiable de hashes de descargas"
AUTOR="DanSanMar"

# --- LIBRERÍAS COMPARTIDAS (paleta, menús FZF, cabecera y compatibilidad) ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SELF_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
STK_HEADER="$SCRIPT_DIR/stk_header.sh"
if [ ! -f "$STK_HEADER" ]; then
    STK_HEADER=$(find /home /root /usr/local -maxdepth 5 -name "stk_header.sh" 2>/dev/null | head -n 1)
fi
if [ -f "$STK_HEADER" ]; then
    # shellcheck source=stk_header.sh
    source "$STK_HEADER"
else
    echo "❌ No se encuentra $STK_HEADER. HASH4ME no puede iniciarse." >&2
    exit 1
fi
if [ -r "$SCRIPT_DIR/stk_ui_lib.sh" ]; then
    set +u
    # shellcheck source=stk_ui_lib.sh
    source "$SCRIPT_DIR/stk_ui_lib.sh"
    set -u
fi

V="${STK_VERSION:?STK_VERSION no definida; carga stk_ui_lib.sh}"
stk_init "HASH4ME" "$V" "VERIFICADOR DE DESCARGAS"

# Uso interno: FZF pide la cabecera en caliente con bg-transform-header.
if [[ "${BASH_SOURCE[0]}" == "$0" ]] && [ "${1:-}" = "--stk-header" ]; then
    stk_header
    exit 0
fi

# --- BITÁCORA CENTRALIZADA ---
LOG_FILE="/var/log/stk_mantenimiento.log"
if [ ! -w "$LOG_FILE" ] && [ ! -w "$(dirname "$LOG_FILE" 2>/dev/null)" ]; then
    LOG_FILE="${HOME:-/tmp}/.local/state/stk/stk_mantenimiento.log"
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
fi
LOG_INFO="INFO"
LOG_WARN="WARN"
LOG_ERR="ERROR"

h4me_registrar_log() {
    local nivel="${1:-INFO}" mensaje="${2:-}" fecha
    fecha=$(date '+%Y-%m-%d %H:%M:%S')
    printf '[%s] [%s] [%s] - [HASH4ME] %s\n' \
        "$fecha" "$nivel" "${SUDO_USER:-${USER:-root}}" "$mensaje" >> "$LOG_FILE" 2>/dev/null || true
}

# --- UTILIDADES DE UI ---
h4me_ok()     { pintar "$VERDE_BRILLANTE" "  ✅ $1"; }
h4me_error()  { pintar "$ROJO_BRILLANTE" "  ❌ $1"; }
h4me_aviso()  { pintar "$AMARILLO_BRILLANTE" "  ⚠️  $1"; }
h4me_info()   { pintar "$CIAN_BRILLANTE" "  ℹ️  $1"; }

h4me_tamano_humano() {
    local bytes="${1:-0}"
    if command -v numfmt >/dev/null 2>&1 && [[ "$bytes" =~ ^[0-9]+$ ]]; then
        numfmt --to=iec --suffix=B "$bytes" 2>/dev/null || printf '%s B' "$bytes"
    elif [[ "$bytes" =~ ^[0-9]+$ ]]; then
        awk -v b="$bytes" 'BEGIN{ u="B"; if(b>=1024){b/=1024;u="KiB"} if(b>=1024){b/=1024;u="MiB"} if(b>=1024){b/=1024;u="GiB"} printf "%.1f %s", b, u }'
    else
        printf 'N/D'
    fi
}

# --- DETECCIÓN Y PARSEO DE HASHES ---

# Devuelve el algoritmo según la longitud del hex, o 1 si no es válido.
h4me_algoritmo_por_longitud() {
    local hex="${1,,}"
    [[ "$hex" =~ ^[0-9a-f]+$ ]] || return 1
    case ${#hex} in
        32)  printf 'md5' ;;
        40)  printf 'sha1' ;;
        56)  printf 'sha224' ;;
        64)  printf 'sha256' ;;
        96)  printf 'sha384' ;;
        128) printf 'sha512' ;;
        *)   return 1 ;;
    esac
}

# Orden de preferencia si se pegan varios algoritmos a la vez.
h4me_algoritmo_fuerte() {
    local a mejor="" prioridad=0 p
    for a in "$@"; do
        case "$a" in
            sha512)  p=6 ;;
            sha384)  p=5 ;;
            sha256)  p=4 ;;
            sha224)  p=3 ;;
            sha1)    p=2 ;;
            md5)     p=1 ;;
            *)       continue ;;
        esac
        if [ "$p" -gt "$prioridad" ]; then
            prioridad=$p
            mejor="$a"
        fi
    done
    [ -n "$mejor" ] && printf '%s' "$mejor"
}

# Extrae hashes hexadecimales válidos de cualquier formato habitual:
#   e3b0c442... | sha256: e3b0c442... | SHA256 (archivo) = e3b0c442...
#   e3b0c442...  archivo.iso | contenido de un fichero .sha256 multilínea
# Nunca se evalúa ni se ejecuta el texto; solo se tokeniza.
h4me_extraer_hashes() {
    local texto="$1"
    printf '%s\n' "$texto" | tr '[:upper:]' '[:lower:]' | tr -d '\r' | awk '
        function valido(s, n) {
            n = length(s)
            return (n == 32 || n == 40 || n == 56 || n == 64 || n == 96 || n == 128) && s ~ /^[0-9a-f]+$/
        }
        {
            gsub(/[()=:*]/, " ", $0)
            for (i = 1; i <= NF; i++) {
                if (valido($i) && !visto[$i]++) print $i
            }
        }'
}

# --- CÁLCULO DE HASH ---

# Imprime solo el hex en minúsculas. Devuelve 1 si falla o no hay herramienta.
h4me_calcular_hash() {
    local archivo="$1" algoritmo="${2:-sha256}" salida campo
    case "$algoritmo" in
        md5|sha1|sha224|sha256|sha384|sha512) ;;
        *) return 1 ;;
    esac
    [ -f "$archivo" ] && [ -r "$archivo" ] || return 1
    if command -v "${algoritmo}sum" >/dev/null 2>&1; then
        salida=$("${algoritmo}sum" -- "$archivo" 2>/dev/null) || return 1
        campo=${salida%% *}
    elif command -v shasum >/dev/null 2>&1; then
        salida=$(shasum -a "${algoritmo#sha}" -- "$archivo" 2>/dev/null) || return 1
        campo=${salida%% *}
    elif command -v openssl >/dev/null 2>&1; then
        salida=$(openssl dgst "-${algoritmo}" "$archivo" 2>/dev/null) || return 1
        campo=${salida##* }
    else
        return 1
    fi
    [[ "${campo,,}" =~ ^[0-9a-f]+$ ]] || return 1
    printf '%s' "${campo,,}"
}

# Variante interactiva: muestra barra de progreso si hay TTY y pv/dd disponibles.
h4me_calcular_con_progreso() {
    local archivo="$1" algoritmo="$2" tamano salida=""
    tamano=$(stat -c '%s' -- "$archivo" 2>/dev/null || printf '0')
    # El aviso va a stderr para no contaminar el hex devuelto por stdout.
    h4me_info "Calculando ${algoritmo^^} de $(basename -- "$archivo") ($(h4me_tamano_humano "$tamano"))..." >&2

    if [ -t 1 ] && : </dev/tty 2>/dev/null && command -v "${algoritmo}sum" >/dev/null 2>&1; then
        if command -v pv >/dev/null 2>&1; then
            salida=$(pv -pterb -s "$tamano" "$archivo" 2>/dev/tty | "${algoritmo}sum" 2>/dev/null)
        elif command -v dd >/dev/null 2>&1; then
            salida=$(dd if="$archivo" bs=4M status=progress 2>/dev/tty | "${algoritmo}sum" 2>/dev/null)
        fi
    fi

    if [ -z "$salida" ]; then
        salida=$("${algoritmo}sum" -- "$archivo" 2>/dev/null) || h4me_calcular_hash "$archivo" "$algoritmo" || return 1
    fi
    printf '%s' "${salida%% *}"
}

# --- PORTAPAPELES (opcional, degrada silenciosamente) ---

h4me_portapapeles_leer() {
    local cmd='if command -v wl-paste >/dev/null 2>&1 && [ -n "${WAYLAND_DISPLAY:-}" ]; then wl-paste 2>/dev/null; elif command -v xclip >/dev/null 2>&1; then xclip -o -selection clipboard 2>/dev/null; elif command -v xsel >/dev/null 2>&1; then xsel -ob 2>/dev/null; fi'
    local texto="" user="${SUDO_USER:-}" uid homedir
    if [ -n "$user" ] && [ "$user" != "${USER:-root}" ] && command -v runuser >/dev/null 2>&1; then
        uid=$(id -u "$user" 2>/dev/null) || return 1
        homedir=$(getent passwd "$user" 2>/dev/null | cut -d: -f6) || return 1
        texto=$(runuser -u "$user" -- env \
            DISPLAY="${DISPLAY:-:0}" \
            XAUTHORITY="${XAUTHORITY:-$homedir/.Xauthority}" \
            XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}" \
            WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" \
            bash -c "$cmd" 2>/dev/null | head -c 65536)
    else
        texto=$(bash -c "$cmd" 2>/dev/null | head -c 65536)
    fi
    [ -n "$texto" ] || return 1
    printf '%s' "$texto"
}

# --- SELECCIÓN DE ARCHIVO ---

h4me_listar_recientes() {
    local dirs=() d
    for d in "${HOME:-}/Descargas" "${HOME:-}/Downloads" "${HOME:-}" "${PWD:-}"; do
        [ -n "$d" ] && [ -d "$d" ] || continue
        case " ${dirs[*]:-} " in *" $d "*) continue ;; esac
        dirs+=("$d")
    done
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "${USER:-root}" ]; then
        local homedir
        homedir=$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)
        for d in "$homedir/Descargas" "$homedir/Downloads"; do
            [ -n "$homedir" ] && [ -d "$d" ] || continue
            case " ${dirs[*]:-} " in *" $d "*) continue ;; esac
            dirs+=("$d")
        done
    fi
    [ ${#dirs[@]} -gt 0 ] || return 0
    find "${dirs[@]}" -maxdepth 1 -type f ! -path '*/.*' -printf '%T@\t%s\t%p\n' 2>/dev/null \
        | sort -rn | head -n 200 | cut -f2,3
}

h4me_listar_recursivo() {
    local base="${1:-${HOME:-}}"
    find "$base" -xdev -type f ! -path '*/.*' -printf '%T@\t%s\t%p\n' 2>/dev/null \
        | sort -rn | head -n 300 | cut -f2,3
}

# Construye el menú numerado y devuelve la ruta elegida (o 1 si cancela).
h4me_elegir_archivo() {
    local -a rutas=() lineas=() items=()
    local tamano ruta sel rc idx extra
    local preview='bash -c '\''ls -lh -- "$1" 2>/dev/null; file -- "$1" 2>/dev/null'\'' _ {3..}'

    while IFS=$'\t' read -r tamano ruta; do
        [ -n "$ruta" ] && [ -f "$ruta" ] || continue
        rutas+=("$ruta")
        lineas+=("$(h4me_tamano_humano "$tamano")  $ruta")
    done < <(h4me_listar_recientes)

    if [ ${#rutas[@]} -eq 0 ]; then
        h4me_aviso "No se encontraron archivos recientes en Descargas/Downloads/\$HOME." >&2
    else
        for idx in "${!rutas[@]}"; do
            items+=("$((idx + 1)). ${lineas[$idx]}")
        done
    fi
    extra=${#items[@]}
    items+=("$((extra + 1)). ✏️  Escribir ruta manualmente")
    items+=("$((extra + 2)). 🔎 Buscar recursivamente en \$HOME")
    items+=("$((extra + 3)). ↩ Volver")

    # Toda la UI va a stderr: stdout devuelve únicamente la ruta elegida.
    stk_limpiar >&2
    stk_header >&2
    pintar "$AMARILLO" "  Selecciona el archivo descargado para comprobar su integridad" >&2
    echo "" >&2
    sel=$(printf '%s\n' "${items[@]}" | stk_fzf_ejecutar "Seleccione" "" "HASH4ME" \
        --ansi --height=~85% --layout=reverse --no-sort --border=rounded \
        --border-label=" SELECCIONAR ARCHIVO " --prompt="➤ Archivo: " \
        --color="$FZF_COLORES" --preview="$preview" --preview-window="right:40%:wrap")
    rc=$?
    if [ "$rc" -ne 0 ] || [[ "$sel" == *"Volver"* ]] || [[ ! "$sel" =~ ^([0-9]+)\. ]]; then
        return 1
    fi
    idx=${BASH_REMATCH[1]}
    if [ "$idx" -ge 1 ] && [ "$idx" -le "${#rutas[@]}" ]; then
        printf '%s' "${rutas[$((idx - 1))]}"
        return 0
    fi

    case "$idx" in
        "$((extra + 1))")
            printf '%b' "${AMARILLO}➤ Ruta del archivo (Enter=cancelar): ${RESET}" >&2
            IFS= read -r ruta </dev/tty || ruta=""
            [ -n "$ruta" ] && printf '%s' "$ruta" && return 0
            return 1
            ;;
        "$((extra + 2))")
            local -a rutas_rec=() items_rec=()
            while IFS=$'\t' read -r tamano ruta; do
                [ -n "$ruta" ] && [ -f "$ruta" ] || continue
                rutas_rec+=("$ruta")
                items_rec+=("$(( ${#rutas_rec[@]} )). $(h4me_tamano_humano "$tamano")  $ruta")
            done < <(h4me_listar_recursivo "${HOME:-}")
            if [ ${#rutas_rec[@]} -eq 0 ]; then
                h4me_error "No hay archivos para mostrar." >&2
                return 1
            fi
            items_rec+=("$(( ${#rutas_rec[@]} + 1 )). ↩ Volver")
            sel=$(printf '%s\n' "${items_rec[@]}" | stk_fzf_ejecutar "Seleccione" "" "HASH4ME" \
                --ansi --height=~85% --layout=reverse --no-sort --border=rounded \
                --border-label=" BUSCAR EN \$HOME " --prompt="➤ Archivo: " \
                --color="$FZF_COLORES" --preview="$preview" --preview-window="right:40%:wrap")
            rc=$?
            if [ "$rc" -ne 0 ] || [[ "$sel" == *"Volver"* ]] || [[ ! "$sel" =~ ^([0-9]+)\. ]]; then
                return 1
            fi
            idx=${BASH_REMATCH[1]}
            if [ "$idx" -ge 1 ] && [ "$idx" -le "${#rutas_rec[@]}" ]; then
                printf '%s' "${rutas_rec[$((idx - 1))]}"
                return 0
            fi
            return 1
            ;;
        *) return 1 ;;
    esac
}

# --- PRESENTACIÓN VISUAL ---

h4me_ancho() {
    local ancho
    ancho=$(stk_detectar_columnas)
    [[ "$ancho" =~ ^[0-9]+$ ]] || ancho=80
    [ "$ancho" -gt 100 ] && ancho=100
    printf '%s' "$ancho"
}

h4me_fechas() {
    stat -c '%y' -- "$1" 2>/dev/null | cut -d'.' -f1 || printf 'N/D'
}

h4me_duracion() {
    awk -v s="${1:-0}" 'BEGIN { printf "%.1f s", s }'
}

# Imprime el hex en bloques legibles y coloreados, ajustados al ancho del terminal.
h4me_formatear_hex() {
    local hex="$1" chunk="$2" color="${3:-$CIAN_BRILLANTE}" resto parte
    resto="$hex"
    while [ -n "$resto" ]; do
        parte=${resto:0:chunk}
        resto=${resto:chunk}
        printf '   %b%b%b\n' "$color" "$parte" "$RESET"
    done
}

# Línea de marcas alineada: '·' verde si coincide, '^' rojo si difiere.
h4me_linea_marcas() {
    local a="$1" b="$2" i marca color="" actual="" run="" salida=""
    for (( i = 0; i < ${#a}; i++ )); do
        if [ "${a:i:1}" = "${b:i:1}" ]; then
            marca='·'; color="$VERDE"
        else
            marca='^'; color="$ROJO_BRILLANTE"
        fi
        if [ "$color" != "$actual" ]; then
            [ -n "$actual" ] && salida+="${actual}${run}${RESET}"
            actual="$color"; run="$marca"
        else
            run+="$marca"
        fi
    done
    [ -n "$actual" ] && salida+="${actual}${run}${RESET}"
    printf '%b' "$salida"
}

h4me_formatear_marcas() {
    local a="$1" b="$2" chunk="$3" off
    for (( off = 0; off < ${#a}; off += chunk )); do
        printf '   %s\n' "$(h4me_linea_marcas "${a:off:chunk}" "${b:off:chunk}")"
    done
}

# Número de caracteres iguales en la misma posición (solo longitudes iguales).
h4me_contar_iguales() {
    local a="$1" b="$2" i iguales=0
    [ "${#a}" = "${#b}" ] || { printf '0'; return 1; }
    for (( i = 0; i < ${#a}; i++ )); do
        [ "${a:i:1}" = "${b:i:1}" ] && iguales=$((iguales + 1))
    done
    printf '%d' "$iguales"
}

# Barra visual de coincidencia + resumen de caracteres iguales.
h4me_barra_coincidencia() {
    local iguales="$1" total="$2" pct llenas vacias barra="" i
    [ "$total" -gt 0 ] || total=1
    pct=$(( iguales * 100 / total ))
    llenas=$(( pct / 5 ))
    vacias=$(( 20 - llenas ))
    for (( i = 0; i < llenas; i++ )); do barra+='█'; done
    for (( i = 0; i < vacias; i++ )); do barra+='░'; done
    if [ "$iguales" = "$total" ]; then
        printf '   %b%s%b  %d%% · %d/%d caracteres idénticos\n' "$VERDE" "$barra" "$RESET" "$pct" "$iguales" "$total"
    else
        printf '   %b%s%b  %d%% · %d/%d caracteres idénticos\n' "$ROJO" "$barra" "$RESET" "$pct" "$iguales" "$total"
        h4me_aviso "Cualquier carácter distinto invalida el archivo; no hay coincidencia parcial."
    fi
}

# Tarjeta que muestra el hash calculado en cuanto se elige el archivo.
h4me_panel_calculado() {
    local archivo="$1" algoritmo="$2" calculado="$3" segundos="$4"
    local ancho chunk
    ancho=$(h4me_ancho)
    chunk=64
    [ $((chunk + 6)) -gt "$ancho" ] && chunk=$((ancho - 6))
    [ "$chunk" -lt 16 ] && chunk=16
    echo ""
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
    pintar "$AZUL_BRILLANTE" "  🔎 HASH CALCULADO · ${algoritmo^^}"
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
    printf '  %-11s %s\n' "Archivo:" "$(basename -- "$archivo")"
    printf '  %-11s %s\n' "Tamaño:" "$(h4me_tamano_humano "$(stat -c '%s' -- "$archivo" 2>/dev/null || printf '0')") · $(h4me_fechas "$archivo")"
    printf '  %-11s %s\n' "Tiempo:" "$(h4me_duracion "$segundos")"
    pintar "$AZUL_OSCURO" "  $(stk_repetir '─' "$ancho")"
    printf '  %s (%d caracteres hex):\n' "${algoritmo^^}" "${#calculado}"
    h4me_formatear_hex "$calculado" "$chunk" "$CIAN_BRILLANTE"
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
}

# Panel comparativo completo: metadatos, ambos hashes, marcas, barra y veredicto.
h4me_panel_comparacion() {
    local archivo="$1" algoritmo="$2" calculado="$3" esperados="$4" origen="$5" segundos="$6"
    local ancho chunk principal otras iguales fecha
    ancho=$(h4me_ancho)
    chunk=64
    [ $((chunk + 6)) -gt "$ancho" ] && chunk=$((ancho - 6))
    [ "$chunk" -lt 16 ] && chunk=16
    fecha=$(h4me_fechas "$archivo")
    principal=$(printf '%s\n' "$esperados" | grep -v '^$' | head -n 1)
    otras=$(printf '%s\n' "$esperados" | grep -v '^$' | tail -n +2 | grep -c '^')
    echo ""
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
    pintar "$AZUL_BRILLANTE" "  🔐 COMPARACIÓN DE HASH · ${algoritmo^^}"
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
    printf '  %-11s %s\n' "Archivo:" "$(basename -- "$archivo")"
    printf '  %-11s %s\n' "Ruta:" "$(stk_recortar "$archivo" "$((ancho - 15))")"
    printf '  %-11s %s\n' "Tamaño:" "$(h4me_tamano_humano "$(stat -c '%s' -- "$archivo" 2>/dev/null || printf '0')") · Modificado: $fecha"
    printf '  %-11s %s\n' "Algoritmo:" "${algoritmo^^} (${#calculado} caracteres hex)"
    printf '  %-11s %s\n' "Esperado:" "$origen$( [ "${otras:-0}" -gt 0 ] && printf ' · %s hash(es) más comparados' "$otras" )"
    pintar "$AZUL_OSCURO" "  $(stk_repetir '─' "$ancho")"
    printf '  %s\n' "  CALCULADO:"
    h4me_formatear_hex "$calculado" "$chunk" "$CIAN_BRILLANTE"
    printf '  %s\n' "  ESPERADO:"
    h4me_formatear_hex "$principal" "$chunk" "$AMARILLO_BRILLANTE"
    if [ "${#calculado}" = "${#principal}" ]; then
        pintar "$AZUL_OSCURO" "  $(stk_repetir '─' "$ancho")"
        printf '  %s\n' "  COMPARACIÓN CARÁCTER A CARÁCTER (· igual / ^ distinto):"
        h4me_formatear_marcas "$calculado" "$principal" "$chunk"
        iguales=$(h4me_contar_iguales "$calculado" "$principal")
        h4me_barra_coincidencia "$iguales" "${#calculado}"
    fi
    pintar "$CIAN" "  $(stk_repetir '━' "$ancho")"
}

# --- COMPARACIÓN Y VEREDICTO ---

# Compara el hash calculado con todos los esperados del mismo algoritmo.
# Devuelve 0 si coincide alguno, 1 si no coincide o hay error.
h4me_comparar() {
    local archivo="$1" calculado="$2" algoritmo="$3" esperados="$4"
    local esperado coincide=false saltados=0

    while IFS= read -r esperado; do
        [ -n "$esperado" ] || continue
        if [ "$(h4me_algoritmo_por_longitud "$esperado")" != "$algoritmo" ]; then
            saltados=$((saltados + 1))
            continue
        fi
        if [ "${esperado,,}" = "${calculado,,}" ]; then
            coincide=true
        fi
    done <<< "$esperados"

    [ "$saltados" -gt 0 ] && h4me_aviso "$saltados hash(es) de otro algoritmo ignorados."
    case "$algoritmo" in
        md5|sha1) h4me_aviso "${algoritmo^^} solo garantiza integridad básica; usa SHA256/SHA512 si el sitio los ofrece." ;;
    esac

    if [ "$coincide" = true ]; then
        h4me_ok "COINCIDE · el archivo es íntegro"
        h4me_registrar_log "$LOG_INFO" "Verificación OK (${algoritmo^^}) de $(basename -- "$archivo")"
        return 0
    fi
    h4me_error "NO COINCIDE · el hash no coincide con el archivo (no lo instales)"
    h4me_registrar_log "$LOG_WARN" "Verificación FALLIDA (${algoritmo^^}) de $(basename -- "$archivo")"
    return 1
}

# Algoritmo más fuerte entre una lista de hashes (SHA512 > ... > MD5).
h4me_algoritmo_de_lista() {
    local hashes="$1" h a
    local -a algs=()
    while IFS= read -r h; do
        a=$(h4me_algoritmo_por_longitud "$h") && algs+=("$a")
    done <<< "$hashes"
    [ ${#algs[@]} -gt 0 ] || return 1
    h4me_algoritmo_fuerte "${algs[@]}"
}

# Verificación completa de un archivo. Si se pasa el hash esperado, modo directo
# sin preguntas (útil desde terminal/scripts: 0 = coincide, 1 = no coincide).
h4me_verificar() {
    local archivo="$1" esperado_arg="${2:-}" hashes="" clipboard="" clip_hashes=""
    local algoritmo="" algoritmo_ini="" calculado="" usar="" respuesta="" origen=""
    local inicio fin segundos rc=0

    if [ ! -f "$archivo" ] || [ ! -r "$archivo" ]; then
        h4me_error "Archivo no encontrado o ilegible: $archivo"
        h4me_registrar_log "$LOG_ERR" "Archivo ilegible: $archivo"
        return 1
    fi

    inicio=$(date +%s)
    if [ -n "$esperado_arg" ]; then
        hashes=$(h4me_extraer_hashes "$esperado_arg")
        [ -n "$hashes" ] || { h4me_error "El hash indicado no tiene un formato válido."; return 1; }
        origen="argumento"
        algoritmo=$(h4me_algoritmo_de_lista "$hashes")
    elif [ -t 0 ] && : </dev/tty 2>/dev/null; then
        clipboard=$(h4me_portapapeles_leer 2>/dev/null)
        [ -n "$clipboard" ] && clip_hashes=$(h4me_extraer_hashes "$clipboard")
        algoritmo=$(h4me_algoritmo_de_lista "$clip_hashes")
        [ -n "$algoritmo" ] || algoritmo="sha256"
    else
        # Sin TTY ni hash esperado: actúa como calculadora de SHA256.
        calculado=$(h4me_calcular_hash "$archivo" sha256) || { h4me_error "No se pudo calcular el hash."; return 1; }
        printf '%s  %s\n' "$calculado" "$archivo"
        return 0
    fi

    algoritmo_ini="$algoritmo"
    calculado=$(h4me_calcular_con_progreso "$archivo" "$algoritmo_ini") || {
        h4me_error "No se pudo calcular ${algoritmo_ini^^}; comprueba que exista ${algoritmo_ini}sum, shasum u openssl."
        return 1
    }
    fin=$(date +%s)
    segundos=$((fin - inicio))
    [ -z "$esperado_arg" ] && h4me_panel_calculado "$archivo" "$algoritmo_ini" "$calculado" "$segundos"

    if [ -z "$esperado_arg" ]; then
        if [ -n "$clip_hashes" ]; then
            h4me_info "Hash detectado en el portapapeles ($(h4me_algoritmo_de_lista "$clip_hashes" | tr '[:lower:]' '[:upper:]'))."
            printf '%b' "${AMARILLO}➤ ¿Usar el hash del portapapeles? [S/n]: ${RESET}" >&2
            IFS= read -r respuesta </dev/tty || respuesta=""
            case "${respuesta,,}" in
                ''|s|si|sí) hashes="$clip_hashes"; origen="portapapeles" ;;
            esac
        fi
        if [ -z "$hashes" ]; then
            printf '%b' "${AMARILLO}➤ Pega el hash esperado (Enter=cancelar): ${RESET}" >&2
            IFS= read -r respuesta </dev/tty || respuesta=""
            [ -z "$respuesta" ] && { h4me_aviso "Cancelado."; return 1; }
            hashes=$(h4me_extraer_hashes "$respuesta")
            [ -n "$hashes" ] || { h4me_error "No se reconoció ningún hash válido (MD5/SHA1/SHA224/SHA256/SHA384/SHA512)."; return 1; }
            origen="pegado a mano"
        fi
        algoritmo=$(h4me_algoritmo_de_lista "$hashes")
        [ -n "$algoritmo" ] || { h4me_error "No se pudo determinar el algoritmo."; return 1; }
        if [ "$algoritmo" != "$algoritmo_ini" ]; then
            inicio=$(date +%s)
            calculado=$(h4me_calcular_con_progreso "$archivo" "$algoritmo") || {
                h4me_error "No se pudo calcular ${algoritmo^^}; comprueba que exista ${algoritmo}sum, shasum u openssl."
                return 1
            }
            fin=$(date +%s)
            segundos=$((fin - inicio))
        fi
    fi

    h4me_panel_comparacion "$archivo" "$algoritmo" "$calculado" "$hashes" "$origen" "$segundos"
    h4me_comparar "$archivo" "$calculado" "$algoritmo" "$hashes"
    rc=$?
    echo ""
    return "$rc"
}

menu_hash4me() {
    while true; do
        archivo=$(h4me_elegir_archivo) || return 0
        h4me_verificar "$archivo"
        stk_volver_menu "Presione Enter para volver al menú..."
    done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    stk_caps_init
    if [ $# -ge 1 ]; then
        h4me_verificar "$1" "${2:-}"
        exit $?
    fi
    menu_hash4me
    stk_salir "HASH4ME"
fi
