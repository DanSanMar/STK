#!/bin/bash

# ==============================================================================
# stk_dashboard_lib.sh - dashboard del menú principal de STK
# Carga: desde stk.sh (tras stk_ui_lib.sh y STK_TMP_DIR). No ejecuta nada sola.
# Depende en runtime de: carga_sistema, memoria_ram, temperatura_maxima,
# uso_disco_raiz, comprobar_firewall, comprobar_salida_internet y de las
# variables de color/globals de STK.
# ==============================================================================

# --- CONFIGURACIÓN ---
DASH_REFRESCO="${DASH_REFRESCO:-15}"         # Caché de métricas dinámicas (s)
DASH_SEG_REFRESCO="${DASH_SEG_REFRESCO:-180}" # Caché del bloque de seguridad (s)
DASH_UPDATE_TTL_OK="${DASH_UPDATE_TTL_OK:-3600}"         # 60 min si todo ok
DASH_UPDATE_TTL_PENDING="${DASH_UPDATE_TTL_PENDING:-300}" # 5 min si hay pendiente
DASH_UPDATE_TTL_ND="${DASH_UPDATE_TTL_ND:-900}"           # 15 min si no se pudo determinar
: "${STK_TMP_DIR:=${TMPDIR:-/tmp}}"
LOGO_DASH_CACHE="${LOGO_DASH_CACHE:-$STK_TMP_DIR/dashboard_${UID:-0}}"
LOGO_SEG_CACHE="${LOGO_SEG_CACHE:-$STK_TMP_DIR/seguridad_${UID:-0}}"
LOGO_UPDATE_CACHE="${LOGO_UPDATE_CACHE:-$STK_TMP_DIR/update_${UID:-0}}"

# Datos de sistema: reutilizar globals si existen; fallback seguro.
: "${KERNEL_STK:=$(uname -r 2>/dev/null || echo "N/D")}"
: "${HOST_STK:=$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo "Desconocido")}"
: "${SO_STK:=$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-${ID:-Desconocido}}")}"

# --- FORMATO / HELPERS ---

_metrica_color() {
    local valor="$1" sufijo="$2" aviso="$3" critico="$4"
    local color icono

    if [[ ! "$valor" =~ ^[0-9]+$ ]]; then
        printf '%sN/D%s' "${AZUL}" "${RESET}"
        return
    fi

    if [ "$valor" -gt "$critico" ]; then
        color="${ROJO_BRILLANTE}"
        icono="${ROJO_BRILLANTE}⚠${RESET}"
    elif [ "$valor" -gt "$aviso" ]; then
        color="${AMARILLO_BRILLANTE}"
        icono="${AMARILLO_BRILLANTE}⚠${RESET}"
    else
        color="${VERDE_BRILLANTE}"
        icono=""
    fi

    if [ -n "$icono" ]; then
        printf '%s%s%s %s' "$color" "$valor" "$sufijo" "$icono"
    else
        printf '%s%s%s%s' "$color" "$valor" "$sufijo" "$RESET"
    fi
}

uptime_legible() {
    local seg
    read -r seg _ < /proc/uptime 2>/dev/null
    [[ "$seg" =~ ^[0-9]+ ]] || { echo "N/D"; return; }
    seg=${seg%.*}
    local d=$((seg / 86400)) h=$(((seg % 86400) / 3600)) m=$(((seg % 3600) / 60))
    if [ "$d" -gt 0 ]; then
        echo "${d}d ${h}h"
    elif [ "$h" -gt 0 ]; then
        echo "${h}h ${m}m"
    else
        echo "${m}m"
    fi
}

uso_disco_raiz() {
    # El nombre se conserva por compatibilidad, pero se mide la ruta devuelta
    # por stk_ruta_disco: en sistemas inmutables '/' es de solo lectura y df
    # siempre reporta 100 %, aunque los datos estén en otra partición.
    local uso
    uso=$(df -P "$(stk_ruta_disco)" 2>/dev/null | awk 'NR == 2 {gsub(/%/, "", $5); print $5}')
    [[ "$uso" =~ ^[0-9]+$ ]] && echo "$uso" || echo "N/D"
}

# --- COLECTORES / LÍNEAS ---

mostrar_dashboard_rapido() {
    local carga ram_txt ram_pct disco temp

    carga=$(carga_sistema)
    ram_txt=$(memoria_ram)
    disco=$(uso_disco_raiz)
    temp=$(temperatura_maxima)

    # memoria_ram devuelve "X.Y/Z.Y GB (P%)"; nos quedamos con el porcentaje.
    ram_pct=$(printf '%s' "$ram_txt" | sed -n 's/.*(\([0-9][0-9]*\)%).*/\1/p')
    [[ "$ram_pct" =~ ^[0-9]+$ ]] || ram_pct="N/D"

    # Umbrales tipo dash4me:
    #   CPU/disco: verde <=60, naranja 61-85, rojo >85
    #   RAM:       verde <=65, naranja 66-85, rojo >85
    #   Temp:      verde <=75, naranja 76-85, rojo >85
    echo -e " ${AMARILLO}Carga: ${RESET}$(_metrica_color "$carga" '%' 60 85) ${AMARILLO}RAM:${RESET} $(_metrica_color "$ram_pct" '%' 65 85) ${AMARILLO}Disco:${RESET} $(_metrica_color "$disco" '%' 60 85) ${AMARILLO}Temp:${RESET} $(_metrica_color "$temp" '°C' 75 85)"
}

mostrar_dashboard_seguridad() {
    local ok="${VERDE_BRILLANTE}" bad="${ROJO_BRILLANTE}" nd="${AZUL}"
    local fallos fw ssh red

    # Servicios fallidos: solo ok en verde si están todos bien, ⚠ en rojo si no.
    if command -v systemctl &>/dev/null; then
        local salida_fallos n_fallos
        if salida_fallos=$(systemctl list-units --state=failed --no-legend --plain 2>/dev/null); then
            n_fallos=$(printf '%s\n' "$salida_fallos" | awk 'NF {n++} END {print n+0}')
            if [ "$n_fallos" -eq 0 ]; then
                fallos="${ok}ok${RESET}"
            else
                fallos="${bad}⚠ ${n_fallos} fallidos${RESET}"
            fi
        else
            fallos="${nd}N/D${RESET}"
        fi
    else
        fallos="${nd}N/D${RESET}"
    fi

    # Firewall: UFW, firewalld, nftables o iptables
    if comprobar_firewall; then
        fw="${ok}ok${RESET}"
    elif command -v ufw &>/dev/null || command -v firewall-cmd &>/dev/null \
        || command -v nft &>/dev/null || command -v iptables &>/dev/null; then
        fw="${bad}⚠${RESET}"
    else
        fw="${nd}N/D${RESET}"
    fi

    # SSH
    local ssh_activo=false
    if command -v systemctl &>/dev/null; then
        systemctl is-active --quiet ssh 2>/dev/null && ssh_activo=true
        systemctl is-active --quiet sshd 2>/dev/null && ssh_activo=true
    fi
    [ "$ssh_activo" = false ] && pgrep -x sshd >/dev/null 2>&1 && ssh_activo=true
    if [ "$ssh_activo" = true ]; then
        ssh="${ok}ok${RESET}"
    else
        ssh="${bad}⚠${RESET}"
    fi

    # Conexión: ruta por defecto + salida a Internet (misma comprobación que el menú de red)
    local hay_ruta=false
    if command -v ip &>/dev/null; then
        ip route 2>/dev/null | grep -q '^default' && hay_ruta=true
    elif command -v route &>/dev/null; then
        route -n 2>/dev/null | grep -q '^0\.0\.0\.0' && hay_ruta=true
    else
        hay_ruta=true
    fi

    if [ "$hay_ruta" = true ] && comprobar_salida_internet; then
        red="${ok}ok${RESET}"
    else
        red="${bad}⚠ sin red${RESET}"
    fi

    echo -e " ${AMARILLO}Servicios:${RESET} ${fallos}  ${AMARILLO}Firewall:${RESET} ${fw}  ${AMARILLO}SSH:${RESET} ${ssh}  ${AMARILLO}Red:${RESET} ${red}"
}

# --- UPDATE (async, TTL adaptativo) ---

_stk_reinicio_pendiente() {
    [ -f /run/reboot-required ] || [ -f /var/run/reboot-required ] && return 0

    local run_kernel latest_kernel
    run_kernel=$(uname -r 2>/dev/null)
    latest_kernel=$(ls -1 /boot/vmlinuz-* 2>/dev/null | sed 's#.*/vmlinuz-##' | grep -E '[0-9]' | sort -V | tail -n1)
    [ -n "$latest_kernel" ] && [ -n "$run_kernel" ] && [ "$latest_kernel" != "$run_kernel" ] && return 0

    return 1
}

_stk_updates_pendientes() {
    # Devuelve: número (0/N), o "nd" si no se puede determinar.
    local n

    if command -v apt-get >/dev/null 2>&1; then
        n=$(apt-get -s -o Debug::NoLocking=1 upgrade 2>/dev/null | awk '/^Inst /{c++} END{print c+0}')
        [[ "$n" =~ ^[0-9]+$ ]] && { echo "$n"; return; }
        echo "nd"; return
    fi

    if command -v dnf >/dev/null 2>&1; then
        dnf -q check-update --refresh=false >/dev/null 2>&1
        local rc=$?
        if [ "$rc" -eq 100 ]; then echo "1"; return; fi
        if [ "$rc" -eq 0 ]; then echo "0"; return; fi
        echo "nd"; return
    fi

    if command -v pacman >/dev/null 2>&1; then
        if command -v checkupdates >/dev/null 2>&1; then
            n=$(checkupdates 2>/dev/null | wc -l | awk '{print $1}')
        else
            n=$(pacman -Qu 2>/dev/null | wc -l | awk '{print $1}')
        fi
        [[ "$n" =~ ^[0-9]+$ ]] && { echo "$n"; return; }
        echo "nd"; return
    fi

    if command -v zypper >/dev/null 2>&1; then
        n=$(zypper --non-interactive -q lu 2>/dev/null | awk '/^v[[:space:]]*\|/{c++} END{print c+0}')
        [[ "$n" =~ ^[0-9]+$ ]] && { echo "$n"; return; }
        echo "nd"; return
    fi

    if command -v rpm-ostree >/dev/null 2>&1; then
        local pending
        pending=$(rpm-ostree status --json 2>/dev/null | awk -F: '/"pending-exit-77"[[:space:]]*:/{gsub(/[ ,]/,"",$2); print $2; exit}')
        case "$pending" in
            true)  echo "1"; return ;;
            false) echo "0"; return ;;
        esac
        echo "nd"; return
    fi

    echo "nd"
}

_stk_update_estado_calcular() {
    local reboot=false updates="nd" estado

    _stk_reinicio_pendiente && reboot=true
    updates=$(_stk_updates_pendientes)

    if [ "$reboot" = true ] && [[ "$updates" =~ ^[0-9]+$ ]] && [ "$updates" -gt 0 ]; then
        estado="warn-reboot-update"
    elif [ "$reboot" = true ]; then
        estado="warn-reboot"
    elif [[ "$updates" =~ ^[0-9]+$ ]] && [ "$updates" -gt 0 ]; then
        estado="warn-update"
    elif [ "$updates" = "0" ]; then
        estado="ok"
    else
        estado="nd"
    fi

    printf '%s\n' "$estado"
}

_stk_update_ttl_para_estado() {
    case "$1" in
        ok)            echo "$DASH_UPDATE_TTL_OK" ;;
        warn-reboot|warn-update|warn-reboot-update) echo "$DASH_UPDATE_TTL_PENDING" ;;
        *)             echo "$DASH_UPDATE_TTL_ND" ;;
    esac
}

_stk_update_label() {
    case "$1" in
        ok)                   printf '%sok%s' "${VERDE_BRILLANTE}" "${RESET}" ;;
        warn-update)          printf '%s⚠ actualiz.%s' "${AMARILLO_BRILLANTE}" "${RESET}" ;;
        warn-reboot)          printf '%s⚠ reinicio%s' "${AMARILLO_BRILLANTE}" "${RESET}" ;;
        warn-reboot-update)   printf '%s⚠ reinicio+actualiz.%s' "${AMARILLO_BRILLANTE}" "${RESET}" ;;
        nd|*)                 printf '%sN/D%s' "${AZUL}" "${RESET}" ;;
    esac
}

_cache_update_refrescar() {
    (
        local estado
        estado=$(_stk_update_estado_calcular)
        printf '%s\n' "$estado" > "${LOGO_UPDATE_CACHE}.tmp" 2>/dev/null &&
            mv -f "${LOGO_UPDATE_CACHE}.tmp" "$LOGO_UPDATE_CACHE" 2>/dev/null
        date +%s > "${LOGO_UPDATE_CACHE}.stamp" 2>/dev/null
    ) </dev/null >/dev/null 2>&1 &
}

stk_dashboard_update() {
    local estado="nd" ttl

    if [ -f "$LOGO_UPDATE_CACHE" ]; then
        estado=$(head -n 1 "$LOGO_UPDATE_CACHE" 2>/dev/null)
        [ -n "$estado" ] || estado="nd"
    fi

    ttl=$(_stk_update_ttl_para_estado "$estado")
    if [ "$estado" = "nd" ] || [ "$estado" = "?" ] || ! _cache_vigente "$LOGO_UPDATE_CACHE" "${LOGO_UPDATE_CACHE}.stamp" "$ttl"; then
        _cache_update_refrescar
    fi

    printf '%b' "$(_stk_update_label "$estado")"
}

# --- CACHÉ / COMPOSICIÓN ---

_cache_vigente() {
    local cache="$1" stamp="$2" ttl="$3"
    local ahora mtime=0
    ahora=$(date +%s 2>/dev/null)
    [[ "$ahora" =~ ^[0-9]+$ ]] || return 1
    [ -f "$stamp" ] && read -r mtime < "$stamp" 2>/dev/null
    [[ "$mtime" =~ ^[0-9]+$ ]] || mtime=0
    [ -f "$cache" ] && [ $((ahora - mtime)) -lt "$ttl" ]
}

_cache_guardar() {
    local cache="$1" stamp="$2" contenido="$3"
    printf '%s\n' "$contenido" > "${cache}.tmp" 2>/dev/null &&
        mv -f "${cache}.tmp" "$cache" 2>/dev/null
    date +%s > "$stamp" 2>/dev/null
}

_cache_seguridad_refrescar() {
    (
        local nueva
        nueva=$(mostrar_dashboard_seguridad)
        printf '%s\n' "$nueva" > "${LOGO_SEG_CACHE}.tmp" 2>/dev/null &&
            mv -f "${LOGO_SEG_CACHE}.tmp" "$LOGO_SEG_CACHE" 2>/dev/null
        date +%s > "${LOGO_SEG_CACHE}.stamp" 2>/dev/null
    ) </dev/null >/dev/null 2>&1 &
}

dashboard_cacheado() {
    local rapido seguridad update uptime_txt

    # Métricas dinámicas: baratas, se recalculan cada DASH_REFRESCO segundos.
    if _cache_vigente "$LOGO_DASH_CACHE" "${LOGO_DASH_CACHE}.stamp" "$DASH_REFRESCO"; then
        rapido=$(cat "$LOGO_DASH_CACHE" 2>/dev/null)
    else
        rapido=$(mostrar_dashboard_rapido)
        _cache_guardar "$LOGO_DASH_CACHE" "${LOGO_DASH_CACHE}.stamp" "$rapido"
    fi

    # Seguridad: cara. Se muestra la última copia y se refresca aparte.
    if [ -f "$LOGO_SEG_CACHE" ]; then
        seguridad=$(cat "$LOGO_SEG_CACHE" 2>/dev/null)
        if ! _cache_vigente "$LOGO_SEG_CACHE" "${LOGO_SEG_CACHE}.stamp" "$DASH_SEG_REFRESCO"; then
            _cache_seguridad_refrescar
        fi
    else
        seguridad=$(mostrar_dashboard_seguridad)
        _cache_guardar "$LOGO_SEG_CACHE" "${LOGO_SEG_CACHE}.stamp" "$seguridad"
    fi

    # Uptime en vivo (barato). Update en caché async con TTL adaptativo.
    uptime_txt="${AMARILLO}Uptime:${RESET} ${AZUL}$(uptime_legible)${RESET}"
    update="${AMARILLO}Update:${RESET} $(stk_dashboard_update)"

    printf '%s  %b\n%s  %b\n' "$rapido" "$uptime_txt" "$seguridad" "$update"
}

# Render completo del bloque de dashboard para el menú principal.
# Modos: compacto | medio | completo (por defecto).
stk_dashboard_render() {
    local modo="${1:-completo}"

    case "$modo" in
        compacto)
            dashboard_cacheado
            ;;
        medio)
            echo -e " ${AMARILLO}Host:${RESET} ${AZUL}${HOST_STK}${RESET}  ${AMARILLO}SO:${RESET} ${AZUL}${SO_STK}${RESET}"
            dashboard_cacheado
            ;;
        *)
            echo -e " ${AMARILLO}Host:${RESET} ${AZUL}${HOST_STK}${RESET}  ${AMARILLO}SO:${RESET} ${AZUL}${SO_STK}${RESET}  ${AMARILLO}Kernel:${RESET} ${AZUL}${KERNEL_STK}${RESET}"
            if [ "${IMMUTABLE:-false}" = true ]; then
                echo -e " ${AMARILLO}Entorno:${RESET} ${AZUL}Inmutable · rpm-ostree${RESET}"
            fi
            dashboard_cacheado
            ;;
    esac
}
