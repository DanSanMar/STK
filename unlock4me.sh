#!/bin/bash

# ==============================================================================
# UNLOCK4ME - Desbloqueo guiado de gestores de paquetes (multi-distro)
# ==============================================================================
# Módulo CORRECTIVO. No hace nada de forma automática: diagnostica, espera y
# propone TERM/KILL, retirada de lock y reparación, siempre con confirmación
# explícita (s/N, por defecto NO). Cada cambio queda en la bitácora de STK.
#
# Reglas de seguridad (innegociables):
#   1. Nunca se retira un lock mientras haya un proceso vivo que lo use.
#   2. Nunca se envían señales a procesos en estado D (I/O no interrumpible).
#   3. Nunca se toca PID 1, el propio módulo ni sus ascendientes.
#   4. rpm-ostree es transaccional: no se le aplican locks de dpkg/rpm.
#   5. Sin TTY no se ejecuta ninguna acción destructiva: solo se informa.
# ==============================================================================

DESCRIPCION="Desbloqueo guiado y explicativo de gestores de paquetes"
AUTOR="DanSanMar"

# --- LIBRERÍAS COMPARTIDAS (paleta, menús FZF, cabecera y compatibilidad) ---
STK_HEADER="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/stk_header.sh"
if [ ! -f "$STK_HEADER" ]; then
    STK_HEADER=$(find /home /root /usr/local -maxdepth 5 -name "stk_header.sh" 2>/dev/null | head -n 1)
fi
if [ -f "$STK_HEADER" ]; then
    # shellcheck source=stk_header.sh
    source "$STK_HEADER"
else
    echo "❌ No se encuentra stk_header.sh. UNLOCK4ME no puede iniciarse." >&2
    exit 1
fi

STK_UI_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/stk_ui_lib.sh"
[ -r "$STK_UI_LIB" ] && source "$STK_UI_LIB"

V="${STK_VERSION:?STK_VERSION no definida; carga stk_ui_lib.sh}"
VER="v ${V} · UNLOCK4ME"
stk_init "UNLOCK4ME" "$V" "GUIA DE DESBLOQUEO"
stk_caps_init

# --- BITÁCORA (misma ruta que STK, con etiqueta de módulo) ---
LOG_FILE="/var/log/stk_mantenimiento.log"
if [ ! -w "$LOG_FILE" ] && [ ! -w "$(dirname "$LOG_FILE" 2>/dev/null)" ]; then
    LOG_FILE="${HOME:-/tmp}/.local/state/stk/stk_mantenimiento.log"
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
fi
LOG_INFO="INFO"
LOG_WARN="WARN"
LOG_ERR="ERROR"

# Informes completos de los pasos de reparación/verificación.
REPORT_DIR="/var/log/unlock4me"
mkdir -p "$REPORT_DIR" 2>/dev/null || true
if [ ! -w "$REPORT_DIR" ]; then
    REPORT_DIR="${HOME:-/tmp}/.local/state/stk/unlock4me"
    mkdir -p "$REPORT_DIR" 2>/dev/null || true
fi

registrar_log() {
    local nivel="${1:-INFO}" mensaje="${2:-}" fecha
    fecha=$(date '+%Y-%m-%d %H:%M:%S')
    printf '[%s] [%s] [%s] - [UNLOCK4ME] %s\n' \
        "$fecha" "$nivel" "${SUDO_USER:-${USER:-root}}" "$mensaje" >> "$LOG_FILE" 2>/dev/null || true
}

ok()      { pintar "$VERDE_BRILLANTE" "✔ $1"; }
alerta()  { pintar "$ROJO_BRILLANTE" "⚠️ $1"; }
info()    { pintar "$AZUL" "ℹ️ $1"; }
nota()    { pintar "$GRIS_CLARO" "   $1"; }

separador() {
    local ancho
    ancho=$(stk_detectar_columnas)
    [ "$ancho" -gt 120 ] && ancho=120
    printf '%s' "$(stk_repetir '━' "$ancho")"
}

recortar() { stk_recortar "$1" "${2:-50}"; }

# ==============================================================================
# 1. CONFIRMACIÓN Y EJECUCIÓN SEGURA
# ==============================================================================

#confirmar PREGUNTA [S|N]  -> 0 = aceptado, 1 = rechazado
confirmar() {
    local pregunta="${1:-¿Continuar?}" defecto="${2:-N}" respuesta="" tty_ok=false
    # `-r /dev/tty` solo mira permisos: con sudo sin terminal de control el
    # dispositivo existe pero no se puede abrir. Se comprueba abriendo.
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

# Timeout portable: si no hay `timeout`, no se inventa sustituto.
u_ejecutar() {
    local segundos="${1:-300}"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout -k 2 "$segundos" "$@"
    else
        "$@"
    fi
}

# Ctrl+C / SIGTERM: marcar interrupción, nunca dejar una señal a medias.
UNLOCK_INTERRUMPIDO=false
trap 'UNLOCK_INTERRUMPIDO=true; registrar_log "$LOG_WARN" "Interrumpido por el usuario (se detiene la secuencia guiada)." ' INT TERM

# ==============================================================================
# 2. MAPA MULTI-DISTRO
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

TODOS_LOS_PROCESOS=(
    apt apt-get dpkg aptitude unattended-upgr
    dnf dnf5 yum rpm
    zypper pacman apk rpm-ostree
)

gestor_de_proceso() {
    case "$1" in
        apt|apt-get|dpkg|aptitude|unattended-upgr) printf 'apt' ;;
        dnf|dnf5)                                  printf 'dnf' ;;
        yum|rpm)                                   printf 'rpm' ;;
        zypper)                                    printf 'zypper' ;;
        pacman)                                    printf 'pacman' ;;
        apk)                                       printf 'apk' ;;
        rpm-ostree)                                printf 'rpm-ostree' ;;
        *)                                         printf 'otro' ;;
    esac
}

locks_de() {
    case "$1" in
        apt)
            printf '%s\n' /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock \
                          /var/cache/apt/archives/lock /var/lib/apt/lists/lock ;;
        dnf)
            printf '%s\n' /var/cache/dnf/dnf.lock /var/lib/dnf/dnf.lock \
                          /run/dnf.pid /var/run/dnf.pid ;;
        rpm)
            printf '%s\n' /var/lib/rpm/.rpm.lock ;;
        pacman)
            printf '%s\n' /var/lib/pacman/db.lck ;;
        zypper)
            printf '%s\n' /run/zypp.pid /var/run/zypp.pid /var/lib/zypp/zypp.lock ;;
        apk)
            printf '%s\n' /lib/apk/db/lock /var/lib/apk/db/lock ;;
        rpm-ostree)
            : ;;  # Transaccional: no hay lock de fichero comparable.
    esac
}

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
        case " ${GESTORES[*]} " in
            *" $g "*) continue ;;
        esac
        if command -v "$g" >/dev/null 2>&1; then
            GESTORES+=("$g")
            continue
        fi
        # Un lock presente delata al gestor aunque el binario no esté en PATH.
        while IFS= read -r ruta; do
            [ -n "$ruta" ] || continue
            if [ -e "$ruta" ]; then
                GESTORES+=("$g")
                break
            fi
        done < <(locks_de "$g")
    done
}

# ==============================================================================
# 3. ESCANEO (SOLO LECTURA)
# ==============================================================================

declare -a PROC_PID=() PROC_USUARIO=() PROC_ESTADO=() PROC_TIEMPO=()
declare -a PROC_GESTOR=() PROC_COMANDO=() PROC_MATABLE=()

pids_de() {
    if command -v pgrep >/dev/null 2>&1; then
        pgrep -x "$1" 2>/dev/null
    else
        ps -eo pid=,comm= 2>/dev/null | awk -v n="$1" '$2 == n { print $1 }'
    fi
}

# PID 1 y la cadena de ascendientes de este módulo nunca son objetivos.
declare -A UNLOCK_ANCESTROS=()
cargar_ascendientes() {
    local pid=$$ ppid i
    UNLOCK_ANCESTROS=()
    UNLOCK_ANCESTROS[1]=1
    for (( i=0; i<20; i++ )); do
        [ -z "$pid" ] && break
        [ "$pid" = "0" ] && break
        [ "$pid" = "1" ] && break
        UNLOCK_ANCESTROS[$pid]=1
        ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d '[:space:]')
        [ -z "$ppid" ] && break
        [ "$ppid" = "$pid" ] && break
        pid=$ppid
    done
}
cargar_ascendientes

escanear_procesos() {
    PROC_PID=(); PROC_USUARIO=(); PROC_ESTADO=(); PROC_TIEMPO=()
    PROC_GESTOR=(); PROC_COMANDO=(); PROC_MATABLE=()

    local nombre pid estado usuario tiempo cmd gestor matable
    for nombre in "${TODOS_LOS_PROCESOS[@]}"; do
        while IFS= read -r pid; do
            [ -n "$pid" ] || continue
            [ "$pid" = "$$" ] && continue
            estado=$(ps -o stat= -p "$pid" 2>/dev/null | tr -d '[:space:]')
            [ -n "$estado" ] || continue
            usuario=$(ps -o user= -p "$pid" 2>/dev/null | tr -d ' ')
            tiempo=$(ps -o etime= -p "$pid" 2>/dev/null | tr -d ' ')
            cmd=$(ps -o args= -p "$pid" 2>/dev/null)
            gestor=$(gestor_de_proceso "$nombre")
            # D = espera I/O irrompible; Z/X = ya muerto. Ninguno es objetivo.
            case "${estado:0:1}" in
                D|Z|X|I) matable=false ;;
                *)       matable=true ;;
            esac
            [ "${UNLOCK_ANCESTROS[$pid]:-0}" = 1 ] && matable=false
            PROC_PID+=("$pid")
            PROC_USUARIO+=("${usuario:-?}")
            PROC_ESTADO+=("$estado")
            PROC_TIEMPO+=("${tiempo:-?}")
            PROC_GESTOR+=("$gestor")
            PROC_COMANDO+=("${cmd:-$nombre}")
            PROC_MATABLE+=("$matable")
        done < <(pids_de "$nombre")
    done
}

declare -a LOCK_RUTA=() LOCK_GESTOR=() LOCK_POSEEDOR=() LOCK_FECHA=()

poseedores_de() {
    local ruta="$1" salida=""
    if command -v fuser >/dev/null 2>&1; then
        salida=$(fuser "$ruta" 2>/dev/null | awk '{for (i=1;i<=NF;i++){gsub(/[^0-9]/,"",$i); if ($i!="") print $i}}')
    fi
    if [ -z "$salida" ] && command -v lsof >/dev/null 2>&1; then
        salida=$(lsof -t -- "$ruta" 2>/dev/null)
    fi
    printf '%s' "$salida"
}

escanear_locks() {
    LOCK_RUTA=(); LOCK_GESTOR=(); LOCK_POSEEDOR=(); LOCK_FECHA=()
    local g ruta fecha poseedor
    for g in "${GESTORES[@]}"; do
        while IFS= read -r ruta; do
            [ -n "$ruta" ] || continue
            [ -e "$ruta" ] || continue
            fecha=$(stat -c '%y' "$ruta" 2>/dev/null | cut -d. -f1)
            [ -n "$fecha" ] || fecha=$(date -r "$ruta" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
            poseedor=$(poseedores_de "$ruta")
            LOCK_RUTA+=("$ruta")
            LOCK_GESTOR+=("$g")
            LOCK_POSEEDOR+=("${poseedor:-—}")
            LOCK_FECHA+=("${fecha:-?}")
        done < <(locks_de "$g")
    done
}

# Veredicto global: libre | riesgo_d | activo | lock_huerfano
DIAG_ESTADO="libre"
DIAG_TEXTO=""

calcular_veredicto() {
    local i vivos=0 estado_d=0
    for (( i=0; i<${#PROC_PID[@]}; i++ )); do
        [ "${PROC_ESTADO[$i]:0:1}" = D ] && estado_d=$(( estado_d + 1 ))
        [ "${PROC_MATABLE[$i]}" = true ] && vivos=$(( vivos + 1 ))
    done
    if [ "$estado_d" -gt 0 ]; then
        DIAG_ESTADO="riesgo_d"
        DIAG_TEXTO="Hay $estado_d proceso(s) en estado D (espera de I/O): NO es seguro forzarlos."
    elif [ "$vivos" -gt 0 ]; then
        DIAG_ESTADO="activo"
        DIAG_TEXTO="Hay $vivos proceso(s) de gestor en ejecución: se puede proponer TERM/KILL."
    elif [ ${#LOCK_RUTA[@]} -gt 0 ]; then
        DIAG_ESTADO="lock_huerfano"
        DIAG_TEXTO="No hay procesos vivos, pero quedan ${#LOCK_RUTA[@]} lock(s): son huérfanos."
    else
        DIAG_ESTADO="libre"
        DIAG_TEXTO="No hay bloqueos activos ni locks de gestores."
    fi
}

# dpkg puede tener trabajo pendiente aunque no haya proceso vivo.
cola_dpkg() {
    if [ -d /var/lib/dpkg/updates ] && [ -n "$(ls -A /var/lib/dpkg/updates 2>/dev/null)" ]; then
        printf 'sí (hay archivos en /var/lib/dpkg/updates)'
        return
    fi
    if command -v dpkg >/dev/null 2>&1; then
        local salida
        salida=$(u_ejecutar 60 dpkg --audit 2>/dev/null)
        [ -n "$salida" ] && printf 'sí (dpkg --audit reporta incidencias)' && return
    fi
    printf 'no'
}

# ==============================================================================
# 4. PANTALLAS
# ==============================================================================

diagnosticar() {
    escanear_procesos
    escanear_locks
    calcular_veredicto

    stk_limpiar
    stk_header
    echo -e " ${MAGENTA}--- DIAGNÓSTICO DE BLOQUEOS (solo lectura) ---${RESET}"
    echo -e " ${AMARILLO}Gestor principal:${RESET} ${BLANCO}${GESTOR_PRINCIPAL}${RESET}"
    echo -e " ${AMARILLO}Gestores detectados:${RESET} ${BLANCO}${GESTORES[*]:-ninguno}${RESET}"
    echo -e " ${AMARILLO}Cola dpkg pendiente:${RESET} ${BLANCO}$(cola_dpkg)${RESET}"
    echo ""

    if [ ${#PROC_PID[@]} -eq 0 ]; then
        echo -e " ${VERDE}✔ No hay procesos de gestores de paquetes en ejecución.${RESET}"
    else
        echo -e " ${AZUL_BRILLANTE}Procesos de gestores detectados (${#PROC_PID[@]}):${RESET}"
        printf ' %-8s %-12s %-7s %-11s %-12s %s\n' "PID" "USUARIO" "ESTADO" "TIEMPO" "GESTOR" "COMANDO"
        local i
        for (( i=0; i<${#PROC_PID[@]}; i++ )); do
            printf ' %-8s %-12s %-7s %-11s %-12s %s\n' \
                "${PROC_PID[$i]}" "$(recortar "${PROC_USUARIO[$i]}" 12)" \
                "${PROC_ESTADO[$i]}" "$(recortar "${PROC_TIEMPO[$i]}" 11)" \
                "${PROC_GESTOR[$i]}" "$(recortar "${PROC_COMANDO[$i]}" 55)"
            if [ "${PROC_MATABLE[$i]}" != true ]; then
                nota "${PROC_PID[$i]}: estado ${PROC_ESTADO[$i]} → se excluye de señales (D/I/Z/X)."
            fi
        done
    fi
    echo ""

    if [ ${#LOCK_RUTA[@]} -eq 0 ]; then
        echo -e " ${VERDE}✔ No hay ficheros de lock de gestores.${RESET}"
    else
        echo -e " ${AZUL_BRILLANTE}Locks presentes (${#LOCK_RUTA[@]}):${RESET}"
        printf ' %-42s %-13s %-16s %s\n' "RUTA" "POSEEDOR" "GESTOR" "FECHA"
        local j
        for (( j=0; j<${#LOCK_RUTA[@]}; j++ )); do
            printf ' %-42s %-13s %-16s %s\n' \
                "$(recortar "${LOCK_RUTA[$j]}" 42)" \
                "$(recortar "${LOCK_POSEEDOR[$j]}" 13)" \
                "${LOCK_GESTOR[$j]}" "${LOCK_FECHA[$j]}"
        done
    fi
    echo ""
    echo -e " ${CIAN}$(separador)${RESET}"
    case "$DIAG_ESTADO" in
        libre)        ok "Veredicto: $DIAG_TEXTO" ;;
        activo)       pintar "$AMARILLO_BRILLANTE" "⚠ Veredicto: $DIAG_TEXTO" ;;
        lock_huerfano) pintar "$AMARILLO" "⚠ Veredicto: $DIAG_TEXTO" ;;
        riesgo_d)     alerta "Veredicto: $DIAG_TEXTO" ;;
    esac
    echo ""
}

# ==============================================================================
# 5. ACCIONES GUIADAS
# ==============================================================================

esperar_accion() {
    local segundos="${1:-60}" resto i
    for (( i=0; i<segundos; i+=5 )); do
        escanear_procesos
        [ ${#PROC_PID[@]} -eq 0 ] && return 0
        [ "$UNLOCK_INTERRUMPIDO" = true ] && return 130
        resto=$(( segundos - i ))
        printf '\r %b' "${CIAN}⏳ Esperando a que el gestor termine... ${resto}s restantes (Ctrl+C para cancelar)${RESET}" >&2
        sleep 5
    done
    printf '\n' >&2
    escanear_procesos
    [ ${#PROC_PID[@]} -eq 0 ]
}

enviar_senal() {
    local senal="$1" i pid gestor cmd
    local -a objetivo=()

    escanear_procesos
    for (( i=0; i<${#PROC_PID[@]}; i++ )); do
        [ "${PROC_MATABLE[$i]}" = true ] || continue
        objetivo+=("$i")
    done

    if [ ${#objetivo[@]} -eq 0 ]; then
        pintar "$AMARILLO" "No hay procesos susceptibles de recibir $senal (los bloqueos son D/I/Z/X)."
        return 0
    fi

    echo ""
    echo -e " ${ROJO_BRILLANTE}Se enviará ${senal} a ${#objetivo[@]} proceso(s):${RESET}"
    for i in "${objetivo[@]}"; do
        nota "${PROC_PID[$i]} · ${PROC_GESTOR[$i]} · ${PROC_ESTADO[$i]} · $(recortar "${PROC_COMANDO[$i]}" 60)"
    done
    if [ "$senal" = KILL ]; then
        echo -e " ${ROJO_BRILLANTE}⚠ Riesgo: SIGKILL no puede ser atrapado. Puede dejar paquetes"
        echo -e "   semi-configurados. Después se ofrecerá la reparación del gestor.${RESET}"
    fi

    if ! confirmar "¿Confirmas enviar ${senal} a esos procesos?" N; then
        registrar_log "$LOG_INFO" "Señal $senal cancelada por el usuario."
        return 1
    fi

    for i in "${objetivo[@]}"; do
        pid="${PROC_PID[$i]}"
        gestor="${PROC_GESTOR[$i]}"
        cmd="${PROC_COMANDO[$i]}"
        if kill -"$senal" "$pid" 2>/dev/null; then
            ok "Señal $senal enviada a PID $pid ($gestor)."
            registrar_log "$LOG_WARN" "Señal $senal enviada a PID $pid ($gestor): $(recortar "$cmd" 100)"
        else
            alerta "No se pudo enviar $senal a PID $pid (puede haber terminado)."
            registrar_log "$LOG_WARN" "Fallo al enviar $senal a PID $pid ($gestor)."
        fi
    done
    return 0
}

proceso_vivo() {
    local pid="${1:-}"
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null
}

hay_vivo_del_gestor() {
    local gestor="$1" i
    for (( i=0; i<${#PROC_PID[@]}; i++ )); do
        [ "${PROC_GESTOR[$i]}" = "$gestor" ] && return 0
    done
    return 1
}

retirar_locks() {
    escanear_locks
    if [ ${#LOCK_RUTA[@]} -eq 0 ]; then
        ok "No hay locks que retirar."
        return 0
    fi

    local i g ruta poseedor p vivo
    for (( i=0; i<${#LOCK_RUTA[@]}; i++ )); do
        ruta="${LOCK_RUTA[$i]}"
        g="${LOCK_GESTOR[$i]}"
        poseedor="${LOCK_POSEEDOR[$i]}"
        vivo=0

        if hay_vivo_del_gestor "$g"; then
            alerta "No se retira $ruta: sigue habiendo un proceso vivo de $g."
            registrar_log "$LOG_WARN" "Lock conservado por proceso vivo: $ruta ($g)."
            continue
        fi
        for p in $poseedor; do
            if proceso_vivo "$p"; then
                vivo=1
                alerta "No se retira $ruta: el PID $p sigue vivo (desconocido para STK)."
                registrar_log "$LOG_WARN" "Lock conservado: $ruta, poseedor vivo $p."
                break
            fi
        done
        [ "$vivo" -eq 1 ] && continue

        echo ""
        echo -e " ${AZUL_BRILLANTE}Lock huérfano:${RESET} $ruta (${GESTOR_NOMBRE[$g]:-$g})"
        nota "Última modificación: ${LOCK_FECHA[$i]}"
        if confirmar "¿Retirar este lock huérfano?" N; then
            if rm -f -- "$ruta" 2>/dev/null; then
                ok "Lock retirado: $ruta"
                registrar_log "$LOG_WARN" "Lock retirado tras verificar que no había PID vivo: $ruta ($g)."
            else
                alerta "No se pudo retirar $ruta (permisos?)."
                registrar_log "$LOG_ERR" "No se pudo retirar el lock: $ruta ($g)."
            fi
        else
            registrar_log "$LOG_INFO" "Se conservó el lock $ruta por decisión del usuario."
        fi
    done
}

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
                '600|Verificar integridad de paquetes (pacman -Qkk)|pacman -Qkk'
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
            printf '%s\n' \
                '60|Estado de transacciones (solo lectura)|rpm-ostree status'
            ;;
    esac
}

elegir_gestor() {
    local actual="${1:-}"
    local g i opciones=""
    if [ -n "$actual" ]; then
        printf '%s' "$actual"
        return 0
    fi
    if [ ${#GESTORES[@]} -eq 1 ]; then
        printf '%s' "${GESTORES[0]}"
        return 0
    fi
    i=0
    for g in "${GESTORES[@]}"; do
        i=$(( i + 1 ))
        opciones+="$i. ${GESTOR_NOMBRE[$g]:-$g}\n"
    done
    local sel
    sel=$(printf '%b' "$opciones" | stk_fzf_menu "Seleccione gestor" "UNLOCK4ME" 14) || return 1
    [ -z "$sel" ] && return 1
    i=${sel%%.*}
    [[ "$i" =~ ^[0-9]+$ ]] || return 1
    [ "$i" -ge 1 ] && [ "$i" -le ${#GESTORES[@]} ] || return 1
    printf '%s' "${GESTORES[$(( i - 1 ))]}"
}

# --- Identificación de paquetes con incidencias (best-effort) ---
extraer_paquetes_pacman() {
    local salida="$1" dir pkg
    {
        printf '%s\n' "$salida" | sed -nE 's/^advertencia: ([^:]+):.*/\1/p'
        # La base de datos de archivos puede faltar: se deduce el nombre del
        # paquete contrastando el directorio con la lista instalada.
        while IFS= read -r dir; do
            [ -n "$dir" ] || continue
            while IFS= read -r pkg; do
                case "$dir" in "$pkg"-*) printf '%s\n' "$pkg"; break ;; esac
            done < <(pacman -Qq 2>/dev/null)
        done < <(printf '%s\n' "$salida" | sed -nE 's@.*/var/lib/pacman/local/([^/]+)/files.*@\1@p')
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

# Verificaciones vs. reparaciones: solo tras una verificación con avisos se
# propone una remediación sobre paquetes concretos.
es_verificador() {
    case "$1" in
        'dpkg --audit'|'dpkg -V'|'pacman -Qkk'|'rpm -Va --quiet'|'dnf check'|'apk audit'|'zypper --non-interactive verify'|'rpm-ostree status') return 0 ;;
    esac
    return 1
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

# Ejecuta un paso con entorno no interactivo, timeouts, informe completo y
# salida filtrada. Deja el resultado en PASO_SALIDA / PASO_RC.
PASO_SALIDA=""
PASO_RC=0
ejecutar_paso() {
    local seg="$1" label="$2" cmd="$3" gestor="$4"
    local salida rc archivo="" total=0 avisos=0 errores=0 alterados=0 patron
    patron='advertencia|warning|error:|archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files'

    salida=$(
        DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a UCF_FORCE_CONFFOLD=1 \
        u_ejecutar "$seg" bash -c "$cmd" 2>&1
    )
    rc=$?
    PASO_SALIDA="$salida"
    PASO_RC=$rc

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

        # Los verificadores imprimen cientos de líneas "0 archivos alterados"
        # que ocultaban los avisos reales: se muestran primero los avisos.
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
        nota "No se ha reparado nada automáticamente; revisa los avisos mostrados."
        nota "Resumen: $avisos aviso(s), $errores error(es), $alterados paquete(s) con archivos alterados."
        registrar_log "$LOG_WARN" "Verificación con avisos ($gestor, rc=$rc, avisos=$avisos, errores=$errores, alterados=$alterados): $cmd. Informe: ${archivo:-ninguno}"
    else
        alerta "Paso terminó con código $rc: $label"
        registrar_log "$LOG_ERR" "Paso con código $rc ($gestor): $cmd. Informe: ${archivo:-ninguno}"
    fi
    return "$rc"
}

# Continuación guiada: tras una verificación con avisos, identificar paquetes
# y ofrecer su reinstalación. Nunca se ejecuta sin confirmación explícita.
ofrecer_remediacion() {
    local gestor="$1" salida="$2" paquetes="" cmd=""
    case "$gestor" in
        apt)            paquetes=$(extraer_paquetes_deb "$salida") ;;
        pacman)         paquetes=$(extraer_paquetes_pacman "$salida") ;;
        dnf|rpm|zypper) paquetes=$(extraer_paquetes_rpm "$salida") ;;
    esac
    paquetes=$(printf '%s\n' "$paquetes" | sed '/^$/d' | sort -u | head -n 20 | tr '\n' ' ')
    paquetes=${paquetes% }
    if [ -z "$paquetes" ]; then
        nota "No se han podido identificar paquetes concretos; no se propone reinstalación automática."
        return 0
    fi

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
    gestor=$(elegir_gestor "${1:-}") || return 1
    [ -n "$gestor" ] || return 1

    stk_limpiar
    stk_header
    echo -e " ${MAGENTA}--- REPARACIÓN: ${GESTOR_NOMBRE[$gestor]:-$gestor} ---${RESET}"
    echo -e " ${GRIS_CLARO}Cada comando se propone por separado. Nada se ejecuta sin tu 's'.${RESET}"
    if [ "$gestor" = "rpm-ostree" ]; then
        nota "rpm-ostree es transaccional: no hay lock que retirar ni reparación dpkg/rpm."
    fi

    local seg label cmd
    while IFS='|' read -r seg label cmd; do
        [ -n "$cmd" ] || continue
        echo ""
        echo -e " ${AZUL_BRILLANTE}➤ $label${RESET}"
        nota "Comando: $cmd  (timeout ${seg}s)"
        if ! confirmar "¿Ejecutar este paso?" N; then
            registrar_log "$LOG_INFO" "Reparación omitida: $label ($gestor)."
            continue
        fi
        ejecutar_paso "$seg" "$label" "$cmd" "$gestor"
        if [ "$PASO_RC" -ne 0 ] && es_verificador "$cmd"; then
            ofrecer_remediacion "$gestor" "$PASO_SALIDA"
        fi
    done < <(reparaciones_de "$gestor")

    stk_volver_menu "Presione Enter para continuar..."
}

asistente_guiado() {
    UNLOCK_INTERRUMPIDO=false
    diagnosticar
    [ "$UNLOCK_INTERRUMPIDO" = true ] && return 130

    if [ "$DIAG_ESTADO" = "libre" ]; then
        ok "No hay nada que desbloquear. No se ha modificado nada."
        registrar_log "$LOG_INFO" "Asistente ejecutado: sin bloqueos detectados."
        stk_volver_menu
        return 0
    fi

    registrar_log "$LOG_WARN" "Asistente iniciado. Veredicto inicial: $DIAG_ESTADO."

    if [ "$DIAG_ESTADO" = "riesgo_d" ]; then
        echo -e " ${ROJO_BRILLANTE}No se enviarán señales a procesos en estado D.${RESET}"
        nota "Causa probable: E/S lenta, NFS/SMB colgado o disco con problemas."
        nota "Revisa 'dmesg -T' y el almacenamiento ANTES de plantear un reinicio."
    else
        echo ""
        if confirmar "¿Esperar hasta 60 s a que el gestor termine solo?" S; then
            info "Esperando..."
            esperar_accion 60
            registrar_log "$LOG_INFO" "Espera de 60 s finalizada."
        fi
    fi

    escanear_procesos
    if [ "$UNLOCK_INTERRUMPIDO" = true ]; then
        alerta "Interrumpido: se detiene la secuencia antes de señalizar."
        stk_volver_menu
        return 130
    fi

    # Escalado: TERM primero, KILL solo si TERM no bastó y el usuario lo pide.
    local -a matables=()
    local i
    for (( i=0; i<${#PROC_PID[@]}; i++ )); do
        [ "${PROC_MATABLE[$i]}" = true ] && matables+=("${PROC_PID[$i]}")
    done

    if [ ${#matables[@]} -gt 0 ]; then
        enviar_senal TERM
        info "Dando 8 s a los procesos para que terminen..."
        sleep 8
        escanear_procesos
        local quedan=0
        for (( i=0; i<${#PROC_PID[@]}; i++ )); do
            [ "${PROC_MATABLE[$i]}" = true ] && quedan=$(( quedan + 1 ))
        done
        if [ "$quedan" -gt 0 ]; then
            echo -e "\n ${AMARILLO}Quedan $quedan proceso(s) tras TERM.${RESET}"
            if confirmar "¿Escalar a SIGKILL (riesgo de paquetes a medias)?" N; then
                enviar_senal KILL
                sleep 3
                escanear_procesos
            fi
        else
            ok "Los procesos terminaron tras SIGTERM; no hace falta KILL."
        fi
    fi

    escanear_procesos
    local vivos=0
    for (( i=0; i<${#PROC_PID[@]}; i++ )); do
        [ "${PROC_MATABLE[$i]}" = true ] && vivos=$(( vivos + 1 ))
    done
    if [ "$vivos" -gt 0 ]; then
        alerta "Siguen vivos $vivos proceso(s): NO se retirará ningún lock."
        registrar_log "$LOG_ERR" "Desbloqueo incompleto: quedan procesos vivos; locks conservados."
        stk_volver_menu
        return 1
    fi

    retirar_locks

    echo ""
    if confirmar "¿Ofrecer ahora la reparación del gestor?" S; then
        reparar_gestor "$GESTOR_PRINCIPAL"
    fi

    stk_limpiar
    stk_header
    diagnosticar
    echo -e " ${CIAN}$(separador)${RESET}"
    if [ "$DIAG_ESTADO" = "libre" ]; then
        ok "Verificación final: bloqueo resuelto."
        registrar_log "$LOG_INFO" "Desbloqueo finalizado correctamente."
    else
        pintar "$AMARILLO" "⚠ Verificación final: $DIAG_TEXTO"
        registrar_log "$LOG_WARN" "Desbloqueo finalizado con incidencias: $DIAG_ESTADO."
    fi
    stk_volver_menu
}

# ==============================================================================
# 6. AYUDA Y MENÚ
# ==============================================================================

mostrar_ayuda() {
    echo -e "${CIAN}UNLOCK4ME ${VER} - ${DESCRIPCION}${RESET}"
    echo -e "${BLANCO}Autor:${RESET} ${AUTOR}"
    echo ""
    echo -e "${AMARILLO}Uso:${RESET} bash $0 [OPCIÓN]"
    echo ""
    echo -e "  ${VERDE}--diagnostico${RESET}  Solo lectura: imprime qué está bloqueado y sale."
    echo -e "  ${VERDE}--reparar${RESET}       Solo la acción de reparar/verificar el gestor (sin desbloqueo)."
    echo -e "  ${VERDE}--stk-header${RESET}    Uso interno para cabeceras vivas de FZF."
    echo -e "  ${VERDE}--help${RESET}           Muestra esta ayuda."
    echo ""
    echo -e "${AZUL}Verificación multi-distro (con remediación guiada):${RESET}"
    echo "  APT/dpkg : dpkg --audit, dpkg -V  → apt-get install --reinstall"
    echo "  DNF/RPM  : dnf check, rpm -Va     → dnf reinstall"
    echo "  Pacman   : pacman -Qkk            → pacman -S"
    echo "  Zypper   : zypper verify, rpm -Va → zypper install --force"
    echo "  APK      : apk audit              → apk fix"
    echo "  OSTree   : rpm-ostree status (solo lectura)"
    echo ""
    echo -e "${AZUL}Reglas de seguridad:${RESET}"
    echo "  1. El lock solo se retira si no hay ningún PID vivo que lo use."
    echo "  2. Nunca se envían señales a procesos en estado D (espera de I/O)."
    echo "  3. Todo paso destructivo pide confirmación; la respuesta por defecto es NO."
    echo "  4. Sin TTY no se ejecuta ninguna acción destructiva."
    echo "  5. rpm-ostree (OSTree) se trata aparte: es transaccional."
    echo "  6. La reinstalación solo se propone tras detectar paquetes concretos."
    echo ""
    echo -e "${ROJO_BRILLANTE}Requiere root. No reinicia servicios ni el sistema.${RESET}"
}

mostrar_reglas() {
    stk_limpiar
    stk_header
    echo -e " ${MAGENTA}--- CÓMO FUNCIONA UNLOCK4ME ---${RESET}"
    echo ""
    echo -e " ${AZUL_BRILLANTE}1. Diagnosticar${RESET}  Procesos, locks, estado, usuario y tiempo. Solo lectura."
    echo -e " ${AZUL_BRILLANTE}2. Esperar${RESET}      Hasta 60 s para que el gestor termine por sí solo."
    echo -e " ${AZUL_BRILLANTE}3. TERM${RESET}         Señal suave, confirmada, solo a procesos seguros."
    echo -e " ${AZUL_BRILLANTE}4. KILL${RESET}         Solo si TERM falla y tú lo confirmas explícitamente."
    echo -e " ${AZUL_BRILLANTE}5. Lock${RESET}         Se retira SOLO si no hay ningún PID vivo (huérfano)."
    echo -e " ${AZUL_BRILLANTE}6. Reparar${RESET}      Según gestor: dpkg --configure -a, apt-get -f install,"
    echo -e "                   dnf check, rpm --rebuilddb, pacman -Qkk, zypper verify, apk fix."
    echo -e " ${AZUL_BRILLANTE}7. Verificar${RESET}    Nuevo diagnóstico y resumen en pantalla y bitácora."
    echo ""
    echo -e " ${AMARILLO}Lo que NUNCA hace:${RESET}"
    nota "Borrar un lock con un proceso vivo; matar procesos en estado D;"
    nota "reiniciar servicios; reiniciar el sistema; tocar rpm-ostree como dpkg."
    echo ""
    echo -e " ${GRIS_CLARO}Bitácora: $LOG_FILE${RESET}"
    stk_volver_menu
}

menu_principal() {
    while true; do
        stk_limpiar
        stk_header
        local opciones="1. 🔍 Diagnosticar bloqueo (solo lectura)
2. 🧭 Desbloqueo guiado (paso a paso, con confirmaciones)
3. 🔧 Reparar gestor (sin matar procesos)
4. 📖 Cómo funciona / reglas de seguridad
5. ↩ Volver"
        local sel
        sel=$(printf '%s\n' "$opciones" | stk_fzf_menu "Seleccione" "UNLOCK4ME" 14)
        local rc=$?
        [ "$rc" -ne 0 ] && break
        case "${sel%%.*}" in
            1) diagnosticar; stk_volver_menu ;;
            2) asistente_guiado ;;
            3) reparar_gestor "" ;;
            4) mostrar_reglas ;;
            5) break ;;
        esac
    done
}

# ==============================================================================
# 7. PUNTO DE ENTRADA
# ==============================================================================

punto_entrada() {
    if [ "$(id -u)" -ne 0 ]; then
        echo -e "${ROJO_BRILLANTE}❌ UNLOCK4ME necesita privilegios de root para actuar sobre los gestores.${RESET}" >&2
        echo -e "${AMARILLO}   Ejecuta STK con sudo, o prueba: sudo bash $0${RESET}" >&2
        return 1
    fi

    case "${1:-}" in
        --help|-h)
            mostrar_ayuda
            return 0
            ;;
        --stk-header)
            stk_header
            return 0
            ;;
        --diagnostico|-d)
            detectar_gestores
            diagnosticar
            return 0
            ;;
        --reparar)
            registrar_log "$LOG_INFO" "Reparación de gestor solicitada desde STK."
            detectar_gestores
            reparar_gestor "${2:-}"
            return $?
            ;;
    esac

    registrar_log "$LOG_INFO" "UNLOCK4ME iniciado."

    # Sin TTY (cron, redirección, preview): diagnosticar y salir sin tocar nada.
    if [ "$STK_CAP_TTY" != true ]; then
        detectar_gestores
        diagnosticar
        registrar_log "$LOG_INFO" "Sin TTY: solo diagnóstico, sin acciones correctivas."
        return 0
    fi

    detectar_gestores
    menu_principal
    pintar "$VERDE" "Secuencia finalizada. Toda acción ha quedado registrada en la bitácora."
    stk_salir "UNLOCK4ME" "Saliendo de UNLOCK4ME..."
}

# Permite `source unlock4me.sh` para pruebas sin disparar el menú.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    punto_entrada "$@"
    exit $?
fi
