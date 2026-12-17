#!/usr/bin/env bash

# ==============================================================================
# LOCALSCAN4ME - Local Network Dashboard
# ==============================================================================
# Dashboard avanzado de la red local: descubre todas las redes IPv4 activas,
# separa físicas y virtuales, muestra interfaces, gateway/DNS y un inventario
# unificado de hosts con MAC y fabricante, con vista de resumen y topología.
# Solo lectura. La auditoría de seguridad con Nmap vive en LOCALNMAP4ME.
# Se ejecuta solo (bash localscan4me.sh) o desde STK.
# ==============================================================================

DESCRIPCION="Local Network Dashboard: inventario y visualización avanzada de redes"
AUTOR="DanSanMar"

set -Eeuo pipefail
IFS=$'\n\t'
umask 077

# --- BIBLIOTECA DE CABECERAS STK (paleta, menús FZF y salida) ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
STK_HEADER="$SCRIPT_DIR/stk_header.sh"
if [ ! -f "$STK_HEADER" ]; then
    STK_HEADER=$(find /home /root /usr/local -maxdepth 5 -name "stk_header.sh" 2>/dev/null | head -n 1)
fi
if [ -f "$STK_HEADER" ]; then
    # shellcheck source=stk_header.sh
    source "$STK_HEADER"
else
    echo "❌ No se encuentra $STK_HEADER. LOCALSCAN4ME no puede iniciarse." >&2
    exit 1
fi

if [ -r "$SCRIPT_DIR/stk_ui_lib.sh" ]; then
    set +u
    # shellcheck source=stk_ui_lib.sh
    source "$SCRIPT_DIR/stk_ui_lib.sh"
    set -u
fi

V="${STK_VERSION:?STK_VERSION no definida; carga stk_ui_lib.sh}"
ver="v ${V} · LOCALSCAN4ME"
STK_MODULO="LOCALSCAN4ME"
stk_init "LOCALSCAN4ME" "$V" "LOCAL NETWORK DASHBOARD"

# Uso interno: FZF pide la cabecera en caliente con bg-transform-header.
if [[ "${BASH_SOURCE[0]}" == "$0" ]] && [ "${1:-}" = "--stk-header" ]; then
    stk_header
    exit 0
fi

# --- LOG CENTRALIZADO ---
LOG_FILE="/var/log/stk_mantenimiento.log"
LOG_INFO="INFO"
LOG_WARN="WARN"
LOG_ERR="ERROR"

registrar_log() {
    local NIVEL="${1:-INFO}" MENSAJE="${2:-}" FECHA
    [ -w "$LOG_FILE" ] || return 0
    FECHA=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$FECHA] [$NIVEL] [${SUDO_USER:-${USER:-$(id -un 2>/dev/null)}}] - [LOCALSCAN4ME] $MENSAJE" >> "$LOG_FILE" 2>/dev/null || true
}

if [ ! -f "$LOG_FILE" ]; then
    umask 027
    touch "$LOG_FILE" 2>/dev/null || true
    chmod 640 "$LOG_FILE" 2>/dev/null || true
fi

# --- DETECCIÓN DEL GESTOR DE PAQUETES (dependencias bajo pregunta) ---
Package=""
OS_ID="unknown"
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS_ID="${ID:-unknown}"
fi

case "$OS_ID" in
    debian|ubuntu|linuxmint|pop|kali|raspbian) Package="apt" ;;
    fedora|rhel|centos|rocky|almalinux)        Package="dnf" ;;
    arch|manjaro|endeavouros|garuda)           Package="pacman" ;;
    opensuse*|suse)                            Package="zypper" ;;
    *)
        if command -v apt &>/dev/null;    then Package="apt"
        elif command -v dnf &>/dev/null;  then Package="dnf"
        elif command -v pacman &>/dev/null; then Package="pacman"
        elif command -v zypper &>/dev/null; then Package="zypper"
        else Package="unknown"; fi
        ;;
esac

INMUTABLE=false
if [ -f /run/ostree-booted ] && command -v rpm-ostree &>/dev/null; then
    INMUTABLE=true
    [ "$Package" = "unknown" ] && Package="dnf"
fi

# --- TEMPORALES ---
WORKDIR=$(mktemp -d /tmp/localscan4me_XXXXXX)
chmod 700 "$WORKDIR"
HOSTS_FILE="$WORKDIR/hosts_cache.txt"
: > "$HOSTS_FILE"

cleanup() { [ -d "$WORKDIR" ] && rm -rf "$WORKDIR"; }
trap cleanup EXIT

# --- ESTADO ---
REDES_DISPONIBLES=()   # "iface|CIDR"
REDES_ELEGIDAS=()      # "iface|CIDR"
TARGET_IP=""
TARGET_RED=""
MODO_DIRECTO=false     # true = ver un host concreto sin inventariar la red completa

# ---------- UTILIDADES ----------
unir() { local IFS=' '; printf '%s' "$*"; }
seccion()  { echo ""; pintar "$MAGENTA" "── $1 ──"; }
aviso()    { pintar "$AMARILLO_BRILLANTE" "  ⚠️  $1"; }
ok()       { pintar "$VERDE_BRILLANTE" "  ✔ $1"; }
pausa()    { stk_volver_menu "Presione Enter para continuar..."; }

# Confirmación s/N a través del selector único de STK (con fallback textual).
confirmar() {
    local pregunta="${1:-¿Continuar?}" choice
    choice=$(printf "1. Sí\n2. No" | stk_fzf simple "$pregunta" "Selecciona una opción") || return 1
    [ "${choice%%.*}" = "1" ]
}

# --- VALIDACIÓN Y CÁLCULO DE REDES ---
validar_cidr() {
    local cidr="$1" ip pref o
    [[ "$cidr" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$ ]] || return 1
    ip="${cidr%/*}"
    pref="${cidr#*/}"
    (( 10#$pref >= 0 && 10#$pref <= 32 )) || return 1
    local IFS='.'
    for o in $ip; do
        (( 10#$o >= 0 && 10#$o <= 255 )) || return 1
    done
    return 0
}

ip_a_int() {
    local IFS=. a b c d
    [[ "${1:-}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    read -r a b c d <<< "$1" || return 1
    printf '%s' "$(( (10#$a << 24) + (10#$b << 16) + (10#$c << 8) + 10#$d ))"
}

# ¿La red $1 (CIDR) contiene a la red/host $2 (CIDR)?
cidr_contiene() {
    local base="$1" sub="$2" bip bpref sip spref bint sint mask
    bip="${base%/*}"; bpref="${base#*/}"
    sip="${sub%/*}";  spref="${sub#*/}"
    [[ "$bpref" =~ ^[0-9]+$ && "$spref" =~ ^[0-9]+$ ]] || return 1
    [ "$spref" -lt "$bpref" ] && return 1
    bint=$(ip_a_int "$bip") || return 1
    sint=$(ip_a_int "$sip") || return 1
    mask=$(( (0xFFFFFFFF << (32 - bpref)) & 0xFFFFFFFF ))
    [ $(( bint & mask )) -eq $(( sint & mask )) ]
}

# Número aproximado de direcciones de un CIDR (para avisar de barridos largos).
cidr_hosts() {
    local pref="${1##*/}"
    [[ "$pref" =~ ^[0-9]+$ ]] || { echo 0; return; }
    [ "$pref" -ge 31 ] && { echo 1; return; }
    echo $(( 2 ** (32 - pref) ))
}

es_iface_virtual() {
    case "${1:-}" in
        docker*|br-*|virbr*|veth*|vmnet*|vboxnet*|tailscale*|tun*|tap*|wg*|zt*|podman*|cni*|flannel*|lxcbr*|lxdbr*) return 0 ;;
        *) return 1 ;;
    esac
}

iface_para_cidr() {
    local cidr="$1" e ifc icidr
    for e in "${REDES_DISPONIBLES[@]}"; do
        ifc="${e%%|*}"; icidr="${e#*|}"
        if cidr_contiene "$icidr" "$cidr" || cidr_contiene "$cidr" "$icidr"; then
            echo "$ifc"
            return 0
        fi
    done
    ifc=$(ip route get "${cidr%/*}" 2>/dev/null | awk '/dev/ {print $5; exit}') || ifc=""
    if [ -z "$ifc" ]; then
        ifc=$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}') || ifc=""
    fi
    echo "${ifc:-eth0}"
}

# nmap con reintento sin privilegios: -sS necesita CAP_NET_RAW; si falla, -sT.
# NMAP_MOSTRAR_ERR=true deja pasar stderr (progreso de --stats-every).
nmap_ejecutar() {
    local errf="$WORKDIR/nmap.err" rc=0
    local mostrar="${NMAP_MOSTRAR_ERR:-false}"
    local -a alt=()
    local a tiene_ss=false
    for a in "$@"; do
        [ "$a" = "-sS" ] && { tiene_ss=true; a="-sT"; }
        alt+=("$a")
    done

    if [ "$mostrar" = true ]; then
        nmap "$@" || rc=$?
    else
        : > "$errf"
        nmap "$@" 2>"$errf" || rc=$?
    fi

    if [ "$rc" -ne 0 ] && [ "$tiene_ss" = true ]; then
        rc=0
        if [ "$mostrar" = true ]; then
            nmap "${alt[@]}" || rc=$?
        else
            nmap "${alt[@]}" 2>>"$errf" || rc=$?
        fi
    fi

    if [ "$rc" -ne 0 ] && [ "$mostrar" != true ]; then
        sed 's/^/  [nmap] /' "$errf" >&2 || true
    fi
    return "$rc"
}

actualizar_extra() {
    local redes_txt="N/D" pkg_mostrar="${Package:-N/A}" e total=0
    local -a cidrs=()
    for e in "${REDES_ELEGIDAS[@]}"; do cidrs+=("${e#*|}"); done
    if [ ${#cidrs[@]} -gt 2 ]; then
        redes_txt="${#cidrs[@]} redes seleccionadas"
    elif [ ${#cidrs[@]} -gt 0 ]; then
        redes_txt=$(unir "${cidrs[@]}")
    fi
    [ "$INMUTABLE" = true ] && pkg_mostrar="rpm-ostree"
    if [ "$MODO_DIRECTO" = true ] && [ -n "$TARGET_IP" ]; then
        redes_txt="host $TARGET_IP"
    fi
    [ -f "$HOSTS_FILE" ] && total=$(wc -l < "$HOSTS_FILE" | tr -d ' ')
    STK_EXTRA="${VERDE}Vista:${RESET} ${AZUL}Local Network Dashboard${RESET} | ${CIAN}Red:${RESET} ${BLANCO}${redes_txt}${RESET} | ${CIAN}Hosts:${RESET} ${BLANCO}${total:-0}${RESET} | ${CIAN}Pkg:${RESET} ${AZUL}${pkg_mostrar}${RESET}"
}

# Logo compartido: se usa como header de FZF (con refresco vivo) y, en modo
# textual (sin fzf), se imprime una sola vez por menú en la salida de error.
logo_texto() {
    actualizar_extra
    stk_header
}

MENU_TEXTO=""
header_refresco() {
    local logo
    logo=$(logo_texto)
    # %b para la línea de aviso: las variables de color guardan '\e', que
    # printf '%s' dejaría literal delante del texto.
    printf '%s\n%b\n%s' "$logo" \
        "${AMARILLO}   Uso exclusivo en redes propias o autorizadas. Solo lectura.${RESET}" \
        "$MENU_TEXTO"
}

salir() {
    registrar_log "$LOG_INFO" "Dashboard finalizado - localscan4me v$V"
    exit 0
}
trap salir INT TERM

check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${ROJO_BRILLANTE}⚠️ Error: este script requiere privilegios de root.${RESET}"
        echo -e "${AMARILLO}Prueba con: sudo $0${RESET}"
        exit 1
    fi
}

instalar_fzf_binario() {
    local archivo_arch tmp_dir url
    case "$(uname -m)" in
        x86_64) archivo_arch="linux_amd64" ;;
        aarch64|arm64) archivo_arch="linux_arm64" ;;
        *) return 1 ;;
    esac
    command -v curl >/dev/null 2>&1 || return 1
    url=$(curl -fsSL "https://api.github.com/repos/junegunn/fzf/releases/latest" 2>/dev/null \
        | grep "browser_download_url" | grep -i "${archivo_arch}.tar.gz" | head -n 1 \
        | cut -d '"' -f 4) || true
    [ -z "$url" ] && return 1
    tmp_dir=$(mktemp -d) || return 1
    if curl -fsSL "$url" -o "$tmp_dir/fzf.tar.gz" 2>/dev/null \
        && tar -xzf "$tmp_dir/fzf.tar.gz" -C "$tmp_dir" fzf 2>/dev/null; then
        install -m 0755 "$tmp_dir/fzf" /usr/local/bin/fzf
        rm -rf "$tmp_dir"
        return 0
    fi
    rm -rf "$tmp_dir"
    return 1
}

instalar_dependencias() {
    local paquetes=("$@") capa=() p
    registrar_log "$LOG_INFO" "Instalación de dependencias solicitada: $(unir "${paquetes[@]}")"

    if [ "$INMUTABLE" = true ]; then
        if command -v rpm-ostree >/dev/null 2>&1; then
            rpm-ostree refresh-md >/dev/null 2>&1 || true
            for p in "${paquetes[@]}"; do
                [ "$p" = "fzf" ] || capa+=("$p")
            done
            if [ ${#capa[@]} -gt 0 ]; then
                if rpm-ostree install --idempotent --allow-inactive --apply-live "${capa[@]}"; then
                    registrar_log "$LOG_INFO" "Dependencias aplicadas en vivo: $(unir "${capa[@]}")"
                elif rpm-ostree install --idempotent --allow-inactive "${capa[@]}"; then
                    aviso "Los paquetes quedaron preparados: reinicia para usarlos."
                    registrar_log "$LOG_INFO" "Dependencias preparadas (reinicio pendiente): $(unir "${capa[@]}")"
                else
                    registrar_log "$LOG_ERR" "Fallo al instalar dependencias: $(unir "${capa[@]}")"
                fi
            fi
        fi
        if ! command -v fzf >/dev/null 2>&1; then
            instalar_fzf_binario || registrar_log "$LOG_ERR" "No se pudo instalar el binario estático de fzf"
        fi
        hash -r 2>/dev/null || true
        return 0
    fi

    echo -e "${AZUL}🔄 Actualizando repositorios ($Package)...${RESET}"
    case "$Package" in
        apt)    apt update -y -qq || true; apt install -y "${paquetes[@]}" ;;
        dnf)    dnf install -y "${paquetes[@]}" ;;
        pacman) pacman -S --needed --noconfirm "${paquetes[@]}" ;;
        zypper) zypper refresh >/dev/null 2>&1 || true; zypper install -y "${paquetes[@]}" ;;
        *)
            echo -e "${ROJO}❌ No se detectó un gestor de paquetes compatible.${RESET}"
            return 1
            ;;
    esac
    hash -r 2>/dev/null || true
}

# Comprueba herramientas y pregunta antes de instalar lo que falte.
# El dashboard solo necesita utilidades básicas; arp-scan (inventario ARP),
# nmap (fallback -sn) y fzf (menús) son opcionales. La auditoría con Nmap
# y su instalación viven en LOCALNMAP4ME.
check_tools() {
    local requeridas=()
    local opcionales=(arp-scan nmap fzf)
    local basicas=(ip awk sed grep mktemp)
    local faltantes=() opc_faltantes=() restantes=() t
    for t in "${requeridas[@]}" "${basicas[@]}"; do
        command -v "$t" >/dev/null 2>&1 || faltantes+=("$t")
    done
    for t in "${opcionales[@]}"; do
        command -v "$t" >/dev/null 2>&1 || opc_faltantes+=("$t")
    done
    if [ ${#faltantes[@]} -eq 0 ] && [ ${#opc_faltantes[@]} -eq 0 ]; then
        return 0
    fi

    seccion "DEPENDENCIAS FALTANTES"
    [ ${#faltantes[@]} -gt 0 ] && echo -e "${AMARILLO}  Obligatorias: ${BLANCO}$(unir "${faltantes[@]}")${RESET}"
    [ ${#opc_faltantes[@]} -gt 0 ] && echo -e "${CIAN}  Recomendadas: ${BLANCO}$(unir "${opc_faltantes[@]}")${RESET}"
    echo -e "${CIAN}  arp-scan acelera el inventario; nmap sirve como respaldo y fzf mejora los menús.${RESET}"
    echo ""
    if confirmar "¿Deseas instalar las dependencias faltantes ahora?"; then
        instalar_dependencias "${faltantes[@]}" "${opc_faltantes[@]}" || true
    else
        registrar_log "$LOG_WARN" "Instalación de dependencias cancelada: $(unir "${faltantes[@]}" "${opc_faltantes[@]}")"
        if [ ${#faltantes[@]} -gt 0 ]; then
            aviso "Sin las dependencias obligatorias no se puede continuar."
            return 1
        fi
    fi

    for t in "${faltantes[@]}"; do
        command -v "$t" >/dev/null 2>&1 || restantes+=("$t")
    done
    if [ ${#restantes[@]} -gt 0 ]; then
        echo -e "${ROJO_BRILLANTE}❌ Siguen faltando: $(unir "${restantes[@]}")${RESET}"
        registrar_log "$LOG_ERR" "Dependencias no disponibles tras el intento: $(unir "${restantes[@]}")"
        return 1
    fi
    local sin_opc=()
    for t in "${opc_faltantes[@]}"; do
        command -v "$t" >/dev/null 2>&1 || sin_opc+=("$t")
    done
    if [ ${#sin_opc[@]} -gt 0 ]; then
        aviso "Se continúa sin: $(unir "${sin_opc[@]}")."
        registrar_log "$LOG_WARN" "Dependencias opcionales ausentes: $(unir "${sin_opc[@]}")"
    else
        ok "Dependencias disponibles."
    fi
    return 0
}

stk_dash_localscan4me() {
    local total=0 redes=0 entrada
    [ -f "$HOSTS_FILE" ] && total=$(wc -l < "$HOSTS_FILE" | tr -d ' ')
    for entrada in "${REDES_DISPONIBLES[@]}"; do redes=$((redes + 1)); done
    echo -e "  ${AMARILLO}Redes:${RESET} ${AZUL}${redes:-0}${RESET}  ${AMARILLO}Hosts:${RESET} ${AZUL}${total:-0}${RESET}  ${AMARILLO}Vista:${RESET} ${AZUL}Local Network Dashboard${RESET}"
    echo -e "  \e[2m↑↓ mover  Enter ok  Esc volver  S+↑/↓ preview\e[0m"
}

stk_preview_localscan4me() {
    echo "Seleccione una red para ver su inventario y detalle de interfaces."
}
PREVIEW_LOCALSCAN4ME="$(declare -f stk_preview_localscan4me); stk_preview_localscan4me \"\$1\""

fzf_estilo() {
    stk_fzf modulo "$1" "${2:-}" "$PREVIEW_LOCALSCAN4ME"
}

# Menú FZF con el logo de STK como header (y refresco en caliente).
fzf_con_logo() {
    local prompt="$1" titulo="$2" texto="$3"; shift 3
    local header
    local -a extra=()
    MENU_TEXTO="$texto"
    header=$(header_refresco)
    [ "${STK_FZF_FLAG_BORDER_LABEL:-false}" = true ] && extra+=(--border-label=" System Tool Kit ")
    STK_HEADER_REFRESH_CMD=(header_refresco)
    # Sin fzf o sin TTY el menú es textual y no muestra cabecera: se imprime
    # aquí una sola vez (por stderr, fuera del pipe de las opciones).
    if [ "${STK_CAP_TTY:-false}" != true ] || [ "${STK_FZF_DISPONIBLE:-false}" != true ]; then
        printf '%s\n' "$header" >&2
    fi
    stk_fzf_ejecutar "$prompt" "$header" "System Tool Kit" \
        --ansi --layout=reverse --no-sort --border=rounded \
        --prompt="➤ $prompt: " \
        --header="$header" \
        --color="$FZF_COLORES" "${extra[@]}" "$@"
}

# ---------- DESCUBRIR Y ELEGIR REDES ----------
descubrir_redes() {
    REDES_DISPONIBLES=()
    local iface cidr entrada vistos_default="" e
    declare -A visto=() visto_cidr=()

    vistos_default=$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}') || true

    while IFS=' ' read -r iface cidr; do
        [ -z "$iface" ] && continue
        [[ "$iface" == lo ]] && continue
        [ -z "$cidr" ] && continue
        [[ -n "${visto[$iface]:-}" ]] && continue
        visto[$iface]=1
        REDES_DISPONIBLES+=("$iface|$cidr")
    done <<< "$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2, $4}')"

    # La interfaz por defecto va primero; luego el resto.
    if [ -n "$vistos_default" ] && [ ${#REDES_DISPONIBLES[@]} -gt 1 ]; then
        local ordenada=()
        for e in "${REDES_DISPONIBLES[@]}"; do
            [ "${e%%|*}" = "$vistos_default" ] && ordenada+=("$e")
        done
        for e in "${REDES_DISPONIBLES[@]}"; do
            [ "${e%%|*}" != "$vistos_default" ] && ordenada+=("$e")
        done
        REDES_DISPONIBLES=("${ordenada[@]}")
    fi

    # Deduplicar por CIDR (una misma subred puede aparecer en dos interfaces).
    local -a final=()
    for e in "${REDES_DISPONIBLES[@]}"; do
        cidr="${e#*|}"
        [[ -n "${visto_cidr[$cidr]:-}" ]] && continue
        visto_cidr[$cidr]=1
        final+=("$e")
    done
    REDES_DISPONIBLES=("${final[@]}")

    if [ ${#REDES_DISPONIBLES[@]} -eq 0 ]; then
        echo -e "${ROJO_BRILLANTE}❌ No se detectaron redes IPv4 activas.${RESET}"
        registrar_log "$LOG_ERR" "No se detectaron redes IPv4 activas"
        exit 1
    fi
    return 0
}

bytes_human() {
    local b="${1:-0}"
    [ "$b" = "—" ] && { echo "—"; return; }
    awk -v b="$b" 'BEGIN {
        if (b >= 1073741824) printf "%.1f GiB", b/1073741824;
        else if (b >= 1048576) printf "%.1f MiB", b/1048576;
        else if (b >= 1024) printf "%.1f KiB", b/1024;
        else printf "%s B", b;
    }'
}

# Panel de red avanzado: interfaces, tráfico, gateway/DNS y estado del inventario.
panel_red() {
    local entrada iface cidr mac estado rx tx ssid gw dns ruta total=0
    seccion "PANEL DE RED"
    echo ""
    printf '  %b%-14s %-19s %-18s %-11s %s%b\n' "$AMARILLO" "INTERFAZ" "RED" "MAC" "ESTADO" "RX/TX" "$RESET"
    for entrada in "${REDES_DISPONIBLES[@]}"; do
        iface="${entrada%%|*}"; cidr="${entrada#*|}"
        mac=$(cat "/sys/class/net/$iface/address" 2>/dev/null || echo "—")
        estado=$(cat "/sys/class/net/$iface/operstate" 2>/dev/null || echo "—")
        rx=$(cat "/sys/class/net/$iface/statistics/rx_bytes" 2>/dev/null || echo "—")
        tx=$(cat "/sys/class/net/$iface/statistics/tx_bytes" 2>/dev/null || echo "—")
        rx=$(bytes_human "$rx"); tx=$(bytes_human "$tx")
        if es_iface_virtual "$iface"; then
            printf '  %b%-14s %-19s %-18s %-11s %s/%s (virtual)%b\n' "$CIAN" "$iface" "$cidr" "$mac" "$estado" "$rx" "$tx" "$RESET"
        else
            printf '  %b%-14s %-19s %-18s %-11s %s/%s%b\n' "$VERDE" "$iface" "$cidr" "$mac" "$estado" "$rx" "$tx" "$RESET"
        fi
        if command -v iwgetid >/dev/null 2>&1; then
            ssid=$(iwgetid -r "$iface" 2>/dev/null || true)
            [ -n "$ssid" ] && echo -e "      ${AZUL}Wi-Fi:${RESET} $ssid"
        fi
    done
    echo ""
    gw=$(ip route show default 2>/dev/null | awk '/default/ {print $3" ("$5")"; exit}') || gw=""
    dns=$(awk '/^nameserver/ {printf "%s ", $2}' /etc/resolv.conf 2>/dev/null) || dns=""
    ruta=$(ip route get 1.1.1.1 2>/dev/null | head -n 1) || ruta=""
    echo -e "  ${AMARILLO}Gateway:${RESET}      ${BLANCO}${gw:-N/D}${RESET}"
    echo -e "  ${AMARILLO}DNS:${RESET}          ${BLANCO}${dns:-N/D}${RESET}"
    echo -e "  ${AMARILLO}Ruta externa:${RESET} ${BLANCO}${ruta:-sin ruta}${RESET}"
    [ -f "$HOSTS_FILE" ] && total=$(wc -l < "$HOSTS_FILE" | tr -d ' ')
    echo -e "  ${AMARILLO}Inventario:${RESET}   ${AZUL}${total:-0} hosts${RESET} en ${AZUL}${#REDES_DISPONIBLES[@]} redes detectadas${RESET}"
    echo ""
}

seleccionar_red() {
    local opciones=() entrada iface cidr i=3 elegida num manual host_op actualizar_op salir_op iface_manual
    local -a fisicas=()
    local total_hosts=0 h e
    MODO_DIRECTO=false

    for entrada in "${REDES_DISPONIBLES[@]}"; do
        es_iface_virtual "${entrada%%|*}" || fisicas+=("$entrada")
    done
    [ ${#fisicas[@]} -gt 0 ] || fisicas=("${REDES_DISPONIBLES[@]}")

    actualizar_extra
    echo -e "${AZUL}Seleccione la red a visualizar:${RESET}"

    opciones+=("1. Redes físicas detectadas (${#fisicas[@]})")
    opciones+=("2. Todas las redes, incluidas virtuales (${#REDES_DISPONIBLES[@]})")
    for entrada in "${REDES_DISPONIBLES[@]}"; do
        iface="${entrada%%|*}"
        cidr="${entrada#*|}"
        if es_iface_virtual "$iface"; then
            opciones+=("$i. $iface  —  $cidr  [virtual]")
        else
            opciones+=("$i. $iface  —  $cidr")
        fi
        i=$((i + 1))
    done
    manual=$i
    opciones+=("$i. Introducir red manualmente (CIDR)")
    host_op=$((i + 1))
    opciones+=("$host_op. Ver un host/IP concreto (sin inventario de red)")
    actualizar_op=$((i + 2))
    opciones+=("$actualizar_op. Actualizar redes detectadas")
    salir_op=$((i + 3))
    opciones+=("$salir_op. Salir del dashboard")

    elegida=$(printf '%s\n' "${opciones[@]}" \
        | fzf_con_logo "Red" "REDES LOCALES DISPONIBLES" \
            "Elige red, 'Todas', CIDR manual o un host concreto" \
            --height=50%) || true
    [[ -z "$elegida" ]] && salir

    num="${elegida%%.*}"
    REDES_ELEGIDAS=()
    case "$num" in
        1) REDES_ELEGIDAS=("${fisicas[@]}") ;;
        2) REDES_ELEGIDAS=("${REDES_DISPONIBLES[@]}") ;;
        "$manual")
            read -r -p "  CIDR (ej. 192.168.10.0/24): " cidr || cidr=""
            if ! validar_cidr "$cidr"; then
                aviso "CIDR no válido. Formato esperado: 192.168.10.0/24 (octetos 0-255, prefijo 0-32)."
                return 1
            fi
            iface_manual=$(iface_para_cidr "$cidr")
            ok "Interfaz asociada: $iface_manual"
            REDES_ELEGIDAS=("$iface_manual|$cidr")
            ;;
        "$host_op")
            read -r -p "  IP del host (ej. 192.168.1.50): " TARGET_IP || TARGET_IP=""
            if ! validar_cidr "$TARGET_IP/32"; then
                aviso "IP no válida. Formato esperado: 192.168.1.50"
                TARGET_IP=""
                return 1
            fi
            MODO_DIRECTO=true
            TARGET_RED="—"
            for e in "${REDES_DISPONIBLES[@]}"; do
                if cidr_contiene "${e#*|}" "$TARGET_IP/32"; then
                    TARGET_RED="$e"
                    REDES_ELEGIDAS=("$e")
                    break
                fi
            done
            ok "Objetivo directo: $TARGET_IP"
            ;;
        "$actualizar_op")
            descubrir_redes
            ok "Redes detectadas actualizadas."
            return 1
            ;;
        "$salir_op") salir ;;
        *)
            [[ "$num" =~ ^[0-9]+$ ]] || return 1
            entrada="${REDES_DISPONIBLES[$((num - 3))]:-}"
            [ -n "$entrada" ] || return 1
            REDES_ELEGIDAS=("$entrada")
            ;;
    esac

    # Aviso y confirmación si el inventario va a cubrir demasiadas direcciones.
    if [ "$MODO_DIRECTO" != true ]; then
        for entrada in "${REDES_ELEGIDAS[@]}"; do
            h=$(cidr_hosts "${entrada#*|}")
            total_hosts=$((total_hosts + h))
        done
    fi
    if [ "$MODO_DIRECTO" != true ] && [ "$total_hosts" -gt 4096 ]; then
        echo ""
        aviso "El inventario cubrirá ~$total_hosts direcciones y puede tardar mucho."
        echo -e "${CIAN}  Sugerencia: elige una red concreta o un CIDR más pequeño.${RESET}"
        confirmar "¿Continuar de todos modos?" || return 1
    fi

    actualizar_extra
    if [ "$MODO_DIRECTO" = true ]; then
        registrar_log "$LOG_INFO" "Vista directa de host: $TARGET_IP"
    else
        registrar_log "$LOG_INFO" "Red(es) seleccionada(s): $(unir "${REDES_ELEGIDAS[@]}")"
    fi
    return 0
}

# ---------- INVENTARIO DE TODAS LAS REDES ELEGIDAS ----------
registrar_host() {
    local ip="$1" mac="${2:-}" vendor="${3:-}" red="$4" nombre="${5:-}"
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 0
    [[ -n "${HOSTS_VISTOS[$ip]:-}" ]] && return 0
    HOSTS_VISTOS[$ip]=1
    # El formato interno usa '|' como separador: se neutraliza en los campos.
    mac="${mac//|//}"
    vendor="${vendor//|//}"
    red="${red//|//}"
    nombre="${nombre//|//}"
    printf '%s|%s|%s|%s|%s\n' "$ip" "${mac:-—}" "${vendor:-Desconocido}" "$red" "${nombre:-—}" >> "$HOSTS_FILE"
}

reconocimiento_inicial() {
    declare -gA HOSTS_VISTOS=()
    local entrada iface cidr salida ip mac vendor nombre linea total antes redes_ok=0
    local hosts_red tmo

    # Inventario limpio en cada pasada: evita mezclar hosts de redes anteriores.
    : > "$HOSTS_FILE"

    seccion "INVENTARIO DE RED"
    for entrada in "${REDES_ELEGIDAS[@]}"; do
        iface="${entrada%%|*}"
        cidr="${entrada#*|}"
        antes=$(wc -l < "$HOSTS_FILE" | tr -d ' ')
        hosts_red=$(cidr_hosts "$cidr")
        echo -e "${AZUL}➜${RESET} Reconociendo ${BLANCO}$cidr${RESET} (${iface}) ..."

        salida=""
        # ARP solo tiene sentido en redes L2 con más de una dirección.
        if [ "$hosts_red" -gt 1 ] && command -v arp-scan >/dev/null 2>&1; then
            tmo=$(( hosts_red > 4096 ? 600 : 120 ))
            if command -v timeout >/dev/null 2>&1; then
                salida=$(timeout "$tmo" arp-scan --interface="$iface" --retry=1 "$cidr" 2>/dev/null) || salida=""
            else
                salida=$(arp-scan --interface="$iface" --retry=1 "$cidr" 2>/dev/null) || salida=""
            fi
        fi
        if ! grep -q '^[0-9]' <<< "$salida"; then
            salida=$(nmap_ejecutar -Pn -sn "$cidr" 2>/dev/null) || salida=""
        fi

        # Formato arp-scan: IP  TAB  MAC  TAB  Fabricante
        while IFS=$'\t' read -r ip mac vendor; do
            registrar_host "$ip" "$mac" "$vendor" "$cidr" ""
        done <<< "$(grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' <<< "$salida")"

        # Formato nmap -sn (fallback): report + MAC Address (si existe).
        ip=""; mac=""; vendor=""; nombre=""
        while IFS= read -r linea; do
            if [[ "$linea" == "Nmap scan report for"* ]]; then
                # Host anterior sin MAC (red enrutada, VPN, /32): registrarlo igual.
                [ -n "$ip" ] && registrar_host "$ip" "" "" "$cidr" "$nombre"
                nombre=$(sed -n 's/^Nmap scan report for \([^ ]*\) (\([0-9.]*\)).*/\1/p' <<< "$linea")
                ip=$(sed -n 's/.*(\([0-9.]*\)).*/\1/p' <<< "$linea")
                [ -z "$ip" ] && ip=$(awk '{print $NF}' <<< "$linea")
                [ "$nombre" = "$ip" ] && nombre=""
            elif [[ "$linea" == "MAC Address: "* ]]; then
                mac=$(awk '{print $3}' <<< "$linea")
                vendor=$(sed -n 's/.*(\(.*\)).*/\1/p' <<< "$linea")
                registrar_host "$ip" "$mac" "$vendor" "$cidr" "$nombre"
                ip=""; mac=""; vendor=""; nombre=""
            fi
        done <<< "$(grep -E 'Nmap scan report for|MAC Address:' <<< "$salida")"
        # Último host de la salida si no tenía línea MAC.
        [ -n "$ip" ] && registrar_host "$ip" "" "" "$cidr" "$nombre"

        if [ "$(wc -l < "$HOSTS_FILE" | tr -d ' ')" -gt "$antes" ]; then
            redes_ok=$((redes_ok + 1))
        fi
    done

    if [ ! -s "$HOSTS_FILE" ]; then
        echo -e "${ROJO_BRILLANTE}❌ No se encontraron hosts activos en las redes seleccionadas.${RESET}"
        registrar_log "$LOG_WARN" "Inventario sin hosts en $(unir "${REDES_ELEGIDAS[@]}")"
        return 1
    fi

    total=$(wc -l < "$HOSTS_FILE" | tr -d ' ')
    ok "Dispositivos detectados: $total  |  Redes con hosts: $redes_ok"
    registrar_log "$LOG_INFO" "Inventario completado: $total dispositivos en $(unir "${REDES_ELEGIDAS[@]}")"
    resumen_inventario
    return 0
}

resumen_inventario() {
    local ip mac vendor red nombre cant
    declare -A POR_RED=() POR_VENDOR=()
    echo ""
    echo -e "${CIAN}┌───────────────────────── RESUMEN DEL INVENTARIO ─────────────────────────┐${RESET}"
    while IFS='|' read -r ip mac vendor red nombre; do
        POR_RED[$red]=$(( ${POR_RED[$red]:-0} + 1 ))
        POR_VENDOR[$vendor]=$(( ${POR_VENDOR[$vendor]:-0} + 1 ))
    done < "$HOSTS_FILE"
    for red in "${!POR_RED[@]}"; do
        printf '  %b  %-24s %s hosts\n' "${AZUL}●${RESET}" "$red" "${POR_RED[$red]}"
    done
    echo -e "${CIAN}└──────────────────────────────────────────────────────────────────────────┘${RESET}"
    echo ""
    pintar "$AMARILLO_BRILLANTE" "  Fabricantes más habituales:"
    for vendor in "${!POR_VENDOR[@]}"; do
        cant=${POR_VENDOR[$vendor]}
        [ "$cant" -lt 2 ] && continue
        printf '%s\t%s\n' "$cant" "$vendor"
    done | sort -rn | head -8 | while IFS=$'\t' read -r cant vendor; do
        printf '    %-42s %s\n' "$vendor" "$cant"
    done || true

    echo ""
    pintar "$CIAN_BRILLANTE" "  Topología de red (hasta 12 hosts por red):"
    local actual="" n=0
    while IFS='|' read -r ip mac vendor red nombre; do
        if [ "$red" != "$actual" ]; then
            actual="$red"
            n=0
            printf '    %b● %s%b\n' "$AZUL" "$red" "$RESET"
        fi
        [ "$n" -ge 12 ] && continue
        printf '       %-16s %-18s %s\n' "$ip" "$mac" "$vendor"
        n=$((n + 1))
    done < "$HOSTS_FILE"
    pausa
}

# ---------- SELECCIONAR HOST ----------
seleccionar_host() {
    local seleccion ip mac vendor red nombre
    seleccion=$(awk -F'|' '{printf "%s | %s | %s | %s | %s\n", $1, $2, $3, $4, $5}' "$HOSTS_FILE" \
        | fzf_con_logo "Host" "INVENTARIO DE DISPOSITIVOS" \
            "ESC: volver a redes · Busca por IP, MAC o fabricante" \
            --height=50%) || true
    [[ -z "$seleccion" ]] && return 1

    IFS='|' read -r ip mac vendor red nombre <<< "${seleccion// | /|}"
    TARGET_IP="$ip"
    TARGET_RED="$red"
    registrar_log "$LOG_INFO" "Host seleccionado: $TARGET_IP ($vendor) en $TARGET_RED"
    return 0
}

# ---------- DETALLE DE HOST ----------
ver_detalle_host() {
    local datos ip mac vendor red nombre iface
    datos=$(grep -F "$TARGET_IP|" "$HOSTS_FILE" | head -n 1) || datos=""
    IFS='|' read -r ip mac vendor red nombre <<< "$datos"
    mac="${mac:-—}"; vendor="${vendor:-Desconocido}"; nombre="${nombre:-—}"
    iface=$(iface_para_cidr "${TARGET_RED#*|}")

    echo ""
    pintar "$CIAN_BRILLANTE" "  ── DETALLE DEL DISPOSITIVO ──"
    echo -e "  ${AMARILLO}IP:${RESET}         ${BLANCO}$ip${RESET}"
    echo -e "  ${AMARILLO}MAC:${RESET}        ${BLANCO}$mac${RESET}"
    echo -e "  ${AMARILLO}Fabricante:${RESET} ${BLANCO}$vendor${RESET}"
    echo -e "  ${AMARILLO}Nombre:${RESET}      ${BLANCO}$nombre${RESET}"
    echo -e "  ${AMARILLO}Red:${RESET}         ${BLANCO}${TARGET_RED#*|}${RESET}"
    echo -e "  ${AMARILLO}Interfaz:${RESET}    ${BLANCO}${iface:-N/D}${RESET}"
    registrar_log "$LOG_INFO" "Detalle mostrado: $ip ($vendor)"
    pausa
}

# ---------- BUCLE PRINCIPAL ----------
main() {
    check_root
    if ! check_tools; then
        registrar_log "$LOG_ERR" "Abortado: dependencias no disponibles"
        exit 1
    fi
    # Inicializar una sola vez: los submenús se ejecutan en subshell y heredarán
    # el estado, evitando repetir avisos de compatibilidad en cada menú.
    stk_caps_init
    # fzf antiguo: el wrapper avisaría en cada submenú; ya se informó al iniciar.
    STK_AVISOS_VISTOS[fzf_flags_antiguos]=1
    descubrir_redes

    while true; do
        stk_limpiar
        mostrar_logo
        panel_red
        if ! seleccionar_red; then
            continue
        fi

        # Host concreto: se inventaría solo ese objetivo y se muestra su detalle.
        if [ "$MODO_DIRECTO" = true ]; then
            if reconocimiento_inicial; then
                ver_detalle_host
            fi
            MODO_DIRECTO=false
            continue
        fi

        if ! reconocimiento_inicial; then
            continue
        fi
        # ESC en el inventario vuelve al panel de redes; si se elige un host,
        # se muestra su ficha y se regresa al inventario.
        while true; do
            if ! seleccionar_host; then
                break
            fi
            ver_detalle_host
        done
    done
}

registrar_log "$LOG_INFO" "Local Network Dashboard iniciado - localscan4me v$V"

# Permite `source localscan4me.sh` en pruebas sin lanzar el dashboard.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
