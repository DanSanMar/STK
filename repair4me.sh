#!/bin/bash

# ==============================================================================
# REPAIR4ME - Reparación y verificación de integridad de gestores de paquetes
# ==============================================================================
# Módulo CORRECTIVO independiente, multiplicador de distros. No desbloquea
# nada: eso es UNLOCK4ME. Aquí solo se verifica y se repara, siempre guiado.
#
# Reglas:
#   1. Nada se ejecuta sin confirmación explícita (s/N, por defecto NO).
#   2. Sin TTY no se ejecuta ningún comando: solo se informa.
#   3. Toda acción se registra en la bitácora de STK y guarda su informe.
#   4. rpm-ostree es transaccional: solo se consulta su estado.
# ==============================================================================

DESCRIPCION="Reparación guiada y verificación multi-distro de gestores"
AUTOR="DanSanMar"

STK_HEADER="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/stk_header.sh"
if [ ! -f "$STK_HEADER" ]; then
    STK_HEADER=$(find /home /root /usr/local -maxdepth 5 -name "stk_header.sh" 2>/dev/null | head -n 1)
fi
if [ -f "$STK_HEADER" ]; then
    # shellcheck source=stk_header.sh
    source "$STK_HEADER"
else
    echo "❌ No se encuentra stk_header.sh. REPAIR4ME no puede iniciarse." >&2
    exit 1
fi

STK_UI_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/stk_ui_lib.sh"
[ -r "$STK_UI_LIB" ] && source "$STK_UI_LIB"

V="${STK_VERSION:?STK_VERSION no definida; carga stk_ui_lib.sh}"
VER="v ${V} · REPAIR4ME"
stk_init "REPAIR4ME" "$V" "REPARACION DE GESTORES"
stk_caps_init

LOG_FILE="/var/log/stk_mantenimiento.log"
if [ ! -w "$LOG_FILE" ] && [ ! -w "$(dirname "$LOG_FILE" 2>/dev/null)" ]; then
    LOG_FILE="${HOME:-/tmp}/.local/state/stk/stk_mantenimiento.log"
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
fi
LOG_INFO="INFO"
LOG_WARN="WARN"
LOG_ERR="ERROR"

REPORT_DIR="/var/log/repair4me"
mkdir -p "$REPORT_DIR" 2>/dev/null || true
if [ ! -w "$REPORT_DIR" ]; then
    REPORT_DIR="${HOME:-/tmp}/.local/state/stk/repair4me"
    mkdir -p "$REPORT_DIR" 2>/dev/null || true
fi

registrar_log() {
    local nivel="${1:-INFO}" mensaje="${2:-}" fecha
    fecha=$(date '+%Y-%m-%d %H:%M:%S')
    printf '[%s] [%s] [%s] - [REPAIR4ME] %s\n' \
        "$fecha" "$nivel" "${SUDO_USER:-${USER:-root}}" "$mensaje" >> "$LOG_FILE" 2>/dev/null || true
}

ok()     { pintar "$VERDE_BRILLANTE" "✔ $1"; }
alerta() { pintar "$ROJO_BRILLANTE" "⚠️ $1"; }
info()   { pintar "$AZUL" "ℹ️ $1"; }
nota()   { pintar "$GRIS_CLARO" "   $1"; }

confirmar() {
    local pregunta="${1:-¿Continuar?}" defecto="${2:-N}" respuesta="" tty_ok=false
    if : </dev/tty 2>/dev/null; then tty_ok=true; fi
    if [ "$tty_ok" != true ] && [ ! -t 0 ]; then
        alerta "Sin TTY: se rechaza la acción «$pregunta»."
        return 1
    fi
    printf '%b' "${AMARILLO}➤ ${pregunta} [$( [ "$defecto" = S ] && echo 'S/n' || echo 's/N' )]: ${RESET}" >&2
    if [ "$tty_ok" = true ]; then
        IFS= read -r respuesta </dev/tty || respuesta=""
    else
        IFS= read -r respuesta || respuesta=""
    fi
    case "${defecto,,}" in
        s) [ -z "$respuesta" ] && return 0 ;;
    esac
    case "${respuesta,,}" in
        s|si|sí) return 0 ;;
        *) return 1 ;;
    esac
}

u_ejecutar() {
    local segundos="${1:-300}"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout -k 2 "$segundos" "$@"
    else
        "$@"
    fi
}

# ==============================================================================
# LATIDO DE PROGRESO (escribe en /dev/tty; la salida del comando se captura)
# ==============================================================================
SPINNER_PID=""
SPINNER_TTY=""
spinner_detener() {
    [ -n "$SPINNER_PID" ] || return 0
    kill "$SPINNER_PID" 2>/dev/null || true
    wait "$SPINNER_PID" 2>/dev/null || true
    SPINNER_PID=""
    if [ -n "$SPINNER_TTY" ]; then
        printf '\r\e[K' > "$SPINNER_TTY" 2>/dev/null || true
        SPINNER_TTY=""
    fi
}
spinner_iniciar() {
    local fase="$1" inicio
    spinner_detener
    if : >/dev/tty 2>/dev/null; then
        SPINNER_TTY=/dev/tty
    elif [ -t 2 ]; then
        SPINNER_TTY=/dev/stderr
    else
        return 0
    fi
    inicio=$(date +%s 2>/dev/null || echo 0)
    (
        local ahora
        while :; do
            sleep 1 2>/dev/null || break
            ahora=$(date +%s 2>/dev/null || echo 0)
            printf '\r\e[K  ⏱  %s · %ss' "$fase" "$(( ahora - inicio ))" \
                > "$SPINNER_TTY" 2>/dev/null || break
        done
    ) </dev/null >/dev/null 2>&1 &
    SPINNER_PID=$!
}
trap 'spinner_detener' INT TERM EXIT

# ==============================================================================
# DETECCIÓN MULTI-DISTRO
# ==============================================================================
declare -A GESTOR_NOMBRE=(
    [apt]="APT / dpkg (Debian, Ubuntu, Linux Mint, Kali…)"
    [dnf]="DNF (Fedora, RHEL, Rocky, Alma…)"
    [rpm]="RPM (base de datos de paquetes)"
    [pacman]="Pacman (Arch, Manjaro…)"
    [zypper]="Zypper (openSUSE, SLES)"
    [apk]="APK (Alpine)"
    [rpm-ostree]="rpm-ostree (sistema inmutable / OSTree)"
)

gestor_principal() {
    if [ "${IMMUTABLE:-false}" = true ] || command -v rpm-ostree >/dev/null 2>&1; then
        printf 'rpm-ostree'
    elif command -v apt-get >/dev/null 2>&1; then
        printf 'apt'
    elif command -v dnf5 >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1; then
        printf 'dnf'
    elif command -v zypper >/dev/null 2>&1; then
        printf 'zypper'
    elif command -v pacman >/dev/null 2>&1; then
        printf 'pacman'
    elif command -v apk >/dev/null 2>&1; then
        printf 'apk'
    elif command -v rpm >/dev/null 2>&1; then
        printf 'rpm'
    else
        printf 'desconocido'
    fi
}

GESTOR_PRINCIPAL=""
declare -a GESTORES=()
detectar_gestores() {
    local g
    GESTOR_PRINCIPAL=$(gestor_principal)
    GESTORES=()
    [ "$GESTOR_PRINCIPAL" != "desconocido" ] && GESTORES+=("$GESTOR_PRINCIPAL")
    for g in apt dnf rpm pacman zypper apk rpm-ostree; do
        case " ${GESTORES[*]} " in *" $g "*) continue ;; esac
        command -v "$g" >/dev/null 2>&1 && GESTORES+=("$g")
    done
}

elegir_gestor() {
    local actual="${1:-}" g i opciones=""
    [ -n "$actual" ] && { printf '%s' "$actual"; return 0; }
    [ ${#GESTORES[@]} -eq 1 ] && { printf '%s' "${GESTORES[0]}"; return 0; }
    i=0
    for g in "${GESTORES[@]}"; do
        i=$(( i + 1 ))
        opciones+="$i. ${GESTOR_NOMBRE[$g]:-$g}\n"
    done
    local sel
    sel=$(printf '%b' "$opciones" | stk_fzf_menu "Seleccione gestor" "REPAIR4ME" 14) || return 1
    [ -z "$sel" ] && return 1
    i=${sel%%.*}
    [[ "$i" =~ ^[0-9]+$ ]] || return 1
    [ "$i" -ge 1 ] && [ "$i" -le ${#GESTORES[@]} ] || return 1
    printf '%s' "${GESTORES[$(( i - 1 ))]}"
}

# ==============================================================================
# VERIFICACIÓN Y REPARACIÓN POR GESTOR
# ==============================================================================
reparaciones_de() {
    case "$1" in
        apt)
            printf '%s\n' \
                '60|Comprobar cola de dpkg (dpkg --audit)|dpkg --audit' \
                '300|Verificar integridad de archivos (dpkg -V)|dpkg -V' \
                '900|Configurar paquetes pendientes (dpkg --configure -a)|dpkg --configure -a' \
                '900|Reparar dependencias rotas (apt-get -f install)|apt-get -f install -y'
            ;;
        dnf)
            printf '%s\n' \
                '300|Verificar paquetes y dependencias (dnf check)|dnf check' \
                '600|Verificar archivos de paquetes (rpm -Va)|rpm -Va --quiet' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb'
            ;;
        rpm)
            printf '%s\n' \
                '300|Verificar paquetes RPM (rpm -Va)|rpm -Va --quiet' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb'
            ;;
        pacman)
            printf '%s\n' \
                '600|Verificar integridad (pacman -Qkk)|pacman -Qkk'
            ;;
        zypper)
            printf '%s\n' \
                '600|Verificar dependencias (zypper verify)|zypper --non-interactive verify' \
                '600|Verificar archivos de paquetes (rpm -Va)|rpm -Va --quiet' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb'
            ;;
        apk)
            printf '%s\n' \
                '180|Auditar cambios en el sistema (apk audit)|apk audit' \
                '600|Reparar paquetes APK (apk fix)|apk fix'
            ;;
        rpm-ostree)
            printf '%s\n' '60|Estado de transacciones (solo lectura)|rpm-ostree status'
            ;;
    esac
}

es_verificador() {
    case "$1" in
        'dpkg --audit'|'dpkg -V'|'pacman -Qkk'|'rpm -Va --quiet'|'dnf check'|'apk audit'|'zypper --non-interactive verify'|'rpm-ostree status') return 0 ;;
    esac
    return 1
}

extraer_paquetes_pacman() {
    local salida="$1" dir pkg
    {
        printf '%s\n' "$salida" | sed -nE 's/^advertencia: ([^:]+):.*/\1/p'
        while IFS= read -r dir; do
            [ -n "$dir" ] || continue
            while IFS= read -r pkg; do
                case "$dir" in "$pkg"-*) printf '%s\n' "$pkg"; break ;; esac
            done < <(pacman -Qq 2>/dev/null)
        done < <(printf '%s\n' "$salida" | sed -nE 's@.*/var/lib/pacman/local/([^/]+)/files.*@\1@p')
    } | sort -u
}

extraer_paquetes_rpm() {
    local salida="$1" archivo pkg
    {
        while IFS= read -r archivo; do
            [ -n "$archivo" ] || continue
            [ "${archivo:0:1}" = / ] || continue
            pkg=$(rpm -qf -- "$archivo" 2>/dev/null | head -n 1)
            [ -n "$pkg" ] || continue
            case "$pkg" in *"not owned by"*|*"no es propiedad"*) continue ;; esac
            printf '%s\n' "$pkg"
        done < <(printf '%s\n' "$salida" | awk '{print $NF}' | sort -u | head -n 40)
    } | sort -u
}

extraer_paquetes_deb() {
    local salida="$1" archivo pkg
    {
        while IFS= read -r archivo; do
            [ -n "$archivo" ] || continue
            [ "${archivo:0:1}" = / ] || continue
            pkg=$(dpkg -S -- "$archivo" 2>/dev/null | head -n 1)
            pkg=${pkg%%:*}
            [ -n "$pkg" ] || continue
            printf '%s\n' "$pkg"
        done < <(printf '%s\n' "$salida" | awk '{print $NF}' | sort -u | head -n 40)
    } | sort -u
}

comando_remediacion() {
    local gestor="$1" paquetes="$2"
    [ -n "$paquetes" ] || return 1
    case "$gestor" in
        apt)    printf 'apt-get install --reinstall -y %s' "$paquetes" ;;
        pacman) printf 'pacman -S %s' "$paquetes" ;;
        dnf)    printf 'dnf -y reinstall %s' "$paquetes" ;;
        rpm)
            if command -v dnf >/dev/null 2>&1; then
                printf 'dnf -y reinstall %s' "$paquetes"
            elif command -v zypper >/dev/null 2>&1; then
                printf 'zypper --non-interactive install --force %s' "$paquetes"
            else
                printf 'rpm -Uvh --force %s' "$paquetes"
            fi
            ;;
        zypper) printf 'zypper --non-interactive install --force %s' "$paquetes" ;;
        *) return 1 ;;
    esac
}

PASO_SALIDA=""
PASO_RC=0
PASOS_EJECUTADOS=0
ejecutar_paso() {
    local seg="$1" label="$2" cmd="$3" gestor="$4"
    local salida rc archivo="" total=0 avisos=0 errores=0 alterados=0 patron inicio fin
    patron='advertencia|warning|error:|archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files'
    inicio=$(date +%s 2>/dev/null || echo 0)

    spinner_iniciar "$label"
    salida=$(
        DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a UCF_FORCE_CONFFOLD=1 \
        u_ejecutar "$seg" bash -c "$cmd" 2>&1
    )
    rc=$?
    spinner_detener
    fin=$(date +%s 2>/dev/null || echo 0)
    PASO_SALIDA="$salida"
    PASO_RC=$rc
    PASOS_EJECUTADOS=$(( PASOS_EJECUTADOS + 1 ))
    nota "Duración: $(( fin - inicio ))s"

    if [ -n "$salida" ]; then
        archivo="$REPORT_DIR/${gestor}_$(date '+%Y%m%d_%H%M%S')_$$.log"
        if printf '%s\n' "$salida" > "$archivo" 2>/dev/null; then
            chmod 640 "$archivo" 2>/dev/null
        else
            archivo=""
        fi
        total=$(printf '%s\n' "$salida" | wc -l)
        avisos=$(printf '%s\n' "$salida" | grep -ciE 'advertencia|warning' 2>/dev/null || true)
        errores=$(printf '%s\n' "$salida" | grep -ci 'error:' 2>/dev/null || true)
        alterados=$(printf '%s\n' "$salida" | grep -ciE 'archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files' 2>/dev/null || true)
        [[ "$avisos" =~ ^[0-9]+$ ]] || avisos=0
        [[ "$errores" =~ ^[0-9]+$ ]] || errores=0
        [[ "$alterados" =~ ^[0-9]+$ ]] || alterados=0

        if [ $(( avisos + errores + alterados )) -gt 0 ]; then
            printf '%s\n' "$salida" | grep -iE "$patron" | head -n 12 | sed 's/^/    /'
        else
            printf '%s\n' "$salida" | head -n 12 | sed 's/^/    /'
        fi
        [ "$total" -gt 12 ] && nota "... $total líneas en total; informe completo: ${archivo:-no se pudo guardar}"
    fi

    if [ "$rc" -eq 0 ]; then
        ok "Paso completado: $label"
        registrar_log "$LOG_INFO" "Paso OK ($gestor): $cmd"
    elif [ "$rc" -eq 1 ] && [ $(( avisos + errores + alterados )) -gt 0 ]; then
        pintar "$AMARILLO_BRILLANTE" "⚠ Paso con avisos (código 1): $label"
        nota "Resumen: $avisos aviso(s), $errores error(es), $alterados paquete(s) con archivos alterados."
        registrar_log "$LOG_WARN" "Verificación con avisos ($gestor, rc=$rc, avisos=$avisos, errores=$errores, alterados=$alterados): $cmd. Informe: ${archivo:-ninguno}"
    else
        alerta "Paso terminó con código $rc: $label"
        registrar_log "$LOG_ERR" "Paso con código $rc ($gestor): $cmd. Informe: ${archivo:-ninguno}"
    fi
    return "$rc"
}

ofrecer_remediacion() {
    local gestor="$1" salida="$2" paquetes="" cmd=""
    case "$gestor" in
        apt)            paquetes=$(extraer_paquetes_deb "$salida") ;;
        pacman)         paquetes=$(extraer_paquetes_pacman "$salida") ;;
        dnf|rpm|zypper) paquetes=$(extraer_paquetes_rpm "$salida") ;;
    esac
    paquetes=$(printf '%s\n' "$paquetes" | sed '/^$/d' | sort -u | head -n 20 | tr '\n' ' ')
    paquetes=${paquetes% }
    [ -n "$paquetes" ] || { nota "No se han podido identificar paquetes concretos; no se propone reinstalación automática."; return 0; }

    cmd=$(comando_remediacion "$gestor" "$paquetes") || return 0
    echo ""
    echo -e " ${AZUL_BRILLANTE}Paquetes con incidencias:${RESET} $paquetes"
    nota "La reinstalación puede sobrescribir configuraciones locales (.pacnew/.pacsave)."
    nota "Remediación propuesta: $cmd"
    if confirmar "¿Reinstalar esos paquetes ahora?" N; then
        registrar_log "$LOG_WARN" "Remediación aceptada ($gestor): $cmd"
        ejecutar_paso 900 "Reinstalar paquetes con incidencias" "$cmd" "$gestor"
    else
        registrar_log "$LOG_INFO" "Remediación propuesta y rechazada ($gestor): $cmd"
    fi
}

reparar_gestor() {
    local gestor
    gestor=$(elegir_gestor "${1:-}") || {
        alerta "No se ha podido seleccionar ningún gestor para reparar."
        return 1
    }
    [ -n "$gestor" ] || { alerta "Gestor vacío: no se ejecuta ninguna reparación."; return 1; }

    stk_limpiar
    stk_header
    echo -e " ${MAGENTA}--- REPARACIÓN: ${GESTOR_NOMBRE[$gestor]:-$gestor} ---${RESET}"
    echo -e " ${GRIS_CLARO}Cada comando se propone por separado. Nada se ejecuta sin tu 's'.${RESET}"
    [ "$gestor" = "rpm-ostree" ] && nota "rpm-ostree es transaccional: no hay lock ni reparación dpkg/rpm."

    local seg label cmd
    while IFS='|' read -r seg label cmd; do
        [ -n "$cmd" ] || continue
        echo ""
        echo -e " ${AZUL_BRILLANTE}➤ $label${RESET}"
        nota "Comando: $cmd  (timeout ${seg}s)"
        if ! confirmar "¿Ejecutar este paso?" N; then
            registrar_log "$LOG_INFO" "Paso omitido: $label ($gestor)."
            continue
        fi
        ejecutar_paso "$seg" "$label" "$cmd" "$gestor"
        if [ "$PASO_RC" -ne 0 ] && es_verificador "$cmd"; then
            ofrecer_remediacion "$gestor" "$PASO_SALIDA"
        fi
    done < <(reparaciones_de "$gestor")
}

mostrar_ayuda() {
    echo -e "${CIAN}REPAIR4ME ${VER} - ${DESCRIPCION}${RESET}"
    echo -e "${BLANCO}Autor:${RESET} ${AUTOR}"
    echo ""
    echo -e "${AMARILLO}Uso:${RESET} bash $0 [OPCIÓN]"
    echo ""
    echo -e "  ${VERDE}--gestor, -g GESTOR${RESET} Reparar un gestor concreto sin elegir."
    echo -e "  ${VERDE}--stk-header${RESET}       Uso interno para cabeceras vivas de FZF."
    echo -e "  ${VERDE}--help${RESET}              Muestra esta ayuda."
    echo ""
    echo -e "${AZUL}Verificación por gestor:${RESET}"
    echo "  APT/dpkg : dpkg --audit, dpkg -V  → apt-get install --reinstall"
    echo "  DNF/RPM  : dnf check, rpm -Va     → dnf reinstall"
    echo "  Pacman   : pacman -Qkk            → pacman -S"
    echo "  Zypper   : zypper verify, rpm -Va → zypper install --force"
    echo "  APK      : apk audit              → apk fix"
    echo "  OSTree   : rpm-ostree status (solo lectura)"
    echo ""
    echo -e "${ROJO_BRILLANTE}Requiere root. No desbloquea, no reinicia servicios ni el sistema.${RESET}"
}

punto_entrada() {
    if [ "$(id -u)" -ne 0 ]; then
        echo -e "${ROJO_BRILLANTE}❌ REPAIR4ME necesita privilegios de root.${RESET}" >&2
        echo -e "${AMARILLO}   Ejecuta STK con sudo, o prueba: sudo bash $0${RESET}" >&2
        return 1
    fi

    local gestor=""
    case "${1:-}" in
        --help|-h) mostrar_ayuda; return 0 ;;
        --stk-header) stk_header; return 0 ;;
        --gestor|-g) gestor="${2:-}" ;;
    esac

    registrar_log "$LOG_INFO" "REPAIR4ME iniciado."
    if [ "$STK_CAP_TTY" != true ]; then
        alerta "Sin TTY: no se ejecutan reparaciones. Usa STK en una terminal."
        return 0
    fi

    # Al volver de un menú FZF puede quedar un Enter pendiente en el tty: si
    # no se descarta, la primera confirmación se consume sola y el módulo
    # parece no haber hecho nada. Se vacía el buffer antes de empezar.
    if : </dev/tty 2>/dev/null; then
        local descartados=0
        while [ "$descartados" -lt 20 ] && IFS= read -r -t 0.05 -n 1 _ </dev/tty 2>/dev/null; do
            descartados=$(( descartados + 1 ))
        done
    fi

    local rc=0
    detectar_gestores
    reparar_gestor "$gestor" || rc=$?

    echo ""
    nota "Pasos ejecutados: $PASOS_EJECUTADOS · informes en $REPORT_DIR"
    registrar_log "$LOG_INFO" "REPAIR4ME finalizado (pasos ejecutados: $PASOS_EJECUTADOS, código $rc)."
    stk_volver_menu "Presione Enter para volver al menú de Software..."
    stk_salir "REPAIR4ME" "Saliendo de REPAIR4ME..."
    return "$rc"
}

# Permite `source repair4me.sh` en pruebas sin disparar la reparación.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    punto_entrada "$@"
    exit $?
fi
