#!/usr/bin/env bash

# ==============================================================================
# LOCALNMAP4ME - Local Nmap Audit
# ==============================================================================
# Auditoría de seguridad de la red local con Nmap: descubrimiento de hosts,
# perfiles de exposición (identificación, chequeo rápido, servicios, router,
# TLS y completa), hallazgos en lenguaje claro e informes TXT/Markdown.
# Solo lectura y no destructivo. Solo en redes propias o autorizadas.
# Se ejecuta solo (bash localnmap4me.sh) o desde STK (menú Seguridad).
# nmap NO es dependencia global de STK: se instala bajo pregunta al abrir.
# ==============================================================================

DESCRIPCION="Local Nmap Audit: auditoría de seguridad de la red local con Nmap"
AUTOR="DanSanMar"

set -Eeuo pipefail
IFS=$'\n\t'
umask 077

# --- CAPA DE COMPATIBILIDAD Y UI DE STK ---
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
    echo "❌ No se encuentra $STK_HEADER. LOCALNMAP4ME no puede iniciarse." >&2
    exit 1
fi
if [ -r "$SCRIPT_DIR/stk_ui_lib.sh" ]; then
    set +u
    # shellcheck source=stk_ui_lib.sh
    source "$SCRIPT_DIR/stk_ui_lib.sh"
    set -u
fi

V="${STK_VERSION:?STK_VERSION no definida; carga stk_ui_lib.sh}"
STK_MODULO="LOCALNMAP4ME"
stk_init "LOCALNMAP4ME" "$V" "LOCAL NMAP AUDIT"

# Uso interno: FZF pide la cabecera en caliente con bg-transform-header.
if [[ "${BASH_SOURCE[0]}" == "$0" ]] && [ "${1:-}" = "--stk-header" ]; then
    stk_header
    exit 0
fi

# --- BITÁCORA CENTRALIZADA ---
LOG_FILE="/var/log/stk_mantenimiento.log"
LOG_INFO="INFO"
LOG_WARN="WARN"
LOG_ERR="ERROR"

registrar_log() {
    local nivel="${1:-INFO}" mensaje="${2:-}" fecha
    [ -w "$LOG_FILE" ] || return 0
    fecha=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$fecha] [$nivel] [${SUDO_USER:-${USER:-$(id -un 2>/dev/null)}}] - [LOCALNMAP4ME] $mensaje" >> "$LOG_FILE" 2>/dev/null || true
}

if [ ! -f "$LOG_FILE" ]; then
    umask 027
    touch "$LOG_FILE" 2>/dev/null || true
    chmod 640 "$LOG_FILE" 2>/dev/null || true
fi

# ---------- ESTADO GLOBAL ----------
REAL_USER=""
GRUPO_REAL=""
DESKTOP_PATH=""
WORKDIR=""
HOSTS_FILE=""
RESULTS_DIR=""
INTERFAZ=""
SUBRED=""
GATEWAY=""
LOCAL_IP=""
LAST_TARGET=""
LAST_RESULT_FILE=""
LAST_SUMMARY_FILE=""
LAST_SCAN_NAME=""
VERSION="6.0-local"
Package=""
IMMUTABLE=false
SALIENDO=false

# ---------- UTILIDAD / UI (contrato STK) ----------
unir()     { local IFS=' '; printf '%s' "$*"; }
seccion()  { echo ""; pintar "$MAGENTA" "── $1 ──"; }
aviso()    { pintar "$AMARILLO_BRILLANTE" "  ⚠️  $1"; }

log_info()    { pintar "$CIAN_BRILLANTE" "[i] $*"; }
log_ok()      { pintar "$VERDE_BRILLANTE" "[+] $*"; }
log_warn()    { pintar "$AMARILLO_BRILLANTE" "[!] $*"; }
log_error()   { pintar "$ROJO_BRILLANTE" "[x] $*"; }

pause_enter() { stk_volver_menu "Presione Enter para continuar..."; }

# Selector único de STK. Las opciones se pasan como argumentos (no por
# stdin) para que la selección se lea en el proceso principal: dentro de
# $(...) los traps están reseteados y Ctrl+C se quedaba "comido" por fzf.
SELECCION=""
FZF_CTRLC_FLAG="${TMPDIR:-/tmp}/localnmap4me_ctrlc_${UID:-0}_$$.flag"

elegir() {
    local prompt="$1" header="${2:-}" salida rc bind
    shift 2
    rm -f "$FZF_CTRLC_FLAG"
    # Ctrl+C deja una marca antes de abortar; ESC no la deja. Así se pueden
    # distinguir ambas cancelaciones aunque fzf devuelva 130 en los dos casos.
    bind="ctrl-c:execute(touch $(printf '%q' "$FZF_CTRLC_FLAG"))+abort"
    if salida=$(printf '%s\n' "$@" | stk_fzf_ejecutar "$prompt" "$header" "System Tool Kit" \
        --ansi --height=15 --reverse --border=rounded \
        --prompt="➤ $prompt: " --color="$FZF_COLORES" --bind="$bind"); then rc=0; else rc=$?; fi
    SELECCION="$salida"
    if [ -f "$FZF_CTRLC_FLAG" ]; then
        rm -f "$FZF_CTRLC_FLAG"
        return 130
    fi
    rm -f "$FZF_CTRLC_FLAG"
    # ESC también da 130 en fzf, pero sin marca: es cancelación normal.
    [ "$rc" -eq 130 ] && return 1
    [ "$rc" -ne 0 ] && return 1
    return 0
}

# Tras elegir: Ctrl+C sale del módulo con 130; ESC/vacío devuelve 1 al caller.
sin_seleccion() {
    local rc="${1:-0}"
    [ "$rc" -eq 130 ] && salir 130
    [ "$rc" -ne 0 ] && return 0
    [ -z "$SELECCION" ] && return 0
    return 1
}

# Dashboard propio para la cabecera de los menús FZF del módulo.
stk_dash_localnmap4me() {
    local veredicto=""
    if [ -f "${LAST_SUMMARY_FILE:-}" ]; then
        veredicto=$(sed -n 's/^VALORACIÓN GENERAL: //p' "$LAST_SUMMARY_FILE" | head -n 1)
    fi
    echo -e "  ${AMARILLO}Objetivo:${RESET} ${AZUL}${LAST_TARGET:-N/D}${RESET}  ${AMARILLO}Escan:${RESET} ${AZUL}${LAST_SCAN_NAME:-N/D}${RESET}  ${AMARILLO}Veredicto:${RESET} ${AZUL}${veredicto:-N/D}${RESET}"
    echo -e "  ${GRIS_CLARO}↑↓ mover  Enter ok  Esc volver${RESET}"
}

mostrar_banner() {
    stk_limpiar
    echo -e "${CIAN_BRILLANTE}══════════════════════════════════════════════${RESET}"
    echo -e " ${NEGRITA}${BLANCO}LOCALNMAP4ME${RESET} ${GRIS_CLARO}- Local Nmap Audit${RESET}"
    echo -e "${CIAN_BRILLANTE}══════════════════════════════════════════════${RESET}"
    echo -e " ${AMARILLO_BRILLANTE} Uso exclusivo en redes propias o autorizadas${RESET}"
    echo ""
    echo -e " ${GRIS_CLARO}Interfaz:${RESET} ${INTERFAZ:-no detectada}   ${GRIS_CLARO}Subred:${RESET} ${SUBRED:-n/d}   ${GRIS_CLARO}Gateway:${RESET} ${GATEWAY:-n/d}"
    echo -e " ${GRIS_CLARO}Equipo local:${RESET} ${LOCAL_IP:-n/d}   ${GRIS_CLARO}Hosts detectados:${RESET} $(contar_hosts)"
    echo -e " ${GRIS_CLARO}Último objetivo:${RESET} ${LAST_TARGET:-ninguno}"
    echo ""
}

confirmar_fzf() {
    local prompt="${1:-¿Confirmar?}" rc
    if elegir "$prompt" "Selecciona una opción" "1. Sí" "2. No"; then rc=0; else rc=$?; fi
    sin_seleccion "$rc" && return 1
    [[ "${SELECCION%%.*}" == "1" ]]
}

mostrar_ayuda() {
    mostrar_banner
    cat <<'HELP'
QUÉ HACE ESTA HERRAMIENTA (en simple)
- Descubre dispositivos conectados a tu WiFi/red local.
- Te ayuda a identificar cuál es tu router y qué otros equipos hay.
- Revisa puertos/servicios expuestos (con Nmap) para ver riesgos comunes.
- Al terminar cada acción, te muestra un RESUMEN claro:
  [ALTO]  = conviene revisarlo pronto
  [MEDIO] = recomendable corregirlo
  [INFO]  = información útil / sin señal crítica clara

CÓMO USARLA (recomendado para empezar)
1) "Escanear / redescubrir dispositivos" -> ver qué hay en tu red.
2) "Auditar mi router" -> revisar el gateway (lo más importante).
3) Leer el resumen y aplicar las acciones sugeridas.
4) "Guardar informe" si quieres conservar el resultado.

PERFILES
- Identificación rápida: intenta decir qué tipo de dispositivo es.
- Chequeo rápido de seguridad: mejor opción para empezar (rápido y útil).
- Auditoría de router: busca exposiciones típicas del router.
- TLS/SSL: revisa cifrados si hay HTTPS.
- Completa: más lenta, más cobertura (no destructiva).

IMPORTANTE
- Úsala solo en redes propias o con autorización.
- No hace exploits ni fuerza bruta; solo comprobaciones de auditoría defensiva.
HELP
    pause_enter
}

# ---------- ENTORNO ----------
init_paths() {
    REAL_USER=$(logname 2>/dev/null || echo "${SUDO_USER:-$USER}")
    GRUPO_REAL=$(id -gn "$REAL_USER" 2>/dev/null || echo "$REAL_USER")

    if command -v xdg-user-dir >/dev/null 2>&1; then
        DESKTOP_PATH=$(sudo -u "$REAL_USER" xdg-user-dir DESKTOP 2>/dev/null || true)
    fi
    if [[ -z "${DESKTOP_PATH:-}" ]]; then
        DESKTOP_PATH="/home/$REAL_USER/Desktop"
        [[ ! -d "$DESKTOP_PATH" ]] && DESKTOP_PATH="/home/$REAL_USER/Escritorio"
    fi
    [[ ! -d "$DESKTOP_PATH" ]] && DESKTOP_PATH="/home/$REAL_USER"

    WORKDIR=$(mktemp -d /tmp/localnmap4me_XXXXXX)
    chmod 700 "$WORKDIR"
    HOSTS_FILE="$WORKDIR/hosts_cache.txt"
    RESULTS_DIR="$WORKDIR/results"
    mkdir -p "$RESULTS_DIR"
    : > "$HOSTS_FILE"
}

cleanup() {
    if [ -n "${WORKDIR:-}" ] && [ -d "$WORKDIR" ]; then
        rm -rf -- "$WORKDIR" 2>/dev/null || true
    fi
    rm -f -- "${FZF_CTRLC_FLAG:-}" 2>/dev/null || true
    return 0
}
# trap se configura en main() para no afectar al source

check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${ROJO_BRILLANTE}Debe ejecutarse como root:${RESET} sudo $0"
        exit 1
    fi
}

detectar_gestor() {
    Package=""
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        case "${ID:-unknown}" in
            debian|ubuntu|linuxmint|pop|kali|raspbian) Package="apt" ;;
            fedora|rhel|centos|rocky|almalinux)        Package="dnf" ;;
            arch|manjaro|endeavouros|garuda)           Package="pacman" ;;
            opensuse*|suse)                            Package="zypper" ;;
        esac
        if [ -z "$Package" ]; then
            case "${ID_LIKE:-}" in
                *debian*) Package="apt" ;;
                *fedora*|*rhel*) Package="dnf" ;;
                *arch*) Package="pacman" ;;
                *suse*) Package="zypper" ;;
            esac
        fi
    fi
    if [ -z "$Package" ]; then
        if command -v apt &>/dev/null;    then Package="apt"
        elif command -v dnf &>/dev/null;  then Package="dnf"
        elif command -v pacman &>/dev/null; then Package="pacman"
        elif command -v zypper &>/dev/null; then Package="zypper"
        fi
    fi
    IMMUTABLE=false
    if [ -f /run/ostree-booted ] && command -v rpm-ostree &>/dev/null; then
        IMMUTABLE=true
        [ "$Package" = "" ] && Package="dnf"
    fi
    printf '%s' "${Package:-unknown}"
}

pkg_for_tool() {
    local tool="$1" gestor="$2"
    case "$tool" in
        ip) [ "$gestor" = "dnf" ] && echo "iproute" || echo "iproute2" ;;
        *)  echo "$tool" ;;
    esac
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
    local paquetes=() t p
    registrar_log "$LOG_INFO" "Instalación de dependencias solicitada: $(unir "$@")"
    for t in "$@"; do
        p=$(pkg_for_tool "$t" "$Package")
        [[ " ${paquetes[*]} " == *" $p "* ]] || paquetes+=("$p")
    done
    [ ${#paquetes[@]} -eq 0 ] && return 0

    if [ "$IMMUTABLE" = true ]; then
        rpm-ostree refresh-md >/dev/null 2>&1 || true
        local capa=()
        for p in "${paquetes[@]}"; do [ "$p" = "fzf" ] || capa+=("$p"); done
        if [ ${#capa[@]} -gt 0 ]; then
            if rpm-ostree install --idempotent --allow-inactive --apply-live "${capa[@]}"; then
                log_ok "Paquetes aplicados en la sesión actual."
                registrar_log "$LOG_INFO" "Dependencias aplicadas en vivo: $(unir "${capa[@]}")"
            elif rpm-ostree install --idempotent --allow-inactive "${capa[@]}"; then
                aviso "Los paquetes quedaron preparados: reinicia para usarlos."
                registrar_log "$LOG_INFO" "Dependencias preparadas (reinicio pendiente): $(unir "${capa[@]}")"
            else
                log_error "No se pudieron instalar los paquetes con rpm-ostree."
                registrar_log "$LOG_ERR" "Fallo al instalar dependencias: $(unir "${capa[@]}")"
                return 1
            fi
        fi
        if ! command -v fzf >/dev/null 2>&1; then
            instalar_fzf_binario || log_error "No se pudo instalar el binario estático de fzf"
        fi
        hash -r 2>/dev/null || true
        return 0
    fi

    log_info "Actualizando repositorios ($Package)..."
    case "$Package" in
        apt)    apt update -y -qq || true ;;
        dnf)    dnf makecache >/dev/null 2>&1 || true ;;
        pacman) pacman -Sy >/dev/null 2>&1 || true ;;
        zypper) zypper refresh >/dev/null 2>&1 || true ;;
    esac
    local rc=0 fallos=0
    for p in "${paquetes[@]}"; do
        log_info "Instalando paquete: $p"
        rc=0
        case "$Package" in
            apt)    apt install -y "$p" || rc=$? ;;
            dnf)    dnf install -y "$p" || rc=$? ;;
            pacman) pacman -S --noconfirm "$p" || rc=$? ;;
            zypper) zypper install -y "$p" || rc=$? ;;
            *)      log_error "Gestor no soportado: $Package"; return 1 ;;
        esac
        if [ "$rc" -ne 0 ]; then
            log_error "No se pudo instalar: $p (rc=$rc)"
            registrar_log "$LOG_ERR" "Fallo al instalar paquete: $p (rc=$rc, gestor=$Package)"
            fallos=$((fallos + 1))
        fi
    done
    hash -r 2>/dev/null || true
    [ "$fallos" -gt 0 ] && return 1
    registrar_log "$LOG_INFO" "Dependencias instaladas correctamente: $(unir "${paquetes[@]}")"
    return 0
}

# nmap se pide SOLO al abrir este módulo; nunca entra en dependencies[] de stk.sh.
check_tools() {
    local basicas=(ip awk sed grep mktemp)
    local requeridas=(nmap)
    local opcionales=(arp-scan fzf)
    local faltantes=() opc_faltantes=() restantes=() sin_opc=() t gestor
    for t in "${basicas[@]}" "${requeridas[@]}"; do
        command -v "$t" >/dev/null 2>&1 || faltantes+=("$t")
    done
    for t in "${opcionales[@]}"; do
        command -v "$t" >/dev/null 2>&1 || opc_faltantes+=("$t")
    done
    if [ ${#faltantes[@]} -eq 0 ] && [ ${#opc_faltantes[@]} -eq 0 ]; then
        return 0
    fi

    gestor=$(detectar_gestor)
    seccion "DEPENDENCIAS DE LOCALNMAP4ME"
    [ ${#faltantes[@]} -gt 0 ] && echo -e "  ${ROJO_BRILLANTE}Necesarias:${RESET} ${BLANCO}$(unir "${faltantes[@]}")${RESET}"
    [ ${#opc_faltantes[@]} -gt 0 ] && echo -e "  ${CIAN_BRILLANTE}Recomendadas:${RESET} ${BLANCO}$(unir "${opc_faltantes[@]}")${RESET}"
    echo -e "  ${GRIS_CLARO}nmap es obligatorio para auditar; se instala solo al abrir este módulo.${RESET}"
    echo -e "  ${GRIS_CLARO}arp-scan acelera el descubrimiento (hay respaldo con nmap -sn).${RESET}"
    echo -e "  ${AMARILLO_BRILLANTE}Gestor detectado:${RESET} $gestor"
    echo ""

    if ! confirmar_fzf "¿Instalar ahora las dependencias que faltan?"; then
        registrar_log "$LOG_WARN" "Instalación de dependencias cancelada: $(unir "${faltantes[@]}" "${opc_faltantes[@]}")"
        if [ ${#faltantes[@]} -gt 0 ]; then
            log_error "Sin nmap no se puede auditar. Instálalo con: sudo $gestor install -y nmap"
            return 1
        fi
        aviso "Se continúa sin: $(unir "${opc_faltantes[@]}")."
        return 0
    fi

    instalar_dependencias "${faltantes[@]}" "${opc_faltantes[@]}" || true

    for t in "${faltantes[@]}"; do
        command -v "$t" >/dev/null 2>&1 || restantes+=("$t")
    done
    if [ ${#restantes[@]} -gt 0 ]; then
        log_error "Siguen faltando herramientas necesarias: $(unir "${restantes[@]}")"
        registrar_log "$LOG_ERR" "Dependencias no disponibles: $(unir "${restantes[@]}")"
        return 1
    fi
    for t in "${opc_faltantes[@]}"; do
        command -v "$t" >/dev/null 2>&1 || sin_opc+=("$t")
    done
    [ ${#sin_opc[@]} -gt 0 ] && aviso "Se continúa sin: $(unir "${sin_opc[@]}")."
    return 0
}

# ---------- RED / DESCUBRIMIENTO ----------
contar_hosts() {
    local n=0
    if [[ -f "${HOSTS_FILE:-}" ]]; then
        # grep -c imprime 0 y devuelve 1 sin coincidencias: no añadir otro 0.
        n=$(grep -cE '^[0-9]+\.' "$HOSTS_FILE" 2>/dev/null) || true
    fi
    printf '%s' "${n:-0}"
}

detectar_red() {
    local iface_count
    iface_count=$(ip -o link show up | awk -F': ' '$2 != "lo" {print $2}' | wc -l | tr -d ' ')

    if [[ "$iface_count" -le 1 ]]; then
        INTERFAZ=$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')
        if [[ -z "${INTERFAZ:-}" ]]; then
            INTERFAZ=$(ip -o link show up | awk -F': ' '$2 != "lo" {print $2; exit}')
        fi
    else
        local choice rc
        local -a ifaces=()
        mapfile -t ifaces < <(ip -o -4 addr show up 2>/dev/null | awk '$2 != "lo" {print $2 " | " $4}')
        if [ ${#ifaces[@]} -gt 0 ]; then
            if elegir "Interfaz" "Selecciona la interfaz de red a auditar" "${ifaces[@]}"; then rc=0; else rc=$?; fi
            choice=$SELECCION
        else
            rc=1
            choice=""
        fi
        sin_seleccion "$rc" && choice=""
        if [[ -n "$choice" ]]; then
            INTERFAZ=$(echo "$choice" | awk -F'|' '{print $1}' | tr -d ' ')
        else
            INTERFAZ=$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')
        fi
    fi

    if [[ -z "${INTERFAZ:-}" ]]; then
        log_error "No se detectó interfaz activa."
        return 1
    fi

    SUBRED=$(ip -o -f inet addr show "$INTERFAZ" 2>/dev/null | awk '{print $4}' | head -n1)
    LOCAL_IP=$(ip -o -f inet addr show "$INTERFAZ" 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1)
    GATEWAY=$(ip route show default dev "$INTERFAZ" 2>/dev/null | awk '/default/ {print $3; exit}')
    if [[ -z "${GATEWAY:-}" ]]; then
        GATEWAY=$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')
    fi

    if [[ -z "${SUBRED:-}" ]]; then
        log_error "No se pudo detectar la subred en $INTERFAZ."
        return 1
    fi
}

escanear_red_arp() {
    # mostrar_acciones=false: solo descubre (cuando es requisito de otra opción).
    local mostrar_acciones="${1:-true}"
    mostrar_banner
    log_info "Escaneando red local en $INTERFAZ ($SUBRED)..."
    echo

    local tmp_hosts salida linea ip mac vendor nombre
    tmp_hosts=$(mktemp "$WORKDIR/arp_XXXXXX")
    : > "$tmp_hosts"

    if command -v arp-scan >/dev/null 2>&1; then
        arp-scan --interface="$INTERFAZ" --localnet 2>/dev/null \
            | awk '/^[0-9]+\./ {ip=$1; mac=$2; $1=""; $2=""; sub(/^[ \t]+/,""); vendor=$0; if(vendor=="") vendor="(sin fabricante)"; print ip "|" mac "|" vendor}' \
            > "$tmp_hosts" || true
    fi

    # Respaldo con nmap -sn si arp-scan no está o no devolvió hosts.
    if [[ ! -s "$tmp_hosts" ]] && command -v nmap >/dev/null 2>&1; then
        log_info "Sin resultados ARP; usando nmap -sn como respaldo..."
        salida=$(nmap -Pn -sn "$SUBRED" 2>/dev/null) || salida=""
        ip=""; mac=""; vendor=""; nombre=""
        while IFS= read -r linea; do
            if [[ "$linea" == "Nmap scan report for"* ]]; then
                [ -n "$ip" ] && printf '%s|%s|%s\n' "$ip" "${mac:--}" "${vendor:-sin fabricante}" >> "$tmp_hosts"
                nombre=$(sed -n 's/^Nmap scan report for \([^ ]*\) (\([0-9.]*\)).*/\1/p' <<< "$linea")
                ip=$(sed -n 's/.*(\([0-9.]*\)).*/\1/p' <<< "$linea")
                [ -z "$ip" ] && ip=$(awk '{print $NF}' <<< "$linea")
                [ "$nombre" = "$ip" ] && nombre=""
                mac=""; vendor=""
            elif [[ "$linea" == "MAC Address: "* ]]; then
                mac=$(awk '{print $3}' <<< "$linea")
                vendor=$(sed -n 's/.*(\(.*\)).*/\1/p' <<< "$linea")
            fi
        done <<< "$(grep -E 'Nmap scan report for|MAC Address:' <<< "$salida")"
        [ -n "$ip" ] && printf '%s|%s|%s\n' "$ip" "${mac:--}" "${vendor:-sin fabricante}" >> "$tmp_hosts"
    fi

    cp "$tmp_hosts" "$HOSTS_FILE"
    rm -f "$tmp_hosts"

    # Asegurar que el gateway aparezca aunque arp-scan no lo liste (raro)
    if [[ -n "${GATEWAY:-}" ]] && ! grep -q "^${GATEWAY}|" "$HOSTS_FILE" 2>/dev/null; then
        echo "${GATEWAY}|(desconocida)|(gateway detectado por ruta)" >> "$HOSTS_FILE"
    fi

    # Ordenar por IP numéricamente
    if [[ -s "$HOSTS_FILE" ]]; then
        sort -t. -k1,1n -k2,2n -k3,3n -k4,4n -u "$HOSTS_FILE" -o "$HOSTS_FILE"
    fi

    if [[ ! -s "$HOSTS_FILE" ]]; then
        log_warn "No se encontraron hosts activos por ARP."
        log_warn "Puedes reintentar o revisar la conexión/interfaz."
        pause_enter
        return
    fi

    local total
    total=$(contar_hosts)
    log_ok "Escaneo de red completado. Hosts detectados: $total"
    echo
    echo -e "${BLANCO}RESUMEN DE LA RED${RESET}"
    echo -e "${GRIS_CLARO}Interfaz:${RESET} ${INTERFAZ:-n/d}  ${GRIS_CLARO}Subred:${RESET} ${SUBRED:-n/d}  ${GRIS_CLARO}Gateway:${RESET} ${GATEWAY:-n/d}"
    echo
    echo -e "${BLANCO}Dispositivos encontrados:${RESET}"
    printf "  %-15s %-18s %-24s %s\n" "IP" "MAC" "FABRICANTE" "TIPO / ETIQUETA"
    printf "  %-15s %-18s %-24s %s\n" "---------------" "------------------" "------------------------" "----------------------"
    while IFS='|' read -r ip mac vendor; do
        [[ -z "$ip" ]] && continue
        local tag tipo
        tag=$(etiqueta_host "$ip")
        tipo=$(clasificar_dispositivo_basico "$vendor")
        printf "  %-15s %-18s %-24s %s %s\n" "$ip" "$mac" "${vendor:0:24}" "$tipo" "$tag"
    done < "$HOSTS_FILE"
    echo
    if [ "$mostrar_acciones" = true ]; then
        menu_despues_descubrimiento
    else
        pause_enter
    fi
}

# Menú accionable tras el descubrimiento: pasa de sugerencia a acción real.
menu_despues_descubrimiento() {
    local choice router_op rc
    if [ -n "${GATEWAY:-}" ]; then
        router_op="1. Auditar mi router ($GATEWAY)"
    else
        router_op="1. Elegir el router manualmente (sin gateway detectado)"
    fi

    while true; do
        if elegir "Qué hacer ahora" "Descubrimiento terminado | $(contar_hosts) hosts | gateway: ${GATEWAY:-n/d}" \
            "$router_op" \
            "2. Chequeo rápido recomendado (router o dispositivo)" \
            "3. Elegir un dispositivo y auditarlo" \
            "4. ↩ Volver"; then rc=0; else rc=$?; fi
        sin_seleccion "$rc" && return
        choice=$SELECCION
        if stk_fzf_cancelado 0 "$choice"; then return; fi

        case "${choice%%.*}" in
            1)
                if [ -n "${GATEWAY:-}" ]; then
                    if seleccionar_gateway_como_objetivo; then
                        scan_router
                        post_scan_menu
                    fi
                else
                    log_warn "Sin gateway: elige qué dispositivo es tu router."
                    if seleccionar_host_fzf; then
                        scan_router
                        post_scan_menu
                    fi
                fi
                return
                ;;
            2) flujo_chequeo_rapido; return ;;
            3)
                if seleccionar_host_fzf; then menu_auditoria_dispositivo; fi
                return
                ;;
            *) return ;;
        esac
    done
}

etiqueta_host() {
    local ip="$1"
    local tags=()
    [[ -n "${GATEWAY:-}" && "$ip" == "$GATEWAY" ]] && tags+=("ROUTER")
    [[ -n "${LOCAL_IP:-}" && "$ip" == "$LOCAL_IP" ]] && tags+=("ESTE-EQUIPO")
    if (( ${#tags[@]} > 0 )); then
        printf '[%s]' "${tags[*]}"
    fi
}

clasificar_dispositivo_basico() {
    local vendor="$1"
    local vendor_lower
    vendor_lower=$(echo "$vendor" | tr '[:upper:]' '[:lower:]')
    local tipo="Dispositivo de red"

    if [[ "$vendor_lower" =~ (router|gateway|technicolor|sagemcom|arcadyan|zte|huawei technologies|mitrastar|calix|fiberhome|comtrend|tp-link technologies) ]]; then
        tipo="Router/Gateway (posible)"
    elif [[ "$vendor_lower" =~ (apple) ]]; then
        tipo="Apple (iPhone/iPad/Mac)"
    elif [[ "$vendor_lower" =~ (samsung|xiaomi|oppo|oneplus|realme|motorola|huawei|honor|google) ]]; then
        tipo="Móvil/Tablet (posible)"
    elif [[ "$vendor_lower" =~ (intel|asustek|gigabyte|msi|lenovo|dell|hewlett|hp|acer) ]]; then
        tipo="PC/Portátil (posible)"
    elif [[ "$vendor_lower" =~ (espressif|tuya|sonoff|shelly|yeelight|aqara|broadlink) ]]; then
        tipo="IoT/Domótica (posible)"
    elif [[ "$vendor_lower" =~ (amazon|google) ]]; then
        tipo="Altavoz/IoT (posible)"
    elif [[ "$vendor_lower" =~ (canon|epson|brother|hp) ]]; then
        tipo="Impresora/Periférico (posible)"
    elif [[ "$vendor_lower" =~ (sony|lg|samsung electronics|vizio|roku) ]]; then
        tipo="TV/Multimedia (posible)"
    fi

    echo "$tipo"
}

seleccionar_host_fzf() {
    if [[ ! -s "$HOSTS_FILE" ]]; then
        log_warn "No hay hosts en cache. Ejecuta primero un escaneo de red."
        pause_enter
        return 1
    fi

    local lista
    lista=$(while IFS='|' read -r ip mac vendor; do
        [[ -z "$ip" ]] && continue
        local tag tipo
        tag=$(etiqueta_host "$ip")
        tipo=$(clasificar_dispositivo_basico "$vendor")
        printf "%-15s | %-17s | %-22s | %s %s\n" "$ip" "$mac" "${vendor:0:22}" "$tipo" "$tag"
    done < "$HOSTS_FILE")

    local seleccion rc
    local -a opciones=()
    mapfile -t opciones <<< "$lista"
    if elegir "Host" "Selecciona un dispositivo a auditar (ESC para volver) | gateway: ${GATEWAY:-n/d}" "${opciones[@]}"; then rc=0; else rc=$?; fi
    sin_seleccion "$rc" && return 1
    seleccion=$SELECCION
    if [[ -z "$seleccion" ]]; then
        return 1
    fi

    TARGET_IP=$(echo "$seleccion" | awk -F'|' '{gsub(/ /,"",$1); print $1}')
    TARGET_MAC=$(echo "$seleccion" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2}')
    TARGET_VENDOR=$(echo "$seleccion" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/,"",$3); print $3}')
    TARGET_TIPO=$(clasificar_dispositivo_basico "$TARGET_VENDOR")
    export TARGET_IP TARGET_MAC TARGET_VENDOR TARGET_TIPO
    return 0
}

asegurar_objetivo() {
    if [[ -z "${TARGET_IP:-}" ]]; then
        seleccionar_host_fzf
    fi
}

seleccionar_gateway_como_objetivo() {
    if [[ -z "${GATEWAY:-}" ]]; then
        log_warn "No se detectó gateway. Escanea la red e inténtalo de nuevo."
        pause_enter
        return 1
    fi
    TARGET_IP="$GATEWAY"
    local line
    line=$(grep "^${GATEWAY}|" "$HOSTS_FILE" 2>/dev/null | head -n1 || true)
    if [[ -n "$line" ]]; then
        TARGET_MAC=$(echo "$line" | awk -F'|' '{print $2}')
        TARGET_VENDOR=$(echo "$line" | awk -F'|' '{print $3}')
    else
        TARGET_MAC="(desconocida)"
        TARGET_VENDOR="(gateway)"
    fi
    TARGET_TIPO="Router/Gateway"
    export TARGET_IP TARGET_MAC TARGET_VENDOR TARGET_TIPO
    return 0
}

# ---------- ESCANEOS ----------
preparar_resultado() {
    local scan_name="$1"
    LAST_TARGET="$TARGET_IP"
    LAST_SCAN_NAME="$scan_name"
    LAST_RESULT_FILE="$RESULTS_DIR/${TARGET_IP}.txt"
    LAST_SUMMARY_FILE="$RESULTS_DIR/${TARGET_IP}.summary.txt"
    : > "$LAST_RESULT_FILE"
    : > "$LAST_SUMMARY_FILE"
}

banner_scan() {
    local name="$1"
    local desc="${2:-}"
    echo
    echo -e "${AMARILLO_BRILLANTE}==============================================${RESET}"
    echo -e "${VERDE_BRILLANTE}Escaneo:${RESET} $name"
    echo -e "${CIAN_BRILLANTE}Objetivo:${RESET} $TARGET_IP ${GRIS_CLARO}(${TARGET_TIPO:-desconocido})${RESET}"
    echo -e "${GRIS_CLARO}Gateway:${RESET} ${GATEWAY:-n/d}  ${GRIS_CLARO}Interfaz:${RESET} ${INTERFAZ:-n/d}"
    [[ -n "$desc" ]] && echo -e "${GRIS_CLARO}Qué revisa:${RESET} $desc"
    echo -e "${AMARILLO_BRILLANTE}==============================================${RESET}"
    echo
}

run_nmap() {
    # run_nmap <label> <nmap args...>
    local label="$1"; shift
    echo -e "${CIAN_BRILLANTE}[*] $label${RESET}" | tee -a "$LAST_RESULT_FILE"
    echo "Comando: nmap $*" >> "$LAST_RESULT_FILE"
    echo "----------------------------------------------" >> "$LAST_RESULT_FILE"
    # shellcheck disable=SC2068
    nmap "$@" "$TARGET_IP" 2>&1 | tee -a "$LAST_RESULT_FILE" || true
    echo >> "$LAST_RESULT_FILE"
}

scan_identificacion() {
    preparar_resultado "Identificación del dispositivo"
    banner_scan "$LAST_SCAN_NAME" "Intenta identificar qué tipo de equipo es (fabricante, puertos y servicios visibles)."

    {
        echo "=================================================="
        echo "IDENTIFICACIÓN DE DISPOSITIVO"
        echo "Objetivo: $TARGET_IP"
        echo "MAC: ${TARGET_MAC:-n/d}"
        echo "Fabricante: ${TARGET_VENDOR:-n/d}"
        echo "Tipo (heurística inicial): ${TARGET_TIPO:-n/d}"
        echo "Gateway: ${GATEWAY:-n/d}"
        echo "Fecha: $(date)"
        echo "=================================================="
        echo
    } >> "$LAST_RESULT_FILE"

    echo -e "${GRIS_CLARO}Fabricante (ARP):${RESET} ${TARGET_VENDOR:-n/d}"
    echo -e "${GRIS_CLARO}Tipo inicial:${RESET} ${TARGET_TIPO:-n/d}"
    echo

    # Puertos útiles para identificar tipo de equipo
    run_nmap "Sondeo de identificación (puertos comunes + servicios)" \
        -Pn -sS -sV -T4 --top-ports 50 --open \
        --script "nbstat,smb-os-discovery,dns-service-discovery,upnp-info,http-title,ssl-cert" \
        --host-timeout 3m

    # Clasificación mejorada usando salida nmap
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    local tipo_final
    tipo_final=$(clasificar_por_huellas "$TARGET_VENDOR" "$nmap_raw" "$TARGET_IP")
    echo -e "${VERDE_BRILLANTE}[+] Tipo probable:${RESET} ${BLANCO}$tipo_final${RESET}"
    echo "Tipo probable (refinado): $tipo_final" >> "$LAST_RESULT_FILE"

    # Extraer nombre NetBIOS si existe
    local nb_name
    nb_name=$(echo "$nmap_raw" | awk -F': ' '/NetBIOS computer name/ {print $2; exit}' | tr -d '\r' || true)
    if [[ -n "$nb_name" ]]; then
        echo -e "${VERDE_BRILLANTE}[+] Nombre de equipo (NetBIOS):${RESET} $nb_name"
        echo "Nombre NetBIOS: $nb_name" >> "$LAST_RESULT_FILE"
    fi

    generar_resumen_hallazgos "$nmap_raw" "$tipo_final"
}

scan_rapido_seguridad() {
    preparar_resultado "Chequeo rápido de seguridad"
    banner_scan "$LAST_SCAN_NAME" "Busca servicios expuestos y señales comunes de riesgo en red doméstica (rápido y recomendado)."
    run_nmap "Chequeo rápido (top puertos + versiones + scripts seguros)" \
        -Pn -sS -sV -T4 --top-ports 100 \
        --script "default,safe,http-title,http-headers,ssl-enum-ciphers,upnp-info,smb-os-discovery,smb-security-mode,ftp-anon" \
        --host-timeout 6m
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    local tipo_final
    tipo_final=$(clasificar_por_huellas "$TARGET_VENDOR" "$nmap_raw" "$TARGET_IP")
    generar_resumen_hallazgos "$nmap_raw" "$tipo_final"
}

scan_servicios() {
    preparar_resultado "Servicios expuestos (puertos y versiones)"
    banner_scan "$LAST_SCAN_NAME" "Lista puertos abiertos y versiones de servicios para saber qué está expuesto."
    local modo rc
    if elegir "Alcance puertos" "Elige el alcance del escaneo" \
        "1. Top 100 puertos (rápido)" \
        "2. Top 1000 puertos (más completo)" \
        "3. Todos los puertos TCP (-p-) (lento)" \
        "4. ↩ Volver"; then rc=0; else rc=$?; fi
    sin_seleccion "$rc" && return 1
    modo=$SELECCION
    if stk_fzf_cancelado 0 "$modo"; then return 1; fi
    case "${modo%%.*}" in
        2) run_nmap "Servicios/versiones (top 1000)" -Pn -sS -sV -T4 --top-ports 1000 --host-timeout 10m ;;
        3) run_nmap "Servicios/versiones (todos los TCP)" -Pn -sS -sV -T4 -p- --host-timeout 20m ;;
        1) run_nmap "Servicios/versiones (top 100)" -Pn -sS -sV -T4 --top-ports 100 --host-timeout 5m ;;
        *) return 1 ;;
    esac
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    local tipo_final
    tipo_final=$(clasificar_por_huellas "$TARGET_VENDOR" "$nmap_raw" "$TARGET_IP")
    generar_resumen_hallazgos "$nmap_raw" "$tipo_final"
}

scan_router() {
    preparar_resultado "Auditoría de router / gateway"
    banner_scan "$LAST_SCAN_NAME" "Revisa exposiciones típicas del router: administración web, Telnet/FTP, UPnP, TR-069, DNS y TLS."
    log_info "Perfil enfocado a router: administración expuesta, UPnP, DNS, Telnet/FTP, TLS."
    echo
    run_nmap "Puertos comunes de router/gateway" \
        -Pn -sS -sV -T4 \
        -p 21,22,23,53,67,68,80,81,443,445,554,1900,2869,5000,5353,7547,8000,8080,8081,8443,8888,49152 \
        --script "default,safe,http-title,http-headers,ssl-enum-ciphers,upnp-info,dns-recursion,ftp-anon,banner" \
        --host-timeout 8m
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    local tipo_final
    tipo_final=$(clasificar_por_huellas "$TARGET_VENDOR" "$nmap_raw" "$TARGET_IP")
    # Forzar contexto router en resumen
    generar_resumen_hallazgos "$nmap_raw" "Router/Gateway"
}

scan_tls() {
    preparar_resultado "Revisión TLS/SSL"
    banner_scan "$LAST_SCAN_NAME" "Comprueba si HTTPS usa protocolos/cifrados antiguos o débiles."
    run_nmap "Cifrados TLS/SSL (puertos HTTPS comunes)" \
        -Pn -sS -sV -T4 -p 443,8443,8080,8000,8888,10443 \
        --script "ssl-enum-ciphers,ssl-cert,http-title" \
        --host-timeout 8m
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    generar_resumen_hallazgos "$nmap_raw" "${TARGET_TIPO:-Dispositivo}"
}

scan_completo() {
    preparar_resultado "Auditoría completa (no destructiva)"
    banner_scan "$LAST_SCAN_NAME" "Revisión más amplia (más lenta). Útil si quieres una segunda pasada más profunda."
    log_warn "Este perfil puede tardar varios minutos."
    run_nmap "Auditoría completa (top 1000 + default,safe + OS)" \
        -Pn -sS -sV -O -T4 --top-ports 1000 \
        --script "default,safe" \
        --host-timeout 15m
    local nmap_raw
    nmap_raw=$(cat "$LAST_RESULT_FILE")
    local tipo_final
    tipo_final=$(clasificar_por_huellas "$TARGET_VENDOR" "$nmap_raw" "$TARGET_IP")
    generar_resumen_hallazgos "$nmap_raw" "$tipo_final"
}

# ---------- CLASIFICACIÓN / HALLAZGOS ----------
clasificar_por_huellas() {
    local vendor="$1"
    local nmap_raw="$2"
    local ip="$3"
    local vendor_lower
    vendor_lower=$(echo "$vendor" | tr '[:upper:]' '[:lower:]')
    local raw_lower
    raw_lower=$(echo "$nmap_raw" | tr '[:upper:]' '[:lower:]')
    local tipo
    tipo=$(clasificar_dispositivo_basico "$vendor")

    # Contexto de red
    if [[ -n "${GATEWAY:-}" && "$ip" == "$GATEWAY" ]]; then
        echo "Router/Gateway"
        return
    fi

    # Huellas por servicios
    if echo "$raw_lower" | grep -qE 'microsoft-ds|smb|netbios|ms-wbt-server|windows'; then
        echo "PC Windows (posible)"
        return
    fi
    if echo "$raw_lower" | grep -qE 'apple-airport|afp|ipad|iphone|airplay'; then
        echo "Dispositivo Apple (posible)"
        return
    fi
    if echo "$raw_lower" | grep -qE 'printer|ipp|jetdirect|cups'; then
        echo "Impresora (posible)"
        return
    fi
    if echo "$raw_lower" | grep -qE 'rtsp|camera|onvif|dahua|hikvision'; then
        echo "Cámara IP (posible)"
        return
    fi
    if echo "$raw_lower" | grep -qE 'upnp|dlna|mediatek|router|openwrt|mikrotik'; then
        if [[ "$tipo" == "Dispositivo de red" || "$tipo" == "Router/Gateway (posible)" ]]; then
            echo "Router/Gateway (posible)"
            return
        fi
    fi
    if echo "$raw_lower" | grep -qE 'android|adb'; then
        echo "Móvil/Android (posible)"
        return
    fi
    if echo "$raw_lower" | grep -qE 'ssh' && echo "$raw_lower" | grep -qE 'linux|ubuntu|debian'; then
        echo "Equipo Linux/Servidor (posible)"
        return
    fi

    echo "$tipo"
}

add_finding() {
    local severity="$1"
    local title="$2"
    local why="$3"
    local fix="$4"
    echo "[$severity] $title" >> "$LAST_SUMMARY_FILE"
    echo "  Por qué importa: $why" >> "$LAST_SUMMARY_FILE"
    echo "  Qué hacer: $fix" >> "$LAST_SUMMARY_FILE"
    echo >> "$LAST_SUMMARY_FILE"
}

contar_hallazgos_severidad() {
    local sev="$1" n=0
    # grep -c ya imprime 0 cuando no hay coincidencias (y sale con 1).
    n=$(grep -c "^\[$sev\]" "$LAST_SUMMARY_FILE" 2>/dev/null) || true
    printf '%s' "${n:-0}"
}

calcular_veredicto() {
    local altos medios
    altos=$(contar_hallazgos_severidad "ALTO")
    medios=$(contar_hallazgos_severidad "MEDIO")
    if [[ "$altos" -gt 0 ]]; then
        echo "ALTO"
    elif [[ "$medios" -gt 0 ]]; then
        echo "MEDIO"
    else
        echo "BAJO"
    fi
}

generar_resumen_hallazgos() {
    local nmap_raw="${1:-}"
    local tipo_final="${2:-${TARGET_TIPO:-Dispositivo}}"

    # Preferir leer del archivo si existe (más completo)
    if [[ -n "${LAST_RESULT_FILE:-}" && -f "$LAST_RESULT_FILE" ]]; then
        nmap_raw=$(cat "$LAST_RESULT_FILE")
    fi

    : > "$LAST_SUMMARY_FILE"
    local open_ports
    open_ports=$(echo "$nmap_raw" | grep -E '^[0-9]+/(tcp|udp)[[:space:]]+open' || true)
    local open_count
    open_count=$(echo "$open_ports" | grep -cE '^[0-9]+' 2>/dev/null) || open_count=0

    {
        echo "RESUMEN PARA USUARIO"
        echo "===================="
        echo "Objetivo: ${TARGET_IP:-n/d}"
        echo "Tipo probable: $tipo_final"
        echo "Escaneo: ${LAST_SCAN_NAME:-n/d}"
        echo "Fecha: $(date)"
        echo "Puertos abiertos detectados: $open_count"
        echo
        if [[ -n "$open_ports" ]]; then
            echo "Puertos/servicios abiertos detectados (esto significa que el dispositivo acepta conexiones en estos puntos):"
            echo "$open_ports" | sed 's/^/  - /'
        else
            echo "Puertos/servicios abiertos detectados: ninguno visible en este perfil."
            echo "  (Puede ser buena señal, o el dispositivo puede estar filtrando conexiones.)"
        fi
        echo
        echo "HALLAZGOS (lo importante):"
        echo "--------------------------"
    } >> "$LAST_SUMMARY_FILE"

    if [[ "$open_count" -eq 0 ]]; then
        add_finding "INFO" "No se detectaron puertos abiertos en el perfil usado" \
            "Puede ser buena señal, o el dispositivo puede estar filtrando/ocultando puertos." \
            "Si es el router, confirma que la gestión no esté expuesta innecesariamente. Prueba un perfil más completo solo si hace falta."
    fi

    # Hallazgos por servicio/puerto
    if echo "$nmap_raw" | grep -qiE '^23/tcp[[:space:]]+open'; then
        add_finding "ALTO" "Telnet abierto (puerto 23)" \
            "Telnet transmite credenciales y datos sin cifrar. Es inseguro en cualquier red." \
            "Desactiva Telnet en el dispositivo y usa SSH o la consola web segura (HTTPS) si es necesario."
    fi
    if echo "$nmap_raw" | grep -qiE '^21/tcp[[:space:]]+open'; then
        if echo "$nmap_raw" | grep -qiE 'Anonymous FTP login allowed|ftp-anon'; then
            add_finding "ALTO" "FTP con acceso anónimo (puerto 21)" \
                "Permite acceso a archivos sin autenticación." \
                "Desactiva FTP anónimo o desactiva FTP si no lo necesitas."
        else
            add_finding "MEDIO" "FTP abierto (puerto 21)" \
                "FTP suele transmitir credenciales sin cifrado y expone un servicio innecesario." \
                "Desactiva FTP si no lo usas. Si lo necesitas, usa SFTP/FTPS y acceso restringido."
        fi
    fi
    if echo "$nmap_raw" | grep -qiE '^445/tcp[[:space:]]+open|^139/tcp[[:space:]]+open'; then
        add_finding "MEDIO" "Servicio SMB/compartición Windows expuesto (445/139)" \
            "Puede exponer archivos o información del sistema si está mal configurado." \
            "Usa SMB solo en red de confianza, desactiva SMBv1, aplica contraseñas fuertes y actualiza el equipo."
    fi
    if echo "$nmap_raw" | grep -qiE '^3389/tcp[[:space:]]+open'; then
        add_finding "ALTO" "Escritorio remoto (RDP 3389) expuesto" \
            "RDP es un objetivo frecuente de ataques si queda accesible." \
            "Desactívalo si no lo usas. Si lo necesitas, limita acceso por red/VPN y usa MFA/contraseña fuerte."
    fi
    if echo "$nmap_raw" | grep -qiE '^5900/tcp[[:space:]]+open'; then
        add_finding "ALTO" "VNC (5900) expuesto" \
            "VNC puede permitir control remoto; a veces tiene cifrado/autenticación débil." \
            "Desactívalo si no lo usas o restríngelo a red local/VPN con contraseña fuerte."
    fi
    if echo "$nmap_raw" | grep -qiE '^1900/udp[[:space:]]+open|^1900/tcp[[:space:]]+open|upnp'; then
        add_finding "MEDIO" "UPnP detectado (1900/UPnP)" \
            "UPnP facilita la automatización, pero ha tenido fallos graves y puede abrir puertos sin que lo notes." \
            "Si no lo necesitas, desactiva UPnP en el router. Mantén el firmware actualizado."
    fi
    if echo "$nmap_raw" | grep -qiE '^7547/tcp[[:space:]]+open'; then
        add_finding "ALTO" "Puerto TR-069/CWMP (7547) abierto" \
            "Es un canal de gestión remota usado por operadores; ha sido objetivo de abusos cuando está expuesto." \
            "Comprueba con tu operador/router si es necesario. Si puedes, desactiva gestión remota/TR-069 no esencial y actualiza firmware."
    fi
    if echo "$nmap_raw" | grep -qiE '^22/tcp[[:space:]]+open'; then
        add_finding "INFO" "SSH abierto (22)" \
            "SSH es útil para administración, pero no debería quedar expuesto innecesariamente." \
            "Si no lo usas, desactívalo. Si lo usas, contraseña fuerte o claves y actualización del dispositivo."
    fi

    # HTTP/HTTPS admin (especialmente router)
    if echo "$nmap_raw" | grep -qiE '^80/tcp[[:space:]]+open|^8080/tcp[[:space:]]+open|^8000/tcp[[:space:]]+open|^8888/tcp[[:space:]]+open|^81/tcp[[:space:]]+open'; then
        if [[ "$tipo_final" == "Router/Gateway" || "$tipo_final" == "Router/Gateway (posible)" || "${TARGET_IP:-}" == "${GATEWAY:-}" ]]; then
            add_finding "MEDIO" "Panel web de administración accesible por HTTP" \
                "La interfaz de administración del router puede ser atacada si tiene credenciales débiles o firmware vulnerable." \
                "Usa contraseña fuerte, desactiva gestión remota desde Internet, actualiza firmware y usa HTTPS si está disponible."
        else
            add_finding "INFO" "Servicio web HTTP detectado" \
                "Un panel web puede exponer información o funciones sensibles si no está protegido." \
                "Verifica si debe estar accesible, usa credenciales fuertes y mantenlo actualizado."
        fi
    fi
    if echo "$nmap_raw" | grep -qiE '^443/tcp[[:space:]]+open|^8443/tcp[[:space:]]+open'; then
        add_finding "INFO" "Servicio HTTPS detectado (443/8443)" \
            "HTTPS es mejor que HTTP, pero aún puede tener configuración TLS débil o interfaz sensible." \
                "Revisa el perfil TLS/SSL y limita acceso a la administración solo a quien lo necesite."
    fi

    # TLS débil (heurística básica sobre salida de ssl-enum-ciphers)
    if echo "$nmap_raw" | grep -qiE 'SSLv2|SSLv3|TLSv1\.0|TLSv1\.1|weak|broken|CBC|RC4|EXPORT|NULL'; then
        add_finding "MEDIO" "Posible configuración TLS débil o antigua" \
            "Protocolos/cifrados antiguos pueden facilitar ataques o degradar la seguridad." \
            "Actualiza el firmware/servicio y desactiva SSLv3/TLS 1.0/1.1 si es posible; usa TLS 1.2+."
    fi

    # DNS recursion (router)
    if echo "$nmap_raw" | grep -qiE 'Recursion: ENABLED|dns-recursion'; then
        add_finding "INFO" "DNS con recursión habilitada (visible en el escaneo)" \
            "En un router doméstico suele ser normal en red local; es problemático si queda expuesto a Internet." \
            "Asegúrate de que el DNS del router no sea accesible desde Internet (solo LAN)."
    fi

    # Puertos abiertos muchos
    if [[ "$open_count" -ge 8 ]]; then
        add_finding "INFO" "Muchos puertos abiertos ($open_count)" \
            "Cuantos más servicios expuestos, mayor superficie de ataque." \
            "Revisa cuáles son necesarios y desactiva los que no uses."
    fi

    # Nota positiva básica
    if [[ "$open_count" -gt 0 ]] && ! echo "$nmap_raw" | grep -qiE '^23/tcp[[:space:]]+open|^21/tcp[[:space:]]+open|^7547/tcp[[:space:]]+open|^3389/tcp[[:space:]]+open|^5900/tcp[[:space:]]+open'; then
        add_finding "INFO" "No se detectaron servicios críticos obvios (Telnet/FTP/RDP/VNC/TR-069)" \
            "No se vieron algunas exposiciones comunes de alto riesgo en este perfil." \
            "Aun así, mantén firmware actualizado y contraseñas fuertes."
    fi

    local veredicto altos medios infos
    veredicto=$(calcular_veredicto)
    altos=$(contar_hallazgos_severidad "ALTO")
    medios=$(contar_hallazgos_severidad "MEDIO")
    infos=$(contar_hallazgos_severidad "INFO")

    {
        echo "----------------------------------------------"
        echo "VALORACIÓN GENERAL: $veredicto"
        echo "Hallazgos: ALTO=$altos | MEDIO=$medios | INFO=$infos"
        echo
        echo "QUÉ SIGNIFICA ESTO (simple):"
        if [[ "$veredicto" == "ALTO" ]]; then
            echo "  - Se encontraron señales importantes que conviene revisar cuanto antes."
            echo "  - Prioriza cerrar servicios inseguros y actualizar el dispositivo/router."
        elif [[ "$veredicto" == "MEDIO" ]]; then
            echo "  - Hay exposiciones o ajustes mejorables. No siempre es urgente, pero conviene corregirlos."
            echo "  - Revisa especialmente administración web, UPnP y servicios que no uses."
        else
            echo "  - No se detectaron señales críticas obvias en este perfil."
            echo "  - Aun así, mantén contraseñas fuertes y firmware actualizado."
        fi
        echo
        echo "SIGUIENTE PASO RECOMENDADO:"
        if [[ "${TARGET_IP:-}" == "${GATEWAY:-}" ]]; then
            echo "  - Si este es tu router, revisa su panel: desactiva gestión remota, WPS/UPnP si no los usas y actualiza firmware."
        else
            echo "  - Si no reconoces este dispositivo, identifica qué es y limita su acceso."
            echo "  - Si es tuyo, desactiva servicios que no necesites."
        fi
        echo
        echo "NOTA: Este resumen es orientativo (no exhaustivo). Revisa la evidencia técnica antes de tomar decisiones."
    } >> "$LAST_SUMMARY_FILE"
}

# ---------- REPORTES ----------
guardar_reporte() {
    if [[ -z "${LAST_RESULT_FILE:-}" || ! -f "$LAST_RESULT_FILE" ]]; then
        log_warn "No hay resultado para guardar todavía."
        pause_enter
        return 1
    fi

    local fecha
    fecha=$(date +"%Y%m%d_%H%M")
    local base_name="localnmap4me_${LAST_TARGET:-host}_${fecha}"
    local txt="$DESKTOP_PATH/${base_name}.txt"
    local md="$DESKTOP_PATH/${base_name}.md"

    local choice guardar_md=false rc
    if elegir "Guardar reporte" "El informe se guardará en: $DESKTOP_PATH" \
        "1. Guardar TXT (recomendado)" \
        "2. Guardar TXT + Markdown" \
        "3. ↩ No guardar"; then rc=0; else rc=$?; fi
    if sin_seleccion "$rc"; then
        log_info "No se guardó el reporte."
        return 0
    fi
    choice=$SELECCION
    if stk_fzf_cancelado 0 "$choice"; then
        log_info "No se guardó el reporte."
        return 0
    fi
    case "${choice%%.*}" in
        1|2) ;;
        *) log_info "No se guardó el reporte."; return 0 ;;
    esac
    [ "${choice%%.*}" = "2" ] && guardar_md=true

    {
        echo "=================================================="
        echo " REPORTE LOCALNMAP4ME - AUDITORÍA RED LOCAL"
        echo "=================================================="
        echo "Fecha:        $(date)"
        echo "Usuario:      $REAL_USER"
        echo "Interfaz:     ${INTERFAZ:-n/d}"
        echo "Subred:       ${SUBRED:-n/d}"
        echo "Gateway:      ${GATEWAY:-n/d}"
        echo "Objetivo:     ${LAST_TARGET:-n/d}"
        echo "Tipo:         ${TARGET_TIPO:-n/d}"
        echo "Escaneo:      ${LAST_SCAN_NAME:-n/d}"
        echo "=================================================="
        echo
        if [[ -f "${LAST_SUMMARY_FILE:-}" ]]; then
            cat "$LAST_SUMMARY_FILE"
            echo
        fi
        echo "=================================================="
        echo " EVIDENCIA TÉCNICA (NMAP / SONDEOS)"
        echo "=================================================="
        echo
        cat "$LAST_RESULT_FILE"
    } > "$txt"

    chown "$REAL_USER:$GRUPO_REAL" "$txt" 2>/dev/null || true
    chmod 600 "$txt" 2>/dev/null || true
    log_ok "Reporte TXT guardado en: $txt"
    registrar_log "$LOG_INFO" "Reporte exportado: $txt"
    echo -e "${GRIS_CLARO}Incluye:${RESET} resumen para usuario + evidencia técnica (nmap)"

    if [ "$guardar_md" = true ]; then
        {
            echo "# Reporte localnmap4me"
            echo
            echo "- **Fecha:** $(date)"
            echo "- **Interfaz:** ${INTERFAZ:-n/d}"
            echo "- **Subred:** ${SUBRED:-n/d}"
            echo "- **Gateway:** ${GATEWAY:-n/d}"
            echo "- **Objetivo:** ${LAST_TARGET:-n/d}"
            echo "- **Tipo:** ${TARGET_TIPO:-n/d}"
            echo "- **Escaneo:** ${LAST_SCAN_NAME:-n/d}"
            echo
            echo "## Resumen para usuario"
            echo
            echo '```text'
            if [[ -f "${LAST_SUMMARY_FILE:-}" ]]; then
                cat "$LAST_SUMMARY_FILE"
            fi
            echo '```'
            echo
            echo "## Evidencia técnica"
            echo
            echo '```text'
            cat "$LAST_RESULT_FILE"
            echo '```'
        } > "$md"
        chown "$REAL_USER:$GRUPO_REAL" "$md" 2>/dev/null || true
        chmod 600 "$md" 2>/dev/null || true
        log_ok "Reporte Markdown guardado en: $md"
        registrar_log "$LOG_INFO" "Reporte Markdown exportado: $md"
    fi

    pause_enter
}

mostrar_resumen_pantalla() {
    if [[ -z "${LAST_SUMMARY_FILE:-}" || ! -f "$LAST_SUMMARY_FILE" ]]; then
        log_warn "No hay resumen disponible todavía."
        pause_enter
        return 1
    fi
    mostrar_banner
    echo -e "${VERDE_BRILLANTE}Acción completada:${RESET} escaneo finalizado y hallazgos analizados."
    echo
    echo -e "${BLANCO}RESULTADO DEL ANÁLISIS${RESET}"
    echo -e "${GRIS_CLARO}Objetivo:${RESET} ${LAST_TARGET:-n/d}  ${GRIS_CLARO}Tipo:${RESET} ${TARGET_TIPO:-n/d}"
    echo -e "${GRIS_CLARO}Escaneo:${RESET} ${LAST_SCAN_NAME:-n/d}"
    echo
    # sed no interpreta '\e': convertimos las variables de color de STK a
    # bytes ESC reales antes de usarlas en el lado derecho de sustituciones.
    local c_rojo c_amarillo c_verde c_azul c_blanco c_reset
    c_rojo=$(printf '%b' "$ROJO_BRILLANTE")
    c_amarillo=$(printf '%b' "$AMARILLO_BRILLANTE")
    c_verde=$(printf '%b' "$VERDE_BRILLANTE")
    c_azul=$(printf '%b' "$CIAN_BRILLANTE")
    c_blanco=$(printf '%b' "$BLANCO")
    c_reset=$(printf '%b' "$RESET")

    sed \
        -e "s/^\[ALTO\]/${c_rojo}[ALTO]${c_reset}/" \
        -e "s/^\[MEDIO\]/${c_amarillo}[MEDIO]${c_reset}/" \
        -e "s/^\[BAJO\]/${c_verde}[BAJO]${c_reset}/" \
        -e "s/^\[INFO\]/${c_azul}[INFO]${c_reset}/" \
        -e "s/^VALORACIÓN GENERAL: ALTO/${c_rojo}VALORACIÓN GENERAL: ALTO${c_reset}/" \
        -e "s/^VALORACIÓN GENERAL: MEDIO/${c_amarillo}VALORACIÓN GENERAL: MEDIO${c_reset}/" \
        -e "s/^VALORACIÓN GENERAL: BAJO/${c_verde}VALORACIÓN GENERAL: BAJO${c_reset}/" \
        -e "s/^HALLAZGOS (lo importante):/${c_blanco}HALLAZGOS (lo importante):${c_reset}/" \
        -e "s/^QUÉ SIGNIFICA ESTO (simple):/${c_blanco}QUÉ SIGNIFICA ESTO (simple):${c_reset}/" \
        -e "s/^SIGUIENTE PASO RECOMENDADO:/${c_blanco}SIGUIENTE PASO RECOMENDADO:${c_reset}/" \
        -e "s/^Puertos\/servicios abiertos detectados:/${c_blanco}Puertos\/servicios abiertos detectados:${c_reset}/" \
        "$LAST_SUMMARY_FILE"
    echo
    pause_enter
}

ver_ultimo_resumen() {
    mostrar_resumen_pantalla
}

ver_salida_tecnica() {
    if [[ -z "${LAST_RESULT_FILE:-}" || ! -f "$LAST_RESULT_FILE" ]]; then
        log_warn "No hay salida técnica disponible todavía."
        pause_enter
        return
    fi
    mostrar_banner
    echo -e "${CIAN_BRILLANTE}Salida técnica del último escaneo (${LAST_TARGET:-n/d})${RESET}"
    echo -e "${GRIS_CLARO}(Mostrando con less; pulsa 'q' para salir)${RESET}"
    echo
    less -R "$LAST_RESULT_FILE" || cat "$LAST_RESULT_FILE"
}

post_scan_menu() {
    # Mostrar resumen parseado inmediatamente al terminar la acción
    mostrar_resumen_pantalla || true

    while true; do
        local choice rc
        if elegir "Siguiente paso" "Objetivo: ${TARGET_IP:-n/d} | Escaneo: ${LAST_SCAN_NAME:-n/d}" \
            "1. Ver resumen otra vez" \
            "2. Ver salida técnica (nmap)" \
            "3. Guardar informe (TXT/Markdown)" \
            "4. Hacer otro escaneo a este dispositivo" \
            "5. ↩ Volver al menú principal"; then rc=0; else rc=$?; fi
        sin_seleccion "$rc" && return
        choice=$SELECCION
        if stk_fzf_cancelado 0 "$choice"; then return; fi
        case "${choice%%.*}" in
            1) mostrar_resumen_pantalla || true ;;
            2) ver_salida_tecnica ;;
            3) guardar_reporte ;;
            4) menu_auditoria_dispositivo; return ;;
            *) return ;;
        esac
    done
}

# ---------- MENÚS ----------
menu_auditoria_dispositivo() {
    if [[ -z "${TARGET_IP:-}" ]]; then
        log_warn "No hay objetivo seleccionado."
        pause_enter
        return
    fi

    while true; do
        mostrar_banner
        echo -e "${CIAN_BRILLANTE}Objetivo actual:${RESET} ${TARGET_IP}  ${GRIS_CLARO}(${TARGET_TIPO:-desconocido})${RESET}"
        echo -e "${GRIS_CLARO}MAC:${RESET} ${TARGET_MAC:-n/d}  ${GRIS_CLARO}Fabricante:${RESET} ${TARGET_VENDOR:-n/d}"
        echo ""

        local choice rc
        if elegir "Auditoría" "Objetivo: ${TARGET_IP} | Elige qué revisar" \
            "1. Identificación rápida (¿qué dispositivo es?)" \
            "2. Chequeo rápido de seguridad (recomendado)" \
            "3. Servicios expuestos (puertos y versiones)" \
            "4. Auditoría de router/gateway (admin, UPnP, TLS, TR-069)" \
            "5. Revisión TLS/SSL (cifrados débiles)" \
            "6. Auditoría completa (más lenta, no destructiva)" \
            "7. Cambiar dispositivo" \
            "8. ↩ Volver"; then rc=0; else rc=$?; fi
        sin_seleccion "$rc" && return
        choice=$SELECCION
        if stk_fzf_cancelado 0 "$choice"; then return; fi

        case "${choice%%.*}" in
            1) scan_identificacion; post_scan_menu ;;
            2) scan_rapido_seguridad; post_scan_menu ;;
            3) scan_servicios; post_scan_menu ;;
            4) scan_router; post_scan_menu ;;
            5) scan_tls; post_scan_menu ;;
            6) scan_completo; post_scan_menu ;;
            7) seleccionar_host_fzf || true ;;
            *) return ;;
        esac
    done
}

flujo_chequeo_rapido() {
    local choice rc
    if elegir "Chequeo rápido" "¿Qué quieres revisar primero?" \
        "1. Router / puerta de enlace (recomendado)" \
        "2. Elegir un dispositivo de la lista" \
        "3. ↩ Volver"; then rc=0; else rc=$?; fi
    sin_seleccion "$rc" && return
    choice=$SELECCION
    if stk_fzf_cancelado 0 "$choice"; then return; fi
    case "${choice%%.*}" in
        1)
            if seleccionar_gateway_como_objetivo; then
                scan_router
                post_scan_menu
            fi
            ;;
        2)
            if seleccionar_host_fzf; then
                scan_rapido_seguridad
                post_scan_menu
            fi
            ;;
    esac
}

flujo_auditar_router() {
    if seleccionar_gateway_como_objetivo; then
        local choice rc
        if elegir "Router ${GATEWAY}" "Elige acción para el gateway" \
            "1. Auditoría de router (perfil específico)" \
            "2. Chequeo rápido de seguridad" \
            "3. Identificación rápida" \
            "4. ↩ Volver"; then rc=0; else rc=$?; fi
        sin_seleccion "$rc" && return
        choice=$SELECCION
        if stk_fzf_cancelado 0 "$choice"; then return; fi
        case "${choice%%.*}" in
            1) scan_router; post_scan_menu ;;
            2) scan_rapido_seguridad; post_scan_menu ;;
            3) scan_identificacion; post_scan_menu ;;
        esac
    fi
}

menu_principal() {
    while true; do
        mostrar_banner
        local choice rc
        if elegir "localnmap4me" "Elige una acción. Al terminar verás un resumen claro." \
            "1. Escanear / redescubrir dispositivos en mi red" \
            "2. Chequeo rápido recomendado (empieza por aquí)" \
            "3. Auditar mi router (puerta de enlace)" \
            "4. Elegir un dispositivo y auditarlo" \
            "5. Ver último resumen (hallazgos explicados)" \
            "6. Guardar último informe (TXT/MD)" \
            "7. Ayuda (qué significa cada resultado)" \
            "8. ↩ Volver"; then rc=0; else rc=$?; fi
        if sin_seleccion "$rc"; then continue; fi
        choice=$SELECCION
        [ -z "$choice" ] && continue

        case "${choice%%.*}" in
            1) escanear_red_arp ;;
            2)
                # Si hay que descubrir antes, hacerlo sin menú de acciones
                # para no repetir la acción que el usuario ya eligió.
                [[ -s "$HOSTS_FILE" ]] || escanear_red_arp false
                [[ -s "$HOSTS_FILE" ]] && flujo_chequeo_rapido
                ;;
            3)
                [[ -s "$HOSTS_FILE" ]] || escanear_red_arp false
                [[ -s "$HOSTS_FILE" ]] && flujo_auditar_router
                ;;
            4)
                [[ -s "$HOSTS_FILE" ]] || escanear_red_arp false
                if seleccionar_host_fzf; then menu_auditoria_dispositivo; fi
                ;;
            5) ver_ultimo_resumen ;;
            6) guardar_reporte ;;
            7) mostrar_ayuda ;;
            *) salir ;;
        esac
    done
}

# ---------- ENTRADA ----------
mostrar_version() {
    echo "localnmap4me $VERSION"
}

mostrar_uso() {
    cat <<'USAGE'
Uso:
  sudo ./localnmap4me.sh            Inicia la auditoría interactiva (menú fzf)
  sudo ./localnmap4me.sh --help     Muestra esta ayuda
  sudo ./localnmap4me.sh --version  Muestra versión

Herramienta para auditoría básica de red local doméstica (solo redes propias/autorizadas).
USAGE
}

# Salida única del módulo: la usan la opción «Volver», SIGINT y SIGTERM.
# El guard evita imprimir dos veces el adiós si llega una segunda señal.
salir() {
    local codigo="${1:-0}"
    [ "$SALIENDO" = true ] && return
    SALIENDO=true
    registrar_log "$LOG_INFO" "Local Nmap Audit finalizado - localnmap4me v$V (codigo $codigo)"
    # stk_salir hace exit 0 cuando el módulo se ejecuta con bash; se aísla en
    # un subshell para que el código de señal (130/143) no se pierda.
    ( stk_salir "LOCALNMAP4ME" "Saliendo de LOCALNMAP4ME..." ) || true
    exit "$codigo"
}

main() {
    case "${1:-}" in
        -h|--help) mostrar_uso; exit 0 ;;
        -v|--version) mostrar_version; exit 0 ;;
    esac

    registrar_log "$LOG_INFO" "Local Nmap Audit iniciado - localnmap4me v$V"
    # El padre STK absorbe SIGINT/SIGTERM mientras corre el hijo; aquí se
    # restauran los handlers del módulo y se limpian los temporales al salir.
    # Ctrl+C => 130, SIGTERM => 143; EXIT limpia el WORKDIR en cualquier caso.
    trap 'salir 130' INT
    trap 'salir 143' TERM
    trap cleanup EXIT
    stk_caps_init
    STK_AVISOS_VISTOS[fzf_flags_antiguos]=1
    check_root
    if ! check_tools; then
        registrar_log "$LOG_ERR" "Abortado: dependencias no disponibles"
        exit 1
    fi
    # Si check_tools instaló fzf, refrescar el sondeo de capacidades.
    declare -F stk_caps_refrescar_fzf >/dev/null 2>&1 && stk_caps_refrescar_fzf
    mostrar_logo
    init_paths
    detectar_red
    escanear_red_arp
    menu_principal
}


if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
