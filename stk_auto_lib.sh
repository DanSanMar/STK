#!/usr/bin/env bash
# ==============================================================================
#  STK - BIBLIOTECA COMPARTIDA DEL MODO AUTOMÁTICO
# ==============================================================================
#  Una sola implementación de: lock, preflight, snapshot, actualización,
#  limpieza, auditoría y servicios. La usan stk2.sh (modo interactivo / --auto)
#  y el wrapper programado generado por stk_cron.sh.
#
#  Convención: las funciones rellenan variables globales con prefijo
#  PRE_, SNAPSHOT_, ACT_, PKGS_, FLATPAKS_, SNAPS_, RES_, SEC_, SVC_,
#  REBOOT_, KERNEL_, NEEDRESTART y SUPER_LIMPIEZA_LIBERADO para que el
#  llamador construya su resumen. Ninguna función termina el programa.
# ==============================================================================

# --- Valores por defecto (el script padre puede sobreescribirlos) ---
: "${LOG_FILE:=/var/log/stk_mantenimiento.log}"
: "${LOG_INFO:=INFO}"
: "${LOG_WARN:=WARN}"
: "${LOG_ERR:=ERROR}"
: "${RESET:=\e[0m}"

# Días de retención de logs del journal en la limpieza automática.
: "${AUTO_LIMPIEZA_LOG_DIAS:=7}"
: "${AUTO_TIMEOUT_ACTUALIZACION:=3600}"   # legado: se mantiene por compatibilidad
: "${AUTO_TIMEOUT_LIMPIEZA:=600}"
: "${AUTO_MIN_ESPACIO_MB:=1024}"
: "${AUTO_LIMITE_SUID:=60}"
: "${STK_ESTADO_DIR:=/var/lib/stk}"

# --- PERFILES DE ACTUALIZACIÓN -------------------------------------------------
# AUTO: una sola pasada, sin preguntas y NUNCA full-upgrade por defecto.
: "${AUTO_APT_METODO:=upgrade}"           # upgrade | full-upgrade (solo si se configura)
: "${AUTO_TIMEOUT_UPDATE:=300}"           # apt-get update
: "${AUTO_TIMEOUT_UPGRADE:=7200}"         # tope absoluto del gestor (2 h)
: "${AUTO_TIMEOUT_DPKG:=180}"             # comprobación/sugerencia de reparación
: "${AUTO_TIMEOUT_EXTRA:=300}"            # flatpak / snap
# MANUAL: mantiene full-upgrade, confirmaciones y reparación bajo pregunta.
: "${MANUAL_TIMEOUT_UPDATE:=900}"
: "${MANUAL_TIMEOUT_UPGRADE:=3600}"
: "${MANUAL_TIMEOUT_DPKG:=1800}"
: "${MANUAL_TIMEOUT_EXTRA:=900}"
# Latido de progreso (solo en TTY; en cron se registran las fases en bitácora).
: "${AUTO_MOSTRAR_LATIDO:=true}"
: "${STK_LATIDO_INTERVALO:=1}"
# Complementos opcionales del perfil auto (se omiten solos si no están instalados).
: "${AUTO_FLATPAK_UPDATE:=true}"
: "${AUTO_SNAP_REFRESH:=true}"

# Vigilancia de las fases del gestor: una actualización lenta pero activa no se
# corta; solo se cancela si deja de emitir salida o supera el tope absoluto.
: "${AUTO_TIMEOUT_SINACTIVIDAD:=600}"    # 10 min sin ninguna línea de salida
: "${AUTO_TIMEOUT_MAXIMO:=7200}"         # 2 h como red de seguridad (0 = sin tope)

STK_LATIDO_PID=""
STK_LATIDO_INICIO=0
STK_LATIDO_FASE=""
ACT_FASES=()
ACT_MOTIVO=""

# --- registrar_log: se usa la del script padre si ya existe ---
if ! declare -F registrar_log >/dev/null 2>&1; then
    registrar_log() {
        local nivel="${1:-INFO}" mensaje="${2}" fecha
        fecha=$(date '+%Y-%m-%d %H:%M:%S')
        echo "[$fecha] [$nivel] [${SUDO_USER:-$USER}] - $mensaje" >> "$LOG_FILE" 2>/dev/null
    }
fi

# --- pintar: se usa la del script padre si ya existe ---
if ! declare -F pintar >/dev/null 2>&1; then
    pintar() { echo -e "${1}${2}${RESET}"; }
fi

# ==============================================================================
#  DETECCIÓN DE GESTOR (para cuando la librería se usa desde el cron)
# ==============================================================================
stk_detectar_gestor() {
    # Un módulo previo puede haber dejado Package con un valor de otra distro
    # (p. ej. apt en Arch). Solo se acepta si su binario existe de verdad.
    case "${Package:-}" in
        apt)    command -v apt-get >/dev/null 2>&1 || Package="" ;;
        dnf)    command -v dnf >/dev/null 2>&1 || Package="" ;;
        pacman) command -v pacman >/dev/null 2>&1 || Package="" ;;
        zypper) command -v zypper >/dev/null 2>&1 || Package="" ;;
        apk)    command -v apk >/dev/null 2>&1 || Package="" ;;
    esac
    [ -n "${Package:-}" ] && return 0
    Package=""
    IMMUTABLE=false

    if [ -f /etc/os-release ]; then
        . /etc/os-release 2>/dev/null
        case "${ID:-}-${ID_LIKE:-}" in
            *debian*|*ubuntu*)          Package="apt" ;;
            *fedora*|*rhel*|*centos*)   Package="dnf" ;;
            *arch*|*manjaro*)           Package="pacman" ;;
            *suse*)                     Package="zypper" ;;
        esac
    fi

    if [ -z "$Package" ]; then
        if command -v rpm-ostree >/dev/null 2>&1 && [ -d /ostree/deploy ]; then
            Package="dnf"; IMMUTABLE=true
        elif command -v apt-get >/dev/null 2>&1;    then Package="apt"
        elif command -v dnf >/dev/null 2>&1;        then Package="dnf"
        elif command -v pacman >/dev/null 2>&1;     then Package="pacman"
        elif command -v zypper >/dev/null 2>&1;     then Package="zypper"
        elif command -v apk >/dev/null 2>&1;        then Package="apk"
        else Package="unknown"
        fi
    fi

    if [ "${IMMUTABLE:-false}" = false ] && command -v rpm-ostree >/dev/null 2>&1 \
       && [ -d /ostree/deploy ]; then
        IMMUTABLE=true
    fi
    return 0
}

# Prefijo de timeout opcional. Uso: local -a TMO=(); stk_timeout TMO 600
stk_timeout() {
    local -n _stk_tmo_ref="$1" 2>/dev/null || return 0
    local segs="$2"
    _stk_tmo_ref=()
    if [ -n "$segs" ] && command -v timeout >/dev/null 2>&1; then
        _stk_tmo_ref=(timeout "$segs")
    fi
}

# Timeout con SIGKILL de respaldo: evita que apt/dpkg queden colgados tras
# ignorar SIGTERM. El propio `timeout` aísla al hijo en su grupo de procesos.
stk_timeout_fase() {
    local -n _ref="$1" 2>/dev/null || return 0
    local segs="$2"
    _ref=()
    if [ -z "$segs" ] || ! command -v timeout >/dev/null 2>&1; then
        return 0
    fi
    if timeout --help 2>&1 | grep -q -- '--kill-after'; then
        _ref=(timeout --kill-after=30s "$segs")
    else
        _ref=(timeout "$segs")
    fi
}

# --- PROGRESO EN PANTALLA ------------------------------------------------------
# La salida completa del gestor va siempre al log. En el modo "resumen" se
# extrae solo la actividad relevante y se dibuja una única línea viva; los
# errores y avisos reales se imprimen de forma permanente (sin volcar el resto).
STK_PROGRESO_ARCHIVO=""
STK_PROGRESO_SELLO=""
STK_ACT_LOG=""
STK_ACT_MODO="true"
STK_ACT_AVISOS_N=0
STK_ACT_AVISOS_MAX=6
declare -A STK_ACT_AVISOS_VISTOS=() 2>/dev/null || true
STK_CMDL_MATADO=false
STK_CMDL_MOTIVO=""

# Limpia una línea (ANSI y CR) sin procesos externos: se llama por cada línea
# de salida del gestor y un fork por línea haría que la actualización pareciera
# colgada. Si se indica el nombre de una variable, guarda ahí el resultado.
stk_limpiar_linea() {
    local s="${1:-}" destino="${2:-}"
    s="${s//$'\r'/}"
    while [[ "$s" =~ $'\e'\[[0-9\;?]*[A-Za-z] ]]; do
        s="${s/"${BASH_REMATCH[0]}"/}"
    done
    if [ -n "$destino" ]; then
        printf -v "$destino" '%s' "$s"
    else
        printf '%s' "$s"
    fi
}

# Convierte los CR de las barras de progreso en saltos de línea para poder
# procesarlas en vivo. `tr` almacena en búfer cuando escribe a una tubería, así
# que en TTY se usa `stdbuf` (si funciona); sin TTY no hace falta inmediatez.
STK_FILTRO_CR=(cat)
if command -v tr >/dev/null 2>&1; then
    if [ -t 1 ] && command -v stdbuf >/dev/null 2>&1 \
       && [ "$(printf 'a\rb\r' | stdbuf -o0 tr '\r' '\n' 2>/dev/null)" = $'a\nb' ]; then
        STK_FILTRO_CR=(stdbuf -o0 tr '\r' '\n')
    else
        STK_FILTRO_CR=(tr '\r' '\n')
    fi
fi

# pacman solo dibuja la barra de descarga si su salida es un terminal. Para ver
# el porcentaje y la velocidad reales se le da un pseudo-terminal con `script`
# y STK sigue filtrando esa salida. Si no está disponible (o no soporta -e), se
# ejecuta directamente y se muestran las líneas "downloading" del gestor.
STK_SCRIPT_PTY=false
if command -v script >/dev/null 2>&1 \
   && script -q -e -c true /dev/null >/dev/null 2>&1; then
    STK_SCRIPT_PTY=true
fi

# Marca de actividad: el vigilante de inactividad consulta su mtime.
stk_progreso_marcar() {
    [ -n "${STK_PROGRESO_SELLO:-}" ] && : > "$STK_PROGRESO_SELLO" 2>/dev/null
    return 0
}

# Traduce una línea del gestor a un resumen corto. No imprime: deja el texto en
# STK_RESUMEN y devuelve 0 si hay algo que mostrar, 1 si solo va al log. Así se
# evita un fork por línea (un `$(...)` por línea ralentizaba la actualización).
STK_RESUMEN=""
stk_progreso_resumen_linea() {
    local gestor="${1:-}" linea nombre velocidad pct texto
    STK_RESUMEN=""
    stk_limpiar_linea "${2:-}" linea
    [ -n "$linea" ] || return 1
    linea="${linea#"${linea%%[![:space:]]*}"}"
    linea="${linea%"${linea##*[![:space:]]}"}"

    # Barra de descarga de pacman: "paquete  tamaño  velocidad  eta [####] 62%".
    if [[ "$linea" =~ ^([^[:space:]]+)[[:space:]]+[0-9.]+[[:space:]]*[KMG]?i?B[[:space:]]+([0-9.]+[[:space:]]*[KMG]?i?B/s) ]]; then
        nombre="${BASH_REMATCH[1]}"
        velocidad="${BASH_REMATCH[2]}"
        pct=""
        [[ "$linea" =~ ([0-9]+)% ]] && pct=" ${BASH_REMATCH[1]}%"
        STK_RESUMEN="$nombre$pct $velocidad"
        return 0
    fi
    # Progreso genérico de apt/dpkg: "Progress: [ 45%]".
    if [[ "$linea" =~ ^Progress:[[:space:]]*\[[[:space:]]*([0-9]+)% ]]; then
        STK_RESUMEN="progreso ${BASH_REMATCH[1]}%"
        return 0
    fi
    # Barra sin nombre de paquete (algunos gestores solo repintan la barra).
    if [[ "$linea" =~ ^\[[^]]*\][[:space:]]*([0-9]+)% ]]; then
        STK_RESUMEN="progreso ${BASH_REMATCH[1]}%"
        return 0
    fi

    case "$linea" in
        ':: Synchronizing package databases...'|':: Sincronizando bases de datos...') \
            STK_RESUMEN='sincronizando bases de datos'; return 0 ;;
        ':: Starting full system upgrade...'|':: Iniciando actualización completa...') \
            STK_RESUMEN='iniciando actualización completa'; return 0 ;;
        ':: Retrieving packages...'|':: Descargando paquetes...') \
            STK_RESUMEN='descargando paquetes'; return 0 ;;
        ':: Processing package changes...'|':: Aplicando cambios...') \
            STK_RESUMEN='aplicando cambios'; return 0 ;;
        ':: Running post-transaction hooks...'|':: Ejecutando hooks posteriores...') \
            STK_RESUMEN='ejecutando hooks posteriores'; return 0 ;;
        'resolving dependencies...')             STK_RESUMEN='resolviendo dependencias'; return 0 ;;
        'looking for conflicting packages...')   STK_RESUMEN='comprobando conflictos'; return 0 ;;
        'checking keyring...')                   STK_RESUMEN='comprobando llavero'; return 0 ;;
        'checking package integrity...')         STK_RESUMEN='comprobando integridad'; return 0 ;;
        'loading package files...')              STK_RESUMEN='cargando paquetes'; return 0 ;;
        'checking for file conflicts...')        STK_RESUMEN='comprobando conflictos de archivos'; return 0 ;;
        'Running transaction check'|'Running transaction test'|'Running transaction') \
            STK_RESUMEN='ejecutando transacción'; return 0 ;;
        'Transaction test succeeded.'|'Transaction test succeeded') \
            STK_RESUMEN='transacción verificada'; return 0 ;;
        'Waiting for process with pid '*|'Waiting for process with pid') \
            STK_RESUMEN='esperando a otro proceso del gestor'; return 0 ;;
    esac

    # Contador genérico de pacman y hooks: "(37/212) upgrading firefox".
    if [[ "$linea" =~ ^\(([0-9]+)/([0-9]+)\)[[:space:]]+(.+)$ ]]; then
        texto="${BASH_REMATCH[3]}"
        texto="${texto%%  *}"
        texto="${texto%% \[*}"
        STK_RESUMEN="(${BASH_REMATCH[1]}/${BASH_REMATCH[2]}) ${texto%...}"
        return 0
    fi
    if [[ "$linea" =~ ^Packages\ \(([0-9]+)\) ]]; then
        STK_RESUMEN="${BASH_REMATCH[1]} paquete(s) por cambiar"
        return 0
    fi

    case "$gestor" in
        pacman)
            if [[ "$linea" =~ ^([^[:space:]]+)[[:space:]]+downloading ]]; then
                STK_RESUMEN="descargando ${BASH_REMATCH[1]}"
                return 0
            fi
            ;;
        apt)
            if [[ "$linea" =~ ^(Unpacking|Setting up|Removing|Purging|Preparing to unpack|Desempaquetando|Configurando|Eliminando|Preparando para desempaquetar)[[:space:]]+([^[:space:]]+) ]]; then
                STK_RESUMEN="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
                return 0
            fi
            if [[ "$linea" =~ ^Processing\ triggers\ for[[:space:]]+([^[:space:]]+) ]]; then
                STK_RESUMEN="procesando desencadenantes de ${BASH_REMATCH[1]}"
                return 0
            fi
            if [[ "$linea" =~ ^Get:([0-9]+)[[:space:]]+(.*)$ ]]; then
                local resto="${BASH_REMATCH[2]}" paquete
                local -a campos=()
                read -r -a campos <<< "$resto"
                paquete="${campos[3]:-}"
                [ -n "$paquete" ] || paquete="${resto##*/}"
                STK_RESUMEN="descargando $paquete"
                return 0
            fi
            if [[ "$linea" =~ ^Fetched[[:space:]]+(.+) ]]; then
                STK_RESUMEN="descarga completada: ${BASH_REMATCH[1]}"
                return 0
            fi
            ;;
        dnf)
            if [[ "$linea" =~ ^[[:space:]]*(Upgrading|Installing|Removing|Reinstalling|Downgrading|Actualizando|Instalando|Eliminando|Reinstalando|Rebajando)[[:space:]]*:[[:space:]]*(.+)$ ]]; then
                STK_RESUMEN="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
                return 0
            fi
            if [[ "$linea" =~ ^[[:space:]]*([0-9]+)[[:space:]]+packages?[[:space:]]+(.+) ]]; then
                STK_RESUMEN="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
                return 0
            fi
            ;;
        zypper|apk)
            if [[ "$linea" =~ ^(Retrieving|Installing|Upgrading|Removing|Descargando|Instalando|Actualizando|Eliminando)[[:space:]]*:[[:space:]]*(.+)$ ]]; then
                STK_RESUMEN="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
                return 0
            fi
            ;;
    esac
    return 1
}

# ¿Es una línea de error/aviso que merece quedar visible en pantalla?
stk_progreso_es_aviso() {
    local gestor="${1:-}" linea
    stk_limpiar_linea "${2:-}" linea
    case "$gestor" in
        apt)        [[ "$linea" =~ ^(E:|W:|Err:|dpkg:[[:space:]]+(error|warning)|dpkg-deb:) ]] ;;
        pacman)     [[ "$linea" =~ ^(error:|warning:|::[[:space:]]+.*(failed|falló)) ]] ;;
        dnf)        [[ "$linea" =~ ^(Error:|Problem:|warning:) ]] ;;
        zypper|apk) [[ "$linea" =~ ^(error|warning|Error|Warning) ]] ;;
        *)          [[ "$linea" =~ ^(error|warning|Error|Warning) ]] ;;
    esac
}

# Imprime un error/aviso real una sola vez, sin tapar la línea de progreso.
stk_progreso_aviso() {
    local limpia clave
    [ -t 1 ] || return 0
    [ "${STK_ACT_AVISOS_N:-0}" -lt "${STK_ACT_AVISOS_MAX:-6}" ] || return 0
    stk_limpiar_linea "${1:-}" limpia
    limpia="${limpia:0:200}"
    [ -n "$limpia" ] || return 0
    clave="${limpia,,}"
    [ -n "${STK_ACT_AVISOS_VISTOS[$clave]:-}" ] && return 0
    STK_ACT_AVISOS_VISTOS[$clave]=1
    STK_ACT_AVISOS_N=$(( STK_ACT_AVISOS_N + 1 ))
    printf '\r\e[K   ⚠ %s\n' "$limpia"
}

# ¿Es una actualización de barra de progreso (se repinta con CR)? Estas líneas
# no se vuelcan al log: solo la de 100 %, para que la bitácora no crezca.
stk_progreso_es_barra() {
    local linea
    stk_limpiar_linea "${2:-}" linea
    case "$linea" in
        *MiB/s*|*KiB/s*|*GiB/s*|*" B/s"*) return 0 ;;
    esac
    [[ "$linea" =~ \[[^]]*\][[:space:]]*[0-9]+% ]] && return 0
    [[ "$linea" =~ ^[[:space:]]*Progress:[[:space:]]*\[[[:space:]]*[0-9]+% ]] && return 0
    return 1
}

# Filtro de salida del gestor: siempre registra, y según el modo muestra.
# El marcador opcional permite saber que el filtro terminó de volcar el log.
stk_act_out() {
    local senal="${1:-}" linea limpia
    while IFS= read -r linea || [ -n "$linea" ]; do
        stk_progreso_marcar
        stk_limpiar_linea "$linea" limpia
        # Progreso de descarga: una sola línea viva; al log solo el 100 %.
        if stk_progreso_es_barra "${Package:-}" "$limpia"; then
            if stk_progreso_resumen_linea "${Package:-}" "$limpia"; then
                printf '%s\n' "$STK_RESUMEN" > "${STK_PROGRESO_ARCHIVO:-/dev/null}"
            fi
            if [[ "$limpia" == *100%* ]]; then
                [ -n "${STK_ACT_LOG:-}" ] && printf '%s\n' "${STK_RESUMEN:-$limpia}" >> "$STK_ACT_LOG"
                [ "${STK_ACT_MODO:-true}" = true ] && printf '%s\n' "${STK_RESUMEN:-$limpia}"
            fi
            continue
        fi
        [ -n "${STK_ACT_LOG:-}" ] && [ -n "$limpia" ] && printf '%s\n' "$limpia" >> "$STK_ACT_LOG"
        case "${STK_ACT_MODO:-true}" in
            true)
                printf '%s\n' "$limpia"
                ;;
            resumen)
                if stk_progreso_es_aviso "${Package:-}" "$limpia"; then
                    stk_progreso_aviso "$limpia"
                elif stk_progreso_resumen_linea "${Package:-}" "$limpia"; then
                    printf '%s\n' "$STK_RESUMEN" > "${STK_PROGRESO_ARCHIVO:-/dev/null}"
                fi
                ;;
        esac
    done
    [ -n "$senal" ] && : > "$senal" 2>/dev/null
    return 0
}

# Muestra la descripción y el comando real de una fase (sin el envoltorio timeout).
stk_act_cmd() {
    local desc="$1" visible="" completa="" palabra en_timeout=false segundos=""
    shift
    for palabra in "$@"; do
        completa="${completa:+$completa }$palabra"
        if [ "$palabra" = timeout ] && [ -z "$visible" ]; then
            en_timeout=true
            continue
        fi
        if [ "$en_timeout" = true ]; then
            case "$palabra" in
                --kill-after=*|-k) continue ;;
            esac
            if [[ "$palabra" =~ ^[0-9]+s?$ ]]; then
                segundos="${palabra%s}"
                en_timeout=false
                continue
            fi
            en_timeout=false
        fi
        # Las opciones -o son detalles de apt; se dejan en el log, no en pantalla.
        case "$palabra" in -o) continue ;; esac
        [[ "$palabra" == Acquire::* || "$palabra" == DPkg::* || "$palabra" == Dpkg::* ]] && continue
        visible="${visible:+$visible }$palabra"
    done
    [ -z "$visible" ] && visible="$*"
    # Una sola línea en pantalla: el comando real, sin etiqueta duplicada y sin
    # el envoltorio timeout. El comando exacto y el límite quedan en la bitácora.
    printf '   %b$%b %s\n' "${VERDE_BRILLANTE:-}" "${RESET:-}" "$visible"
    printf '[STK] CMD: %s\n' "$completa" >> "${STK_ACT_LOG:-/dev/null}"
    registrar_log "$LOG_INFO" "[AUTO] CMD${desc:+ ($desc)}: $completa"
    [ -n "$segundos" ] && \
        registrar_log "$LOG_INFO" "[AUTO] LÍMITE de tiempo: ${segundos}s (timeout; evita que se cuelgue)"
}

# Envía una señal a un proceso y a todos sus descendientes (hooks de pacman,
# subprocesos de apt, etc.) para que no queden huérfanos reteniendo el lock.
stk_senal_arbol() {
    local sig="$1" pid="$2" hijo
    for hijo in $(pgrep -P "$pid" 2>/dev/null); do
        stk_senal_arbol "$sig" "$hijo"
    done
    kill -"$sig" "$pid" 2>/dev/null
    return 0
}

# Vigilante: cancela si el gestor deja de emitir salida o supera el tope.
stk_vigilar_proceso() {
    local pid="$1" sello="$2" marca="$3" inactividad="$4" maximo="$5"
    local inicio ahora mtime silencio total i
    inicio=$(date +%s)
    while kill -0 "$pid" 2>/dev/null; do
        sleep 5
        kill -0 "$pid" 2>/dev/null || break
        ahora=$(date +%s)
        total=$(( ahora - inicio ))
        silencio=$total
        if [ -e "$sello" ]; then
            mtime=$(stat -c %Y "$sello" 2>/dev/null)
            [[ "$mtime" =~ ^[0-9]+$ ]] && silencio=$(( ahora - mtime ))
        fi
        if { [ -n "$inactividad" ] && [ "$inactividad" -gt 0 ] 2>/dev/null && [ "$silencio" -ge "$inactividad" ]; } \
           || { [ -n "$maximo" ] && [ "$maximo" -gt 0 ] 2>/dev/null && [ "$total" -ge "$maximo" ]; }; then
            if [ -n "$maximo" ] && [ "$maximo" -gt 0 ] 2>/dev/null && [ "$total" -ge "$maximo" ]; then
                printf 'maximo\n' > "$marca"
            else
                printf 'inactividad\n' > "$marca"
            fi
            stk_senal_arbol TERM "$pid"
            for i in 1 2 3 4 5 6 7 8; do
                sleep 2
                kill -0 "$pid" 2>/dev/null || break
            done
            stk_senal_arbol KILL "$pid"
            break
        fi
    done
}

# Ejecuta un comando con la salida filtrada y devuelve 124 si se cancela.
stk_cmd_vigilado() {
    local inactividad="$1" maximo="$2"
    shift 2
    local sello marca vigia pid rc fin_marca intento cmdstr filtro_pid="" fifo="" pty=false
    local -a cmd=("$@")

    # pacman solo dibuja su barra de descarga si stdout es un TTY. `script` le
    # da un pseudo-terminal; el comando registrado en el log sigue siendo el
    # real. Sin `script` (o si falla) se ejecuta directamente, sin barra.
    if [ "${STK_SCRIPT_PTY:-false}" = true ]; then
        case " ${cmd[*]} " in
            *" pacman "*|*"/pacman "*) pty=true ;;
        esac
    fi
    if [ "$pty" = true ]; then
        cmdstr=$(printf '%q ' "$@")
        cmd=(script -q -e -c "${cmdstr% }" /dev/null)
    fi

    sello="${TMPDIR:-/tmp}/stk-sello.$$"
    marca="${TMPDIR:-/tmp}/stk-marca.$$"
    fin_marca="${TMPDIR:-/tmp}/stk-fin.$$"
    : > "$sello" 2>/dev/null
    rm -f "$marca" "$fin_marca" 2>/dev/null
    STK_PROGRESO_SELLO="$sello"
    STK_CMDL_MATADO=false
    STK_CMDL_MOTIVO=""

    if [ "$pty" = true ]; then
        fifo="${TMPDIR:-/tmp}/stk-fifo.$$"
        rm -f "$fifo" 2>/dev/null
        mkfifo "$fifo" 2>/dev/null || fifo=""
        if [ -z "$fifo" ]; then
            cmd=("$@")
            pty=false
        fi
    fi

    if [ "$pty" = true ]; then
        # El lector abre el FIFO primero (se queda esperando al escritor) para
        # que el gestor nunca se bloquee y el pty de `script` no se procese con
        # sustitución de procesos, que se cuelga con `script`.
        "${STK_FILTRO_CR[@]}" < "$fifo" | stk_act_out "$fin_marca" &
        filtro_pid=$!
        "${cmd[@]}" </dev/null 9>&- > "$fifo" 2>&1 &
        pid=$!
    else
        "${cmd[@]}" </dev/null 9>&- > >( "${STK_FILTRO_CR[@]}" | stk_act_out "$fin_marca" ) 2>&1 &
        pid=$!
    fi

    vigia=""
    if { [ -n "$inactividad" ] && [ "$inactividad" -gt 0 ] 2>/dev/null; } \
       || { [ -n "$maximo" ] && [ "$maximo" -gt 0 ] 2>/dev/null; }; then
        stk_vigilar_proceso "$pid" "$sello" "$marca" "$inactividad" "$maximo" &
        vigia=$!
    fi

    wait "$pid"
    rc=$?

    if [ -s "$marca" ]; then
        STK_CMDL_MATADO=true
        STK_CMDL_MOTIVO=$(head -n 1 "$marca" 2>/dev/null)
        [ -z "$STK_CMDL_MOTIVO" ] && STK_CMDL_MOTIVO="inactividad"
        rc=124
    fi

    # Ctrl+C/SIGTERM: la cancelación es nuestra; si el gestor sigue vivo, se
    # detiene su árbol para que no retenga el lock.
    if [ "${STK_ABORTADO:-false}" = true ]; then
        STK_CMDL_MATADO=true
        STK_CMDL_MOTIVO="usuario"
        if kill -0 "$pid" 2>/dev/null; then
            stk_senal_arbol TERM "$pid"
            sleep 2
            stk_senal_arbol KILL "$pid"
            wait "$pid" 2>/dev/null
        fi
    fi

    [ -n "$vigia" ] && { kill "$vigia" 2>/dev/null; wait "$vigia" 2>/dev/null; }
    # Esperar a que el filtro termine de volcar las últimas líneas al log.
    for (( intento=0; intento<30; intento++ )); do
        [ -e "$fin_marca" ] && break
        sleep 0.1 2>/dev/null || sleep 1
    done
    if [ -n "$filtro_pid" ]; then
        kill "$filtro_pid" 2>/dev/null
        wait "$filtro_pid" 2>/dev/null
    fi
    [ -n "$fifo" ] && rm -f "$fifo" 2>/dev/null
    STK_PROGRESO_SELLO=""
    rm -f "$sello" "$marca" "$fin_marca" 2>/dev/null
    return "$rc"
}

# Formato compacto de duración para la línea viva.
stk_formato_duracion() {
    local total="${1:-0}"
    if [ "$total" -ge 3600 ]; then
        printf '%d:%02d:%02d' $(( total / 3600 )) $(( (total % 3600) / 60 )) $(( total % 60 ))
    elif [ "$total" -ge 60 ]; then
        printf '%02d:%02d' $(( total / 60 )) $(( total % 60 ))
    else
        printf '%ss' "$total"
    fi
}

# --- LATIDO DE PROGRESO --------------------------------------------------------
# En TTY muestra una única línea que se actualiza en el sitio: fase, última
# actividad del gestor y tiempo transcurrido. Sin TTY no dibuja nada.
stk_latido_detener() {
    if [ -n "$STK_LATIDO_PID" ]; then
        kill "$STK_LATIDO_PID" 2>/dev/null || true
        wait "$STK_LATIDO_PID" 2>/dev/null || true
        STK_LATIDO_PID=""
        [ -t 1 ] && printf '\r\e[K'
    fi
}

stk_latido_iniciar() {
    local fase="${1:-}"
    stk_latido_detener
    STK_LATIDO_FASE="$fase"
    STK_LATIDO_INICIO=$(date +%s 2>/dev/null || echo 0)
    [ "${AUTO_MOSTRAR_LATIDO:-true}" = true ] || return 0
    [ -t 1 ] || return 0
    (
        local ahora detalle frame i=0 total
        local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
        while :; do
            sleep "${STK_LATIDO_INTERVALO:-1}" 2>/dev/null || break
            ahora=$(date +%s 2>/dev/null || echo 0)
            detalle=""
            if [ -n "${STK_PROGRESO_ARCHIVO:-}" ]; then
                { IFS= read -r detalle < "$STK_PROGRESO_ARCHIVO"; } 2>/dev/null
            fi
            [ -z "$detalle" ] && detalle="$fase"
            detalle="${detalle:0:60}"
            total=$(( ahora - STK_LATIDO_INICIO ))
            frame="${frames[$(( i % 10 ))]}"
            i=$(( i + 1 ))
            printf '\r\e[K  %s %s · %s' "$frame" "$detalle" "$(stk_formato_duracion "$total")"
        done
    ) &
    STK_LATIDO_PID=$!
}

# Registro uniforme de cada fase (inicio/fin/código/duración).
stk_fase_log() {
    local perfil="$1" fase="$2" inicio="$3" fin="$4" rc="$5" nivel="$LOG_INFO"
    [ "$rc" -ne 0 ] && nivel="$LOG_ERR"
    ACT_FASES+=("$fase:$(( fin - inicio ))s")
    registrar_log "$nivel" "[$perfil] FASE: $fase | duración $(( fin - inicio ))s | código $rc"
}

# Ejecuta una fase del gestor: comando visible, progreso filtrado, vigilancia
# por inactividad y registro uniforme. Devuelve el código del gestor o 124.
# Uso: stk_fase_ejecutar <perfil> <fase> <descripción> <inactividad> <cmd...>
stk_fase_ejecutar() {
    local perfil="$1" fase="$2" desc="$3" inactividad="$4"
    shift 4

    stk_act_cmd "$desc" "$@"
    # Los umbrales se registran, pero no se imprimen antes de la fase: solo se
    # avisa en pantalla si la fase llega a cancelarse (ver stk_actualizar).
    registrar_log "$LOG_INFO" "[$perfil] VIGILANCIA: $fase | ${inactividad:-0}s sin salida / ${AUTO_TIMEOUT_MAXIMO:-0}s totales"

    local inicio fin rc
    inicio=$(date +%s)
    STK_PROGRESO_ARCHIVO="${TMPDIR:-/tmp}/stk-progreso.$$"
    : > "$STK_PROGRESO_ARCHIVO" 2>/dev/null
    stk_latido_iniciar "$fase"
    stk_cmd_vigilado "$inactividad" "${AUTO_TIMEOUT_MAXIMO:-0}" "$@"
    rc=$?
    stk_latido_detener
    rm -f "$STK_PROGRESO_ARCHIVO" 2>/dev/null
    STK_PROGRESO_ARCHIVO=""
    fin=$(date +%s)
    [ "$rc" -eq 124 ] && ACT_MOTIVO="${STK_CMDL_MOTIVO:-inactividad}"
    stk_fase_log "$perfil" "$fase" "$inicio" "$fin" "$rc"
    return "$rc"
}

# Entorno no interactivo para gestores de paquetes.
stk_entorno_sin_prompts() {
    export DEBIAN_FRONTEND=noninteractive
    export NEEDRESTART_MODE=a
    export UCF_FORCE_CONFFOLD=1
}

# ¿Hay trabajo de dpkg pendiente de configurar? (solo para avisar, nunca reparar en auto)
stk_dpkg_roto() {
    if [ -d /var/lib/dpkg/updates ] && [ -n "$(ls -A /var/lib/dpkg/updates 2>/dev/null)" ]; then
        return 0
    fi
    if command -v dpkg >/dev/null 2>&1; then
        local -a t=() salida
        stk_timeout_fase t "${AUTO_TIMEOUT_DPKG:-180}"
        salida=$("${t[@]}" dpkg --audit 2>/dev/null) || salida=""
        [ -n "$salida" ] && return 0
    fi
    return 1
}

# --- ESTADO DEL GESTOR DE PAQUETES ---------------------------------------------
# Un lock de pacman sin proceso vivo no se libera solo: si no se detecta, la
# siguiente actualización falla al instante con "unable to lock database".
STK_GESTOR_LOCK_PACMAN="${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}"

stk_pacman_proceso() {
    pgrep -x pacman >/dev/null 2>&1
}

stk_gestor_proceso() {
    local p
    for p in apt-get apt dpkg dnf dnf5 zypper pacman rpm-ostree apk paru yay pamac; do
        pgrep -x "$p" >/dev/null 2>&1 && return 0
    done
    return 1
}

stk_pacman_lock_huerfano() {
    [ "${Package:-}" = pacman ] || return 1
    [ -e "${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}" ] || return 1
    stk_pacman_proceso && return 1
    return 0
}

# 0 libre | 1 ocupado (proceso vivo) | 2 bloqueado (lock huérfano)
stk_gestor_estado() {
    stk_gestor_proceso && return 1
    stk_pacman_lock_huerfano && return 2
    return 0
}

# Compatibilidad: "ocupado" incluye tanto proceso vivo como lock huérfano.
stk_gestor_ocupado() {
    stk_gestor_estado >/dev/null 2>&1 || return 0
    return 1
}

# Espera acotada a que el gestor quede libre. Devuelve 2 si el lock es huérfano
# (no tiene sentido esperar: ningún proceso lo va a liberar).
stk_gestor_esperar() {
    local max="${1:-30}" i estado
    stk_gestor_estado; estado=$?
    [ "$estado" -eq 0 ] && return 0
    [ "$estado" -eq 2 ] && return 2
    for (( i=0; i<max; i+=5 )); do
        sleep 5
        stk_gestor_estado; estado=$?
        [ "$estado" -eq 0 ] && return 0
        [ "$estado" -eq 2 ] && return 2
    done
    return 1
}

# Retira el lock de pacman SOLO si lo creó esta ejecución y ya no hay proceso.
# Uso: stk_pacman_lock_limpiar_propio <existia_antes:true|false> <epoch_inicio>
stk_pacman_lock_limpiar_propio() {
    local existia="${1:-true}" desde="${2:-0}" ruta mtime i
    [ "${Package:-}" = pacman ] || return 1
    ruta="${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}"
    [ -e "$ruta" ] || return 1
    [ "$existia" = true ] && return 1
    # Dar un margen a que un gestor recién cancelado termine de salir.
    for i in 1 2 3 4 5 6 7 8 9 10; do
        stk_gestor_proceso || break
        sleep 1
    done
    stk_gestor_proceso && return 1
    mtime=$(stat -c %Y "$ruta" 2>/dev/null)
    [[ "$mtime" =~ ^[0-9]+$ ]] || return 1
    [ "$mtime" -ge $(( desde - 5 )) ] || return 1
    rm -f -- "$ruta" 2>/dev/null || return 1
    registrar_log "$LOG_WARN" "PACMAN: lock huérfano de esta ejecución retirado ($ruta)"
    return 0
}

# ==============================================================================
#  LOCK EXCLUSIVO (compartido por la sesión interactiva y el cron)
# ==============================================================================
STK_LOCK_FD=""
stk_lock_adquirir() {
    command -v flock >/dev/null 2>&1 || return 0

    local lock_dir="/run/lock"
    [ -d "$lock_dir" ] || lock_dir="/var/lock"
    [ -d "$lock_dir" ] || return 0

    STK_LOCK_FILE="$lock_dir/stk_auto.lock"
    if ! { exec 9>"$STK_LOCK_FILE"; } 2>/dev/null; then
        STK_LOCK_FILE=""
        return 0
    fi
    if ! flock -n 9; then
        exec 9>&-
        STK_LOCK_FILE=""
        return 1
    fi
    STK_LOCK_FD=9
    return 0
}

stk_lock_liberar() {
    [ -n "$STK_LOCK_FD" ] || return 0
    flock -u 9 2>/dev/null
    exec 9>&-
    STK_LOCK_FD=""
}

# ==============================================================================
#  PREFLIGHT
#  Rellena: PRE_RED, PRE_ESPACIO_MB, PRE_ESPACIO_OK, PRE_GESTOR_LIBRE,
#           PRE_GESTOR_ESTADO (libre|ocupado|bloqueado), PRE_BATERIA, PRE_AVISOS
# ==============================================================================
stk_preflight() {
    stk_detectar_gestor
    PRE_RED="ok"
    PRE_ESPACIO_MB=0
    PRE_ESPACIO_OK=true
    PRE_GESTOR_LIBRE=true
    PRE_GESTOR_ESTADO="libre"
    PRE_BATERIA="N/D"
    PRE_AVISOS=()

    local -a urls_red=()
    if [ "${IMMUTABLE:-false}" = true ]; then
        urls_red=(https://fedoraproject.org)
    else
        case "${Package:-unknown}" in
            apt)    urls_red=(https://deb.debian.org https://archive.ubuntu.com) ;;
            pacman) urls_red=(https://archlinux.org https://mirror.rackspace.com) ;;
            dnf)    urls_red=(https://fedoraproject.org) ;;
            zypper) urls_red=(https://www.opensuse.org) ;;
            *)      urls_red=(https://deb.debian.org https://archlinux.org) ;;
        esac
    fi

    local url red_ok=false
    for url in "${urls_red[@]}"; do
        if curl -sI --max-time 5 "$url" >/dev/null 2>&1; then
            red_ok=true
            break
        fi
    done
    if [ "$red_ok" = false ]; then
        PRE_RED="sin conexión"
        PRE_AVISOS+=("Sin conexión a Internet: se omite la actualización")
    fi

    PRE_ESPACIO_RUTA="/"
    if [ "${IMMUTABLE:-false}" = true ]; then
        local libre_mb ruta
        PRE_ESPACIO_RUTA=""
        for ruta in /var /boot; do
            [ -d "$ruta" ] || continue
            libre_mb=$(df -Pm "$ruta" 2>/dev/null | awk 'NR==2 {print $4}')
            [[ "$libre_mb" =~ ^[0-9]+$ ]] || continue
            if [ -z "$PRE_ESPACIO_RUTA" ] || [ "$libre_mb" -lt "$PRE_ESPACIO_MB" ]; then
                PRE_ESPACIO_MB=$libre_mb
                PRE_ESPACIO_RUTA=$ruta
            fi
        done
        if [ -z "$PRE_ESPACIO_RUTA" ]; then
            PRE_ESPACIO_MB=0
            PRE_ESPACIO_RUTA="/var"
        fi
    else
        PRE_ESPACIO_MB=$(df -Pm / 2>/dev/null | awk 'NR==2 {print $4}')
        [[ "$PRE_ESPACIO_MB" =~ ^[0-9]+$ ]] || PRE_ESPACIO_MB=0
    fi
    if [ "$PRE_ESPACIO_MB" -lt "$AUTO_MIN_ESPACIO_MB" ]; then
        PRE_ESPACIO_OK=false
        PRE_AVISOS+=("Espacio libre bajo en ${PRE_ESPACIO_RUTA} (${PRE_ESPACIO_MB} MB < ${AUTO_MIN_ESPACIO_MB} MB): se omite la actualización")
    fi

    local estado_gestor
    stk_gestor_estado; estado_gestor=$?
    if [ "$estado_gestor" -eq 2 ]; then
        PRE_GESTOR_LIBRE=false
        PRE_GESTOR_ESTADO="bloqueado"
        PRE_AVISOS+=("pacman está bloqueado por un lock huérfano (${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}): se omite la actualización. Desbloquéalo de forma guiada con STK → Mantenimiento → Desbloqueo guiado de gestores (UNLOCK4ME) o 'sudo stk.sh -U'.")
    elif [ "$estado_gestor" -eq 1 ]; then
        PRE_GESTOR_ESTADO="ocupado"
        echo "   ⏳ Gestor de paquetes ocupado; esperando hasta 60 s..."
        local i
        for i in $(seq 1 12); do
            sleep 5
            stk_gestor_estado; estado_gestor=$?
            if [ "$estado_gestor" -eq 0 ]; then
                PRE_GESTOR_ESTADO="libre"
                break
            fi
            if [ "$estado_gestor" -eq 2 ]; then
                PRE_GESTOR_ESTADO="bloqueado"
                break
            fi
        done
        if [ "$PRE_GESTOR_ESTADO" = "bloqueado" ]; then
            PRE_GESTOR_LIBRE=false
            PRE_AVISOS+=("pacman quedó bloqueado por un lock huérfano durante la espera (${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}): se omite la actualización. Usa STK → Mantenimiento → Desbloqueo guiado de gestores (UNLOCK4ME) o 'sudo stk.sh -U'.")
        elif [ "$PRE_GESTOR_ESTADO" != "libre" ]; then
            PRE_GESTOR_LIBRE=false
            PRE_AVISOS+=("Gestor de paquetes ocupado tras 60 s: se omite la actualización. Espera a que termine el proceso en curso. El modo auto nunca mata procesos por su cuenta.")
        fi
    fi

    local bat cap estado
    for bat in /sys/class/power_supply/BAT*; do
        [ -r "$bat/capacity" ] || continue
        cap=$(cat "$bat/capacity" 2>/dev/null)
        estado=$(cat "$bat/status" 2>/dev/null)
        PRE_BATERIA="${cap}% (${estado})"
        if [ "$estado" = "Discharging" ] && [ "${cap:-100}" -lt 20 ]; then
            PRE_AVISOS+=("Batería baja (${cap}%) y sin cargador")
        fi
        break
    done

    echo "   Red: ${PRE_RED}   Espacio: ${PRE_ESPACIO_MB} MB (${PRE_ESPACIO_RUTA})   Batería: ${PRE_BATERIA}"
    local aviso
    for aviso in "${PRE_AVISOS[@]}"; do
        echo "   ⚠ $aviso"
        # Los avisos del preflight antes solo se veían en pantalla: ahora
        # quedan también en la bitácora para que no se pierdan.
        registrar_log "$LOG_WARN" "PREFLIGHT: $aviso"
    done
}

# ==============================================================================
#  SNAPSHOT PREVIO
#  Rellena: SNAPSHOT_METODO, SNAPSHOT_OK
# ==============================================================================
stk_snapshot() {
    SNAPSHOT_METODO="ninguno"
    SNAPSHOT_OK=false

    if command -v snapper >/dev/null 2>&1 && snapper list-configs >/dev/null 2>&1; then
        local cfg
        cfg=$(snapper list-configs 2>/dev/null | awk -F'|' 'NF > 1 && $1 !~ /Config|^-/ {gsub(/ /, "", $1); print $1; exit}')
        if [ -n "$cfg" ] && snapper -c "$cfg" create -d "STK auto pre-update $(date '+%F %T')" >/dev/null 2>&1; then
            SNAPSHOT_METODO="snapper ($cfg)"
            SNAPSHOT_OK=true
            registrar_log "$LOG_INFO" "SNAPSHOT: snapper ($cfg)"
            return 0
        fi
    fi

    if command -v timeshift >/dev/null 2>&1 \
       && { [ -f /etc/timeshift/timeshift.json ] || [ -f /etc/timeshift.json ]; }; then
        local -a TMO_TS=()
        stk_timeout TMO_TS 300
        if "${TMO_TS[@]}" timeshift --create --scripted --comments "STK auto pre-update" >/dev/null 2>&1; then
            SNAPSHOT_METODO="timeshift"
            SNAPSHOT_OK=true
            registrar_log "$LOG_INFO" "SNAPSHOT: timeshift"
            return 0
        fi
    fi

    local dir="$STK_ESTADO_DIR/snapshots/$(date '+%Y%m%d_%H%M%S')"
    if mkdir -p "$dir" 2>/dev/null; then
        case "${Package:-unknown}" in
            apt)    dpkg --get-selections > "$dir/dpkg-selections.txt" 2>/dev/null ;;
            pacman) pacman -Qqe > "$dir/pacman-explicit.txt" 2>/dev/null ;;
            dnf|zypper) rpm -qa > "$dir/rpm-packages.txt" 2>/dev/null ;;
        esac
        [ "${IMMUTABLE:-false}" = true ] && rpm-ostree status > "$dir/rpm-ostree-status.txt" 2>/dev/null
        SNAPSHOT_METODO="lista de paquetes ($dir)"
        SNAPSHOT_OK=true
        registrar_log "$LOG_INFO" "SNAPSHOT: lista de paquetes en $dir"
        return 0
    fi

    SNAPSHOT_METODO="ninguno"
    registrar_log "$LOG_WARN" "SNAPSHOT: no se pudo crear ningún punto de recuperación"
    return 1
}

# ==============================================================================
#  INCIDENCIAS DE ACTUALIZACIÓN
#  Extrae líneas de error/aviso del log volátil y las deja en bitácora y en
#  ACT_INCIDENCIAS para que el resumen final las muestre.
# ==============================================================================
stk_extraer_incidencias() {
    local logfile="$1" nivel="${2:-$LOG_WARN}"
    [ -s "$logfile" ] || return 0
    declare -p ACT_INCIDENCIAS >/dev/null 2>&1 || ACT_INCIDENCIAS=()

    local linea limpia existente duplicado nuevos=0
    while IFS= read -r linea || [ -n "$linea" ]; do
        [ "$nuevos" -ge 12 ] && break
        # Las líneas que STK añade al log con el comando ejecutado no son
        # incidencias del gestor (contienen "Timeout"/"lock" en las opciones).
        case "$linea" in
            '[STK] CMD:'*) continue ;;
        esac
        stk_limpiar_linea "$linea" limpia
        limpia="${limpia:0:200}"
        [ -n "$limpia" ] || continue

        # El progreso y los nombres de paquetes NO son errores. En especial,
        # "filelock" no debe contarse como un problema de lock.
        if stk_progreso_es_barra "${Package:-}" "$limpia" \
           || [[ "$limpia" =~ ^[[:space:]]*\([0-9]+/[0-9]+\)[[:space:]] ]] \
           || [[ "$limpia" =~ ^[[:space:]]*(Packages|Unpacking|Desempaquetando|Setting[[:space:]]+up|Configurando|Upgrading|Actualizando|Installing|Instalando|Removing|Eliminando|Reinstalling|Reinstalando|Downgrading|Rebajando|Get:|Fetched)[[:space:]:] ]] \
           || [[ "$limpia" == *" -> "* ]]; then
            continue
        fi

        # Solo palabras completas: "lock"/"bloqueado" como término, nunca
        # dentro de un nombre de paquete (python-filelock).
        if ! [[ "$limpia" =~ (^|[^[:alnum:]_])(error|failed|failure|warning|warn|E:|W:|cannot|unable|no[[:space:]]se[[:space:]]pudo|no[[:space:]]se[[:space:]]ha[[:space:]]podido|falló|fallido|lock|bloquead[a-z]*)([^[:alnum:]_]|$) ]]; then
            continue
        fi

        duplicado=false
        for existente in "${ACT_INCIDENCIAS[@]}"; do
            [ "$existente" = "$limpia" ] && { duplicado=true; break; }
        done
        [ "$duplicado" = true ] && continue

        ACT_INCIDENCIAS+=("$limpia")
        registrar_log "$nivel" "ACTUALIZACIÓN: $limpia"
        nuevos=$(( nuevos + 1 ))
    done < "$logfile"
}

# ==============================================================================
#  PAQUETES REALMENTE PROCESADOS
#  Lee la salida capturada de cada fase (ya limpia de ANSI/CR) y deja los
#  nombres en STK_PKGS_ACT, sin duplicados. No consulta listados previos: lo que
#  cuenta es lo que el gestor ha hecho, no lo que tenía pendiente.
#  Uso: stk_extraer_paquetes_log <gestor> <archivo>
# ==============================================================================
STK_PKGS_ACT=()
stk_extraer_paquetes_log() {
    local gestor="${1:-}" archivo="${2:-}" linea nombre tok
    local -a alternativas=() tokens=()
    local i
    STK_PKGS_ACT=()
    [ -n "$archivo" ] && [ -r "$archivo" ] || return 0

    local -A visto=()
    while IFS= read -r linea || [ -n "$linea" ]; do
        nombre=""
        case "$gestor" in
            apt)
                if [[ "$linea" =~ ^[[:space:]]*(Unpacking|Desempaquetando)[[:space:]]+([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[2]}"
                elif [[ "$linea" =~ ^[[:space:]]*(Setting up|Configurando)[[:space:]]+([^[:space:]]+) ]]; then
                    alternativas+=("${BASH_REMATCH[2]}")
                fi
                ;;
            pacman)
                if [[ "$linea" =~ ^[[:space:]]*\([0-9]+/[0-9]+\)[[:space:]]+(upgrading|installing|reinstalling|downgrading|actualizando|instalando|reinstalando|rebajando)[[:space:]]+([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[2]}"
                elif [[ "$linea" =~ ^[[:space:]]*Packages[[:space:]]*\([0-9]+\)[[:space:]]+(.+)$ ]]; then
                    # Respaldo: "Packages (2) foo-1.0-1 -> foo-1.1-1 bar-2 -> bar-3".
                    tokens=()
                    read -r -a tokens <<< "${BASH_REMATCH[1]}"
                    for ((i=0; i<${#tokens[@]}-1; i++)); do
                        if [ "${tokens[$i]}" = '->' ]; then
                            tok="${tokens[$((i+1))]}"
                            alternativas+=("${tok%%-[0-9]*}")
                        fi
                    done
                fi
                ;;
            dnf)
                if [[ "$linea" =~ ^[[:space:]]*(Upgrading|Installing|Reinstalling|Downgrading|Actualizando|Instalando|Reinstalando|Rebajando)[[:space:]]*:[[:space:]]*([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[2]}"
                fi
                ;;
            zypper)
                if [[ "$linea" =~ ^[[:space:]]*\([0-9]+/[0-9]+\)[[:space:]]+(Installing|Upgrading|Removing|Instalando|Actualizando|Eliminando)[[:space:]]*:[[:space:]]*([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[2]}"
                fi
                ;;
            apk)
                if [[ "$linea" =~ ^[[:space:]]*(Upgrading|Installing|Actualizando|Instalando)[[:space:]]+([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[2]}"
                    nombre="${nombre%(}"   # "bash (1.0 -> 1.1)" -> "bash"
                fi
                ;;
            flatpak)
                # Salida clásica / --noninteractive: "Updating <id>/arch/rama ...".
                # El contador "1/2:" obliga a llevar ':' para no confundirlo con
                # las líneas de progreso "Updating 1/9" de flatpak >= 1.17.
                if [[ "$linea" =~ ^[[:space:]]*(Updating|Installing|Actualizando|Instalando)([[:space:]]+[0-9]+/[0-9]+:)?[[:space:]]+([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[3]}"
                    nombre="${nombre%%/*}"   # ref: id/arch/rama -> id
                    # Un ID de app flatpak siempre tiene al menos un punto
                    # (org.foo.App). Los contadores sueltos ("1/9") no lo tienen.
                    [[ "$nombre" == *.* ]] || nombre=""
                fi
                # Tabla "fancy" de flatpak >= 1.17: "  1.  org.foo.App  x86_64 ...".
                if [ -z "$nombre" ] && [[ "$linea" =~ ^[[:space:]]*[0-9]+[.][[:space:]]+([^[:space:]]+) ]]; then
                    nombre="${BASH_REMATCH[1]}"
                    [[ "$nombre" == *.* ]] || nombre=""
                fi
                ;;
            *) return 0 ;;
        esac
        [ -z "$nombre" ] && continue
        case "$gestor" in
            dnf|zypper) nombre="${nombre%%-[0-9]*}" ;;  # quita versión/arquitectura
        esac
        [ -n "$nombre" ] || continue
        [ -n "${visto[$nombre]:-}" ] && continue
        visto[$nombre]=1
        STK_PKGS_ACT+=("$nombre")
    done < "$archivo"

    # Respaldo: "Configurando …" o el resumen "foo-viejo -> foo-nuevo".
    for nombre in "${alternativas[@]}"; do
        [ -n "$nombre" ] || continue
        [ -n "${visto[$nombre]:-}" ] && continue
        visto[$nombre]=1
        STK_PKGS_ACT+=("$nombre")
    done
}

# Motivo de cancelación en una sola frase, compartida con el resumen final.
stk_motivo_cancelacion() {
    case "${1:-${ACT_MOTIVO:-inactividad}}" in
        maximo)  printf 'tiempo máximo (%ss)' "${AUTO_TIMEOUT_MAXIMO:-0}" ;;
        usuario) printf 'usuario' ;;
        *)       printf 'sin actividad (%ss)' "${AUTO_TIMEOUT_SINACTIVIDAD:-600}" ;;
    esac
}

# ¿Menciona la salida cambios aunque no hayamos podido extraer los nombres?
# Evita afirmar "sin cambios" cuando el formato del gestor ha cambiado.
stk_log_tiene_cambios() {
    local archivo="${1:-}"
    [ -r "$archivo" ] || return 1
    grep -qiE '(unpacking|desempaquetando|upgrading|actualizando|updating|installing|instalando|setting up|configurando| -> )' "$archivo" 2>/dev/null
}

# ==============================================================================
#  ACTUALIZACIÓN UNIFICADA (PERFIL AUTO)
#  Una sola pasada: sin prompts, con fases acotadas y NUNCA full-upgrade salvo
#  configuración explícita. Se usa tanto en modo_auto como en el cron.
#  Rellena: ESTADO_ACT, PKGS_ACTUALIZADOS, FLATPAKS_ACT, SNAPS_ACT,
#           RES_FLATPAK, RES_SNAP, ACT_INCIDENCIAS, RES_ACTUALIZACION, ACT_FASES
#  Devuelve: 0 ok | 124 timeout | otro código de error
# ==============================================================================
stk_actualizar() {
    stk_detectar_gestor
    ESTADO_ACT=1
    PKGS_ACTUALIZADOS=()
    FLATPAKS_ACT=()
    SNAPS_ACT=()
    RES_FLATPAK=""
    RES_SNAP=""
    ACT_INCIDENCIAS=()
    RES_ACTUALIZACION="Sin procesar"
    ACT_FASES=()
    ACT_DETALLE_ESTADO="no_ejecutado"   # lo ajusta el resumen final

    local PERFIL="AUTO"
    local ETIQUETA_GESTOR="${Package}"
    [ "${IMMUTABLE:-false}" = true ] && ETIQUETA_GESTOR="rpm-ostree"

    local LOG_TEMP_ACT
    LOG_TEMP_ACT=$(mktemp "${TMPDIR:-/tmp}/stk-act.XXXXXX" 2>/dev/null) || LOG_TEMP_ACT="${TMPDIR:-/tmp}/stk-act.$$"
    local mostrar_salida="${STK_ACTUALIZAR_MOSTRAR_SALIDA:-true}"
    case "$mostrar_salida" in
        true|false|resumen) ;;
        *) mostrar_salida="true" ;;
    esac
    STK_ACT_LOG="$LOG_TEMP_ACT"
    STK_ACT_MODO="$mostrar_salida"
    STK_ACT_AVISOS_N=0
    STK_ACT_AVISOS_VISTOS=()
    ACT_MOTIVO=""

    local -a TMO_EXTRA=()
    stk_timeout_fase TMO_EXTRA "$AUTO_TIMEOUT_EXTRA"

    local metodo="${AUTO_APT_METODO:-upgrade}"
    [[ "$metodo" =~ ^(upgrade|full-upgrade)$ ]] || metodo="upgrade"
    [ "$metodo" = "full-upgrade" ] && \
        registrar_log "$LOG_WARN" "[AUTO] AVISO: full-upgrade activado explícitamente."

    local DEBIAN_FRONTEND_SAVE="${DEBIAN_FRONTEND:-}"
    local NEEDRESTART_SAVE="${NEEDRESTART_MODE:-}"
    stk_entorno_sin_prompts

    local rc=0 espera=0 inicio fin
    local PACMAN_LOCK_PREVIO=false
    if [ "${Package:-}" = pacman ] && [ -e "${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}" ]; then
        PACMAN_LOCK_PREVIO=true
    fi

    if [ "${IMMUTABLE:-false}" = true ]; then
        : > "$LOG_TEMP_ACT"
        stk_fase_ejecutar "$PERFIL" "rpm-ostree-upgrade" "rpm-ostree upgrade" \
            "$AUTO_TIMEOUT_SINACTIVIDAD" rpm-ostree upgrade
        rc=$?
    else
        case "${Package:-unknown}" in
            apt)
                # No se cuenta aquí lo pendiente: el detalle se extrae al final
                # de la fase desde la salida real del gestor.
                local -a APT_OPTS=(
                    -o Acquire::http::Timeout=30
                    -o Acquire::https::Timeout=30
                    -o DPkg::Lock::Timeout=60
                    -o Dpkg::Use-Pty=0
                    -o 'Dpkg::Options::=--force-confdef'
                    -o 'Dpkg::Options::=--force-confold'
                )
                : > "$LOG_TEMP_ACT"
                stk_gestor_esperar 30
                espera=$?
                if [ "$espera" -ne 0 ]; then
                    if [ "$espera" -eq 2 ]; then
                        printf 'ERROR: gestor bloqueado por un lock huérfano; se omite la actualización.\n' >> "$LOG_TEMP_ACT"
                        ACT_MOTIVO="lock"
                    else
                        printf 'WARNING: gestor de paquetes ocupado; se omite la actualización.\n' >> "$LOG_TEMP_ACT"
                        ACT_MOTIVO="ocupado"
                    fi
                    rc=1
                else
                    stk_fase_ejecutar "$PERFIL" "apt-update" "apt update" \
                        "$AUTO_TIMEOUT_SINACTIVIDAD" apt-get update -y "${APT_OPTS[@]}"
                    rc=$?
                    if [ "$rc" -eq 0 ] && [ "${STK_ABORTADO:-false}" != true ]; then
                        stk_fase_ejecutar "$PERFIL" "apt-$metodo" "apt $metodo" \
                            "$AUTO_TIMEOUT_SINACTIVIDAD" apt-get "$metodo" -y "${APT_OPTS[@]}"
                        rc=$?
                    fi
                fi
                # El perfil auto NUNCA repara automáticamente: solo avisa.
                if [ "$rc" -ne 0 ] && stk_dpkg_roto; then
                    echo "WARNING: dpkg tiene configuración pendiente; usa Menú Mantenimiento → Reparar." >> "$LOG_TEMP_ACT"
                fi
                PKGS_ACTUALIZADOS=()
                if [ "$rc" -eq 0 ]; then
                    stk_extraer_paquetes_log apt "$LOG_TEMP_ACT"
                    PKGS_ACTUALIZADOS=("${STK_PKGS_ACT[@]}")
                fi
                ESTADO_ACT=$rc
                ;;
            pacman)
                : > "$LOG_TEMP_ACT"
                stk_gestor_esperar 30
                espera=$?
                if [ "$espera" -eq 2 ]; then
                    printf 'ERROR: pacman bloqueado por un lock huérfano (%s). Usa UNLOCK4ME o "sudo stk.sh -U".\n' \
                        "${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}" >> "$LOG_TEMP_ACT"
                    registrar_log "$LOG_ERR" "[AUTO] pacman bloqueado por lock huérfano: ${STK_GESTOR_LOCK_PACMAN:-/var/lib/pacman/db.lck}"
                    ACT_MOTIVO="lock"
                    rc=1
                elif [ "$espera" -ne 0 ]; then
                    printf 'WARNING: gestor de paquetes ocupado; se omite la actualización.\n' >> "$LOG_TEMP_ACT"
                    ACT_MOTIVO="ocupado"
                    rc=1
                else
                    local t_pacman
                    t_pacman=$(date +%s)
                    stk_fase_ejecutar "$PERFIL" "pacman-syu" "pacman -Syu" \
                        "$AUTO_TIMEOUT_SINACTIVIDAD" pacman -Syu --noconfirm --color never
                    rc=$?
                    # Si lo cancelamos nosotros, el lock pudo quedar huérfano.
                    if [ "$rc" -ne 0 ] && [ "${STK_CMDL_MATADO:-false}" = true ]; then
                        if stk_pacman_lock_limpiar_propio "$PACMAN_LOCK_PREVIO" "$t_pacman"; then
                            printf 'WARNING: lock de pacman de esta ejecución retirado tras la cancelación.\n' >> "$LOG_TEMP_ACT"
                        fi
                    fi
                    PKGS_ACTUALIZADOS=()
                    if [ "$rc" -eq 0 ]; then
                        stk_extraer_paquetes_log pacman "$LOG_TEMP_ACT"
                        PKGS_ACTUALIZADOS=("${STK_PKGS_ACT[@]}")
                    fi
                fi
                ESTADO_ACT=$rc
                ;;
            dnf)
                : > "$LOG_TEMP_ACT"
                stk_fase_ejecutar "$PERFIL" "dnf-upgrade" "dnf upgrade" \
                    "$AUTO_TIMEOUT_SINACTIVIDAD" dnf upgrade --refresh -y --color=never
                rc=$?
                ESTADO_ACT=$rc
                PKGS_ACTUALIZADOS=()
                if [ "$rc" -eq 0 ]; then
                    stk_extraer_paquetes_log dnf "$LOG_TEMP_ACT"
                    PKGS_ACTUALIZADOS=("${STK_PKGS_ACT[@]}")
                fi
                ;;
            zypper)
                : > "$LOG_TEMP_ACT"
                stk_fase_ejecutar "$PERFIL" "zypper-refresh" "zypper refresh" \
                    "$AUTO_TIMEOUT_SINACTIVIDAD" zypper refresh
                rc=$?
                ESTADO_ACT=$rc
                if [ "$rc" -eq 0 ] && [ "${STK_ABORTADO:-false}" != true ]; then
                    stk_fase_ejecutar "$PERFIL" "zypper-update" "zypper update" \
                        "$AUTO_TIMEOUT_SINACTIVIDAD" zypper --non-interactive update
                    rc=$?
                    ESTADO_ACT=$rc
                fi
                PKGS_ACTUALIZADOS=()
                if [ "$rc" -eq 0 ]; then
                    stk_extraer_paquetes_log zypper "$LOG_TEMP_ACT"
                    PKGS_ACTUALIZADOS=("${STK_PKGS_ACT[@]}")
                fi
                ;;
            apk)
                : > "$LOG_TEMP_ACT"
                stk_fase_ejecutar "$PERFIL" "apk-update" "apk update" \
                    "$AUTO_TIMEOUT_SINACTIVIDAD" apk update
                rc=$?
                ESTADO_ACT=$rc
                if [ "$rc" -eq 0 ] && [ "${STK_ABORTADO:-false}" != true ]; then
                    stk_fase_ejecutar "$PERFIL" "apk-upgrade" "apk upgrade" \
                        "$AUTO_TIMEOUT_SINACTIVIDAD" apk upgrade
                    rc=$?
                    ESTADO_ACT=$rc
                fi
                PKGS_ACTUALIZADOS=()
                if [ "$rc" -eq 0 ]; then
                    stk_extraer_paquetes_log apk "$LOG_TEMP_ACT"
                    PKGS_ACTUALIZADOS=("${STK_PKGS_ACT[@]}")
                fi
                ;;
            *)
                echo "❌ Actualización no soportada para ${Package:-desconocido}"
                registrar_log "$LOG_ERR" "[AUTO] Gestor no soportado (${Package:-desconocido})"
                rc=1
                ;;
        esac
    fi
    ESTADO_ACT=$rc   # también cubre la rama inmutable (rpm-ostree)

    # Ctrl+C/SIGTERM: no seguir con complementos tras una cancelación.
    if [ "${STK_ABORTADO:-false}" = true ]; then
        ESTADO_ACT=130
        ACT_MOTIVO="usuario"
        rc=130
    fi

    # Flatpak y Snap: opcionales, timeout propio y corto; nunca bloquean al gestor.
    if [ "${STK_ABORTADO:-false}" != true ] \
       && [ "${AUTO_FLATPAK_UPDATE:-true}" = true ] && command -v flatpak >/dev/null 2>&1; then
        echo ""
        echo "📦 Comprobando y actualizando Flatpak..."
        local LOG_FLATPAK
        LOG_FLATPAK=$(mktemp "${TMPDIR:-/tmp}/stk-flatpak.XXXXXX" 2>/dev/null) || LOG_FLATPAK="${TMPDIR:-/tmp}/stk-flatpak.$$"
        inicio=$(date +%s)
        stk_act_cmd "flatpak update" "${TMO_EXTRA[@]}" flatpak update -y
        stk_latido_iniciar "flatpak update"
        if [ "$mostrar_salida" = true ]; then
            "${TMO_EXTRA[@]}" flatpak update -y </dev/null 9>&- 2>&1 | tee "$LOG_FLATPAK"
        else
            "${TMO_EXTRA[@]}" flatpak update -y </dev/null 9>&- > "$LOG_FLATPAK" 2>&1
        fi
        rc=${PIPESTATUS[0]}
        stk_latido_detener
        fin=$(date +%s)
        stk_fase_log "$PERFIL" "flatpak-update" "$inicio" "$fin" "$rc"
        stk_extraer_paquetes_log flatpak "$LOG_FLATPAK"
        FLATPAKS_ACT=("${STK_PKGS_ACT[@]}")
        if grep -qi -E "nothing to do|nothing updated|nada que hacer" "$LOG_FLATPAK" \
           || [ ${#FLATPAKS_ACT[@]} -eq 0 ]; then
            RES_FLATPAK="Flatpak: Sin cambios."
        else
            RES_FLATPAK="Flatpak: ${#FLATPAKS_ACT[@]} aplicación(es) actualizada(s)."
        fi
        stk_extraer_incidencias "$LOG_FLATPAK"
        rm -f "$LOG_FLATPAK"
    fi

    if [ "${STK_ABORTADO:-false}" != true ] \
       && [ "${AUTO_SNAP_REFRESH:-true}" = true ] && command -v snap >/dev/null 2>&1; then
        echo ""
        echo "📦 Comprobando Snap..."
        local -a SNAPS_INSTALADOS=()
        mapfile -t SNAPS_INSTALADOS < <(snap list 2>/dev/null | awk 'NR > 1 && NF > 1 {print $1}')
        if [ ${#SNAPS_INSTALADOS[@]} -eq 0 ]; then
            RES_SNAP="Snap: sin paquetes instalados."
            registrar_log "$LOG_INFO" "[AUTO] SNAP: sin paquetes instalados; se omite el refresco."
        else
            # Consulta de solo lectura: evita un refresh innecesario (y su timeout).
            local LOG_SNAP_LIST LOG_SNAP pendiente=false
            LOG_SNAP_LIST=$(mktemp "${TMPDIR:-/tmp}/stk-snap-list.XXXXXX" 2>/dev/null) || LOG_SNAP_LIST="${TMPDIR:-/tmp}/stk-snap-list.$$"
            inicio=$(date +%s)
            stk_act_cmd "snap refresh --list" "${TMO_EXTRA[@]}" snap refresh --list
            stk_latido_iniciar "snap refresh --list"
            if [ "$mostrar_salida" = true ]; then
                "${TMO_EXTRA[@]}" snap refresh --list </dev/null 9>&- 2>&1 | tee "$LOG_SNAP_LIST"
            else
                "${TMO_EXTRA[@]}" snap refresh --list </dev/null 9>&- > "$LOG_SNAP_LIST"
            fi
            rc=${PIPESTATUS[0]}
            stk_latido_detener
            fin=$(date +%s)
            stk_fase_log "$PERFIL" "snap-list" "$inicio" "$fin" "$rc"
            if [ "$rc" -eq 0 ] \
               && ! grep -qiE 'all snaps? are up.?to.?date|no updates|sin actualizaciones' "$LOG_SNAP_LIST" \
               && grep -qiE '^Name[[:space:]]+Version' "$LOG_SNAP_LIST"; then
                pendiente=true
            fi
            if [ "$pendiente" = false ]; then
                RES_SNAP="Snap: sin cambios."
                registrar_log "$LOG_INFO" "[AUTO] SNAP: sin actualizaciones pendientes."
            else
                LOG_SNAP=$(mktemp "${TMPDIR:-/tmp}/stk-snap.XXXXXX" 2>/dev/null) || LOG_SNAP="${TMPDIR:-/tmp}/stk-snap.$$"
                inicio=$(date +%s)
                stk_act_cmd "snap refresh" "${TMO_EXTRA[@]}" snap refresh
                stk_latido_iniciar "snap refresh"
                if [ "$mostrar_salida" = true ]; then
                    "${TMO_EXTRA[@]}" snap refresh </dev/null 9>&- 2>&1 | tee "$LOG_SNAP"
                else
                    "${TMO_EXTRA[@]}" snap refresh </dev/null 9>&- > "$LOG_SNAP"
                fi
                rc=${PIPESTATUS[0]}
                stk_latido_detener
                fin=$(date +%s)
                stk_fase_log "$PERFIL" "snap-refresh" "$inicio" "$fin" "$rc"
                if [ "$rc" -eq 0 ]; then
                    mapfile -t SNAPS_ACT < <(awk 'NR > 1 && NF > 1 {print $1}' "$LOG_SNAP_LIST")
                    if [ ${#SNAPS_ACT[@]} -gt 0 ]; then
                        RES_SNAP="Snap: ${#SNAPS_ACT[@]} paquete(s) actualizado(s)."
                    else
                        RES_SNAP="Snap: refresco ejecutado (detalle en bitácora)."
                    fi
                else
                    RES_SNAP="Snap: error al refrescar (código $rc)."
                    SNAPS_ACT=()
                fi
                stk_extraer_incidencias "$LOG_SNAP"
                rm -f "$LOG_SNAP"
            fi
            stk_extraer_incidencias "$LOG_SNAP_LIST"
            rm -f "$LOG_SNAP_LIST"
        fi
    fi

    if [ -n "$DEBIAN_FRONTEND_SAVE" ]; then
        export DEBIAN_FRONTEND="$DEBIAN_FRONTEND_SAVE"
    else
        unset DEBIAN_FRONTEND
    fi
    if [ -n "$NEEDRESTART_SAVE" ]; then
        export NEEDRESTART_MODE="$NEEDRESTART_SAVE"
    else
        unset NEEDRESTART_MODE
    fi
    unset UCF_FORCE_CONFFOLD
    stk_latido_detener

    # Antes de borrar el log volátil, rescatamos errores y avisos.
    stk_extraer_incidencias "$LOG_TEMP_ACT" "$LOG_ERR"

    if [ "$ESTADO_ACT" -eq 0 ]; then
        if [ "${IMMUTABLE:-false}" = true ]; then
            RES_ACTUALIZACION="✔ Imagen del sistema preparada (rpm-ostree). Reinicia para aplicar."
        else
            RES_ACTUALIZACION="✔ Sistema al día ($ETIQUETA_GESTOR/$metodo: ${#PKGS_ACTUALIZADOS[@]} actualizados | $RES_FLATPAK"
            [ -n "$RES_SNAP" ] && RES_ACTUALIZACION="$RES_ACTUALIZACION | $RES_SNAP"
            RES_ACTUALIZACION="$RES_ACTUALIZACION)"
        fi
        registrar_log "$LOG_INFO" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION"
    elif [ "$ESTADO_ACT" -eq 130 ] || [ "${ACT_MOTIVO:-}" = "usuario" ]; then
        RES_ACTUALIZACION="⏹ Actualización cancelada por el usuario."
        registrar_log "$LOG_WARN" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION"
    elif [ "$ESTADO_ACT" -eq 124 ]; then
        RES_ACTUALIZACION="⏱ Cancelada por vigilancia: $(stk_motivo_cancelacion)."
        registrar_log "$LOG_WARN" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION (motivo: ${ACT_MOTIVO:-inactividad})"
    elif [ "${ACT_MOTIVO:-}" = "lock" ]; then
        RES_ACTUALIZACION="🔒 Gestor bloqueado por un lock huérfano. Usa UNLOCK4ME ('sudo stk.sh -U')."
        registrar_log "$LOG_ERR" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION"
    elif [ "${ACT_MOTIVO:-}" = "ocupado" ]; then
        RES_ACTUALIZACION="⏳ Gestor de paquetes ocupado: actualización omitida."
        registrar_log "$LOG_WARN" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION"
    else
        RES_ACTUALIZACION="❌ Error en la actualización del gestor principal ($ETIQUETA_GESTOR)."
        registrar_log "$LOG_ERR" "[AUTO] ACTUALIZACIÓN: $RES_ACTUALIZACION (código $ESTADO_ACT)"
    fi

    # Estado del desglose para el informe final: siempre hay un resultado real.
    if [ "$ESTADO_ACT" -eq 0 ]; then
        if [ "${IMMUTABLE:-false}" = true ]; then
            ACT_DETALLE_ESTADO="sin_detalle"
        elif [ ${#PKGS_ACTUALIZADOS[@]} -gt 0 ] || [ ${#FLATPAKS_ACT[@]} -gt 0 ] \
             || [ ${#SNAPS_ACT[@]} -gt 0 ]; then
            ACT_DETALLE_ESTADO="ok"
        elif stk_log_tiene_cambios "$LOG_TEMP_ACT"; then
            ACT_DETALLE_ESTADO="no_detectado"
        else
            ACT_DETALLE_ESTADO="sin_cambios"
        fi
    elif [ "$ESTADO_ACT" -eq 124 ] || [ "$ESTADO_ACT" -eq 130 ]; then
        ACT_DETALLE_ESTADO="cancelado"
    else
        ACT_DETALLE_ESTADO="no_ejecutado"
    fi
    registrar_log "$LOG_INFO" "[AUTO] DETALLE PAQUETES: estado=$ACT_DETALLE_ESTADO | sistema=${#PKGS_ACTUALIZADOS[@]} flatpak=${#FLATPAKS_ACT[@]} snap=${#SNAPS_ACT[@]}"

    ACT_LOG_DETALLE="${TMPDIR:-/tmp}/stk-actualizacion-detalle.log"
    cp -f "$LOG_TEMP_ACT" "$ACT_LOG_DETALLE" 2>/dev/null || ACT_LOG_DETALLE=""
    rm -f "$LOG_TEMP_ACT"
    STK_ACT_LOG=""
    STK_ACT_MODO="true"
    return "$ESTADO_ACT"
}

# ==============================================================================
#  ACTUALIZACIÓN MANUAL CONFIGURABLE (PERFIL MANUAL)
#  Menú profesional controlado por el llamador. Comparte lock con auto/cron.
#  Variables de configuración (opcionales):
#    MANUAL_PERFIL          personal|servidor|personalizado (solo etiqueta/log)
#    MANUAL_METODO          upgrade|full-upgrade (apt); otros gestores mapean seguro
#    MANUAL_DRY_RUN         true|false
#    MANUAL_FLATPAK         true|false
#    MANUAL_SNAP            true|false
#    MANUAL_AUTOREMOVE      true|false
#    MANUAL_LIMPIAR_CACHE   true|false
#    MANUAL_REPARAR_DPKG    preguntar|nunca|si (solo apt, ante error)
#  Devuelve: 0 ok | 124 timeout | 2 cancelado por opción no soportada en dry-run | otro error
# ==============================================================================
stk_actualizar_manual() {
    stk_detectar_gestor
    local rc=0
    local ETIQUETA_GESTOR="${Package}"
    [ "${IMMUTABLE:-false}" = true ] && ETIQUETA_GESTOR="rpm-ostree"

    # Compatibilidad: si lo llama un flujo antiguo (p. ej. stk2.sh) sin configurar
    # MANUAL_PERFIL, se preserva el comportamiento manual histórico.
    local legacy_manual=false
    [ -z "${MANUAL_PERFIL+x}" ] && legacy_manual=true

    local perfil="${MANUAL_PERFIL:-manual-legacy}"
    local metodo="${MANUAL_METODO:-upgrade}"
    local dry_run="${MANUAL_DRY_RUN:-false}"
    local do_flatpak="${MANUAL_FLATPAK:-true}"
    local do_snap="${MANUAL_SNAP:-true}"
    local do_autoremove="${MANUAL_AUTOREMOVE:-false}"
    local do_cache="${MANUAL_LIMPIAR_CACHE:-false}"
    local reparar_dpkg="${MANUAL_REPARAR_DPKG:-preguntar}"

    if [ "$legacy_manual" = true ]; then
        metodo="${MANUAL_METODO:-full-upgrade}"
        do_autoremove="${MANUAL_AUTOREMOVE:-true}"
        reparar_dpkg="${MANUAL_REPARAR_DPKG:-preguntar}"
    fi

    [[ "$metodo" =~ ^(upgrade|full-upgrade)$ ]] || metodo="upgrade"
    [[ "$dry_run" =~ ^(true|false)$ ]] || dry_run="false"
    [[ "$do_flatpak" =~ ^(true|false)$ ]] || do_flatpak="true"
    [[ "$do_snap" =~ ^(true|false)$ ]] || do_snap="true"
    [[ "$do_autoremove" =~ ^(true|false)$ ]] || do_autoremove="false"
    [[ "$do_cache" =~ ^(true|false)$ ]] || do_cache="false"
    [[ "$reparar_dpkg" =~ ^(preguntar|nunca|si)$ ]] || reparar_dpkg="preguntar"

    if ! stk_lock_adquirir; then
        pintar "$ROJO" "❌ Ya hay otra ejecución en curso (modo auto o cron)."
        registrar_log "$LOG_WARN" "[MANUAL] Actualización cancelada: lock ocupado."
        return 3
    fi
    registrar_log "$LOG_INFO" "[MANUAL] Inicio (perfil=$perfil, gestor=$ETIQUETA_GESTOR, metodo=$metodo, dry_run=$dry_run, flatpak=$do_flatpak, snap=$do_snap, autoremove=$do_autoremove, cache=$do_cache, reparar_dpkg=$reparar_dpkg)."

    local -a TMO_UP=() TMO_UPG=() TMO_DPKG=() TMO_EXTRA=()
    stk_timeout_fase TMO_UP "$MANUAL_TIMEOUT_UPDATE"
    stk_timeout_fase TMO_UPG "$MANUAL_TIMEOUT_UPGRADE"
    stk_timeout_fase TMO_DPKG "$MANUAL_TIMEOUT_DPKG"
    stk_timeout_fase TMO_EXTRA "$MANUAL_TIMEOUT_EXTRA"
    local -a APT_NET_OPTS=(-o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o DPkg::Lock::Timeout=120)

    if [ "$dry_run" = true ]; then
        pintar "$AMARILLO" "🧪 Modo simulación: no se aplicarán cambios al sistema."
        echo ""
    fi

    if [ "${IMMUTABLE:-false}" = true ]; then
        if [ "$dry_run" = true ]; then
            pintar "$VERDE" "Comprobando actualización disponible (RPM-OSTREE, simulación)..."
            "${TMO_UPG[@]}" rpm-ostree upgrade --check </dev/null 9>&-
            rc=$?
        else
            pintar "$VERDE" "Actualizando la imagen del sistema (RPM-OSTREE)..."
            "${TMO_UPG[@]}" rpm-ostree upgrade </dev/null 9>&-
            rc=$?
            [ "$rc" -eq 0 ] && pintar "$AMARILLO" "🔄 Reinicia el sistema para aplicar la nueva imagen."
        fi
    else
        case "${Package:-unknown}" in
            apt)
                pintar "$VERDE" "Actualizando repositorios (APT)..."
                "${TMO_UP[@]}" apt-get update -y "${APT_NET_OPTS[@]}" </dev/null 9>&-
                rc=$?
                if [ "$rc" -eq 0 ]; then
                    if [ "$dry_run" = true ]; then
                        pintar "$VERDE" "Simulando $metodo (APT, sin cambios)..."
                        "${TMO_UPG[@]}" apt-get -s "$metodo" "${APT_NET_OPTS[@]}" </dev/null 9>&-
                        rc=$?
                    else
                        pintar "$VERDE" "Aplicando $metodo (APT)..."
                        "${TMO_UPG[@]}" apt-get "$metodo" "${APT_NET_OPTS[@]}" </dev/null 9>&-
                        rc=$?
                    fi
                fi
                if [ "$rc" -ne 0 ] && [ "$dry_run" = false ]; then
                    echo ""
                    pintar "$AMARILLO" "⚠️ La actualización terminó con errores (código $rc)."
                    local hacer_reparar="n"
                    case "$reparar_dpkg" in
                        si) hacer_reparar="s" ;;
                        nunca) hacer_reparar="n" ;;
                        *)
                            if [ -t 0 ]; then
                                read -r -p "¿Deseas intentar reparar el gestor con dpkg --configure -a? (s/N): " hacer_reparar
                            else
                                hacer_reparar="n"
                            fi
                            ;;
                    esac
                    if [[ "${hacer_reparar:-n}" =~ ^[sS]$ ]]; then
                        "${TMO_DPKG[@]}" dpkg --configure -a </dev/null 9>&-
                        local estado_reparacion=$?
                        if [ "$estado_reparacion" -ne 0 ]; then
                            pintar "$AMARILLO" "⚠️ La reparación con dpkg terminó con errores (código $estado_reparacion)."
                            registrar_log "$LOG_WARN" "[MANUAL] Reparación dpkg --configure -a falló (código $estado_reparacion)"
                        else
                            registrar_log "$LOG_INFO" "[MANUAL] Reparación dpkg --configure -a completada."
                        fi
                    else
                        registrar_log "$LOG_INFO" "[MANUAL] Reparación dpkg omitida (reparar_dpkg=$reparar_dpkg)."
                    fi
                fi
                if [ "$dry_run" = false ] && [ "$do_autoremove" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Eliminando paquetes huérfanos (APT autoremove)..."
                    "${TMO_EXTRA[@]}" apt-get autoremove -y </dev/null 9>&-
                fi
                if [ "$dry_run" = false ] && [ "$do_cache" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Limpiando caché APT..."
                    "${TMO_EXTRA[@]}" apt-get autoclean -y </dev/null 9>&-
                fi
                ;;
            dnf)
                if [ "$dry_run" = true ]; then
                    pintar "$VERDE" "Simulando actualización (DNF, sin cambios)..."
                    "${TMO_UPG[@]}" dnf upgrade --refresh --assumeno </dev/null 9>&-
                    rc=$?
                    [ "$rc" -eq 1 ] && rc=0  # assumeno: salida 1 cuando hay cambios pendientes
                else
                    pintar "$VERDE" "Actualizando sistema (DNF)..."
                    "${TMO_UPG[@]}" dnf upgrade --refresh -y </dev/null 9>&-
                    rc=$?
                fi
                if [ "$dry_run" = false ] && [ "$rc" -eq 0 ] && [ "$do_autoremove" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Eliminando paquetes huérfanos (DNF autoremove)..."
                    "${TMO_EXTRA[@]}" dnf autoremove -y </dev/null 9>&-
                fi
                if [ "$dry_run" = false ] && [ "$do_cache" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Limpiando caché DNF..."
                    "${TMO_EXTRA[@]}" dnf clean packages </dev/null 9>&-
                fi
                ;;
            pacman)
                if [ "$dry_run" = true ]; then
                    pintar "$VERDE" "Comprobando actualizaciones (PACMAN, sin cambios)..."
                    "${TMO_UP[@]}" pacman -Sy --noconfirm </dev/null 9>&-
                    "${TMO_UPG[@]}" pacman -Qu </dev/null 9>&-
                    rc=$?
                    [ "$rc" -eq 1 ] && rc=0  # sin paquetes pendientes
                else
                    pintar "$VERDE" "Sincronizando repositorios y sistema (PACMAN)..."
                    "${TMO_UPG[@]}" pacman -Syu --noconfirm </dev/null 9>&-
                    rc=$?
                fi
                if [ "$dry_run" = false ] && [ "$rc" -eq 0 ] && [ "$do_autoremove" = true ]; then
                    local -a huerfanos=()
                    mapfile -t huerfanos < <(pacman -Qtdq 2>/dev/null)
                    if [ ${#huerfanos[@]} -gt 0 ]; then
                        echo ""
                        pintar "$AZUL" "🧹 Eliminando huérfanos (PACMAN)..."
                        "${TMO_EXTRA[@]}" pacman -Rns --noconfirm "${huerfanos[@]}" </dev/null 9>&-
                    fi
                fi
                if [ "$dry_run" = false ] && [ "$do_cache" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Limpiando caché PACMAN..."
                    "${TMO_EXTRA[@]}" pacman -Sc --noconfirm </dev/null 9>&-
                fi
                ;;
            zypper)
                pintar "$VERDE" "Refrescando repositorios (ZYPPER)..."
                "${TMO_UP[@]}" zypper refresh </dev/null 9>&-
                rc=$?
                if [ "$rc" -eq 0 ]; then
                    if [ "$dry_run" = true ]; then
                        pintar "$VERDE" "Simulando actualización (ZYPPER, sin cambios)..."
                        "${TMO_UPG[@]}" zypper --non-interactive update --dry-run </dev/null 9>&-
                        rc=$?
                    else
                        pintar "$VERDE" "Actualizando sistema (ZYPPER)..."
                        "${TMO_UPG[@]}" zypper --non-interactive update </dev/null 9>&-
                        rc=$?
                    fi
                fi
                if [ "$dry_run" = false ] && [ "$do_cache" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Limpiando caché ZYPPER..."
                    "${TMO_EXTRA[@]}" zypper clean --all </dev/null 9>&-
                fi
                ;;
            apk)
                pintar "$VERDE" "Actualizando índices (APK)..."
                "${TMO_UP[@]}" apk update </dev/null 9>&-
                rc=$?
                if [ "$rc" -eq 0 ]; then
                    if [ "$dry_run" = true ]; then
                        pintar "$VERDE" "Simulando actualización (APK, sin cambios)..."
                        "${TMO_UPG[@]}" apk upgrade --simulate </dev/null 9>&-
                        rc=$?
                    else
                        pintar "$VERDE" "Actualizando sistema (APK)..."
                        "${TMO_UPG[@]}" apk upgrade </dev/null 9>&-
                        rc=$?
                    fi
                fi
                if [ "$dry_run" = false ] && [ "$do_cache" = true ]; then
                    echo ""
                    pintar "$AZUL" "🧹 Limpiando caché APK..."
                    "${TMO_EXTRA[@]}" apk cache clean </dev/null 9>&-
                fi
                ;;
            *)
                pintar "$ROJO" "❌ Error: No se pudo identificar un gestor de paquetes compatible."
                registrar_log "$LOG_ERR" "[MANUAL] Gestor no soportado (${Package:-desconocido})."
                rc=1
                ;;
        esac
    fi

    if [ "$do_flatpak" = true ] && command -v flatpak >/dev/null 2>&1; then
        echo ""
        if [ "$dry_run" = true ]; then
            pintar "$AZUL" "📦 Comprobando actualizaciones Flatpak (simulación)..."
            "${TMO_EXTRA[@]}" flatpak remote-ls --updates </dev/null 9>&- || true
        else
            pintar "$AZUL" "📦 Actualizando paquetes Flatpak..."
            "${TMO_EXTRA[@]}" flatpak update -y </dev/null 9>&- || true
        fi
    fi
    if [ "$do_snap" = true ] && command -v snap >/dev/null 2>&1 \
       && [ -n "$(snap list 2>/dev/null | awk 'NR > 1 && NF > 1 {print $1}')" ]; then
        echo ""
        if [ "$dry_run" = true ]; then
            pintar "$AZUL" "📦 Comprobando actualizaciones Snap (simulación)..."
            "${TMO_EXTRA[@]}" snap refresh --list </dev/null 9>&- || true
        else
            pintar "$AZUL" "📦 Actualizando paquetes Snap..."
            "${TMO_EXTRA[@]}" snap refresh </dev/null 9>&- || true
        fi
    fi

    if [ "$dry_run" = true ]; then
        if [ "$rc" -eq 0 ]; then
            pintar "$VERDE_BRILLANTE" "✔ Simulación completada. No se aplicaron cambios."
            registrar_log "$LOG_INFO" "[MANUAL] Simulación completada (perfil=$perfil, $ETIQUETA_GESTOR)."
        else
            pintar "$AMARILLO" "⚠️ La simulación terminó con código $rc."
            registrar_log "$LOG_WARN" "[MANUAL] Simulación con incidencias (perfil=$perfil, código $rc)."
        fi
    elif [ "$rc" -eq 0 ]; then
        pintar "$VERDE_BRILLANTE" "✔ ¡La actualización manual se ha completado!"
        registrar_log "$LOG_INFO" "[MANUAL] Actualización completada (perfil=$perfil, $ETIQUETA_GESTOR, metodo=$metodo)."
    elif [ "$rc" -eq 124 ]; then
        pintar "$AMARILLO" "⏱ Tiempo agotado en la actualización manual."
        registrar_log "$LOG_ERR" "[MANUAL] Tiempo agotado (código 124, perfil=$perfil)."
    else
        pintar "$ROJO" "✘ Hubo un error durante la actualización manual (código $rc)."
        registrar_log "$LOG_ERR" "[MANUAL] Fallo en actualización (perfil=$perfil, $ETIQUETA_GESTOR, código $rc)."
    fi

    stk_lock_liberar
    return "$rc"
}

# ==============================================================================
#  LIMPIEZA UNIFICADA
#  Modo "auto"     : SOLO cachés y logs. Sin desinstalar paquetes, sin papeleras.
#  Modo "completa" : además, autoremove / huérfanos y papelera, con confirmación.
#  Modo "manual"   : ejecuta solo los pasos indicados en $2 (csv):
#                    journal,cache,thumbnails,orphans,trash
#  Rellena: SUPER_LIMPIEZA_LIBERADO
# ==============================================================================
stk_limpieza() {
    stk_detectar_gestor
    local MODO="${1:-auto}"
    local PASOS_MANUAL="${2:-}"
    local -a TMO=()
    stk_timeout TMO "$AUTO_TIMEOUT_LIMPIEZA"

    local SPINNER_PID_LIMPIEZA=""
    local DO_JOURNAL=false DO_CACHE=false DO_THUMBS=false DO_ORPHANS=false DO_TRASH=false

    case "$MODO" in
        auto)
            DO_JOURNAL=true; DO_CACHE=true; DO_THUMBS=true
            ;;
        completa)
            DO_JOURNAL=true; DO_CACHE=true; DO_THUMBS=true; DO_ORPHANS=true; DO_TRASH=true
            ;;
        manual)
            [[ ",$PASOS_MANUAL," == *,journal,* ]] && DO_JOURNAL=true
            [[ ",$PASOS_MANUAL," == *,cache,* ]] && DO_CACHE=true
            [[ ",$PASOS_MANUAL," == *,thumbnails,* ]] && DO_THUMBS=true
            [[ ",$PASOS_MANUAL," == *,orphans,* ]] && DO_ORPHANS=true
            [[ ",$PASOS_MANUAL," == *,trash,* ]] && DO_TRASH=true
            ;;
        *)
            DO_JOURNAL=true; DO_CACHE=true; DO_THUMBS=true; DO_ORPHANS=true; DO_TRASH=true
            MODO="completa"
            ;;
    esac

    if [ "$MODO" = "auto" ]; then
        echo ""
        echo "🧹 Limpieza automática (modo seguro):"
        echo "   • Logs del sistema con más de ${AUTO_LIMPIEZA_LOG_DIAS} días"
        echo "   • Caché del gestor de paquetes"
        echo "   • Miniaturas de imágenes sin uso en más de 7 días"
        echo "   • NO se desinstalan paquetes, NO se tocan papeleras ni archivos personales"
        echo ""
    elif [ "$MODO" = "manual" ]; then
        echo ""
        echo "🧹 Limpieza manual (pasos seleccionados):"
        $DO_JOURNAL && echo "   • Logs del journal (>${AUTO_LIMPIEZA_LOG_DIAS} días)"
        $DO_CACHE && echo "   • Caché del gestor de paquetes"
        $DO_THUMBS && echo "   • Miniaturas antiguas (>7 días sin uso)"
        $DO_ORPHANS && echo "   • Paquetes huérfanos/dependencias sobrantes"
        $DO_TRASH && echo "   • Papelera de usuarios (con confirmación)"
        if ! $DO_JOURNAL && ! $DO_CACHE && ! $DO_THUMBS && ! $DO_ORPHANS && ! $DO_TRASH; then
            echo "   • (ningún paso seleccionado)"
            echo ""
            SUPER_LIMPIEZA_LIBERADO=0
            return 0
        fi
        echo ""
    else
        echo ""
        echo "🧹 Limpieza completa (automática):"
        echo "   • Logs del journal, caché de paquetes y miniaturas"
        echo "   • Paquetes obsoletos/huérfanos y vaciado de papeleras"
        echo ""
    fi

    # Spinner solo si hay terminal; en cron/wrapper no tiene sentido.
    if [ -t 1 ] && declare -F mostrar_spinner >/dev/null 2>&1; then
        mostrar_spinner & SPINNER_PID_LIMPIEZA=$!
    fi

    local ANTES_RAIZ ANTES_HOME DESPUES_RAIZ DESPUES_HOME
    ANTES_RAIZ=$(df --output=avail / 2>/dev/null | tail -n 1)
    ANTES_HOME=$(df --output=avail /home 2>/dev/null | tail -n 1)

    # 1. Logs del journal
    if $DO_JOURNAL; then
        if command -v journalctl >/dev/null 2>&1; then
            "${TMO[@]}" journalctl --vacuum-time="${AUTO_LIMPIEZA_LOG_DIAS}d" >/dev/null 2>&1
            registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: journalctl --vacuum-time=${AUTO_LIMPIEZA_LOG_DIAS}d"
        fi
    fi

    # 2. Caché del gestor (nunca desinstala paquetes en modo auto)
    if $DO_CACHE; then
        case "${Package:-unknown}" in
            apt)
                "${TMO[@]}" apt-get autoclean -y >/dev/null 2>&1
                "${TMO[@]}" apt-get clean >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: caché APT (autoclean + clean)"
                ;;
            dnf)
                "${TMO[@]}" dnf clean all >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: caché DNF"
                ;;
            pacman)
                "${TMO[@]}" pacman -Sc --noconfirm >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: caché PACMAN (-Sc)"
                ;;
            zypper)
                "${TMO[@]}" zypper clean --all >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: caché ZYPPER"
                ;;
            apk)
                "${TMO[@]}" apk cache clean >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: caché APK"
                ;;
            *)
                [ -n "$SPINNER_PID_LIMPIEZA" ] && { kill "$SPINNER_PID_LIMPIEZA" 2>/dev/null; wait "$SPINNER_PID_LIMPIEZA" 2>/dev/null; }
                [ -t 1 ] && printf "\r\e[K"
                echo "❌ Limpieza de caché no soportada para ${Package:-desconocido}"
                registrar_log "$LOG_WARN" "LIMPIEZA[$MODO]: gestor no soportado para caché (${Package:-desconocido})"
                return 1
                ;;
        esac
        [ "${IMMUTABLE:-false}" = true ] && "${TMO[@]}" rpm-ostree cleanup -m >/dev/null 2>&1
    fi

    # 3. Miniaturas (solo caché, nunca archivos del usuario)
    if $DO_THUMBS; then
        find /home/*/.cache/thumbnails /root/.cache/thumbnails -type f -atime +7 -delete 2>/dev/null
        registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: miniaturas con más de 7 días sin uso"
    fi

    # 4. Paquetes huérfanos/dependencias (solo si se selecciona)
    if $DO_ORPHANS; then
        local huerfanos=()
        case "${Package:-unknown}" in
            apt)
                "${TMO[@]}" apt-get autoremove -y >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: apt-get autoremove (sin --purge)"
                ;;
            dnf)
                "${TMO[@]}" dnf autoremove -y >/dev/null 2>&1
                registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: dnf autoremove"
                ;;
            pacman)
                mapfile -t huerfanos < <(pacman -Qtdq 2>/dev/null)
                if [ ${#huerfanos[@]} -gt 0 ]; then
                    "${TMO[@]}" pacman -R "${huerfanos[@]}" --noconfirm >/dev/null 2>&1
                    registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: huérfanos (${#huerfanos[@]}): ${huerfanos[*]}"
                fi
                ;;
        esac
    fi

    # 5. Papelera de usuarios (solo si se selecciona)
    if $DO_TRASH; then
        local n_trash
        n_trash=$(find /home/*/.local/share/Trash/files /home/*/.local/share/Trash/info /root/.local/share/Trash/files /root/.local/share/Trash/info -mindepth 1 2>/dev/null | wc -l)
        if [ "$n_trash" -gt 0 ] && [ -t 0 ]; then
            if [ -n "$SPINNER_PID_LIMPIEZA" ]; then
                kill "$SPINNER_PID_LIMPIEZA" 2>/dev/null; wait "$SPINNER_PID_LIMPIEZA" 2>/dev/null
                SPINNER_PID_LIMPIEZA=""
                printf "\r\e[K"
            fi
            echo "🗑️  Hay ${n_trash} elemento(s) en las papeleras de los usuarios."
            echo "   Contenido a eliminar (primeros 20):"
            find /home/*/.local/share/Trash/files /home/*/.local/share/Trash/info /root/.local/share/Trash/files /root/.local/share/Trash/info -mindepth 1 2>/dev/null | head -n 20 | while IFS= read -r item; do
                echo "     - $item"
            done
            if [ "$n_trash" -gt 20 ]; then
                echo "     ... y $((n_trash - 20)) elemento(s) más."
            fi
            echo ""
            local respuesta="n"
            read -r -p "¿Vaciar TODAS las papeleras? Esto es irreversible (s/N): " respuesta
            case "$respuesta" in
                s|S|si|SI|Si)
                    find /home/*/.local/share/Trash/files /home/*/.local/share/Trash/info -mindepth 1 -delete 2>/dev/null
                    find /root/.local/share/Trash/files /root/.local/share/Trash/info -mindepth 1 -delete 2>/dev/null
                    registrar_log "$LOG_WARN" "LIMPIEZA[$MODO]: papeleras vaciadas (${n_trash} elementos)"
                    ;;
                *) registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: papeleras conservadas" ;;
            esac
        elif [ "$n_trash" -gt 0 ]; then
            registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: ${n_trash} elemento(s) en papeleras; sin TTY no se vacían"
        fi
    fi

    [ -n "$SPINNER_PID_LIMPIEZA" ] && { kill "$SPINNER_PID_LIMPIEZA" 2>/dev/null; wait "$SPINNER_PID_LIMPIEZA" 2>/dev/null; }
    [ -t 1 ] && printf "\r\e[K"

    DESPUES_RAIZ=$(df --output=avail / 2>/dev/null | tail -n 1)
    DESPUES_HOME=$(df --output=avail /home 2>/dev/null | tail -n 1)

    local DIF_RAIZ=0 DIF_HOME=0
    [[ "$ANTES_RAIZ" =~ ^[0-9]+$ && "$DESPUES_RAIZ" =~ ^[0-9]+$ ]] && DIF_RAIZ=$(( (DESPUES_RAIZ - ANTES_RAIZ) / 1024 ))
    if [[ "$ANTES_HOME" =~ ^[0-9]+$ && "$DESPUES_HOME" =~ ^[0-9]+$ ]]; then
        DIF_HOME=$(( (DESPUES_HOME - ANTES_HOME) / 1024 ))
    fi
    SUPER_LIMPIEZA_LIBERADO=$(( DIF_RAIZ + DIF_HOME ))

    registrar_log "$LOG_INFO" "LIMPIEZA[$MODO]: espacio liberado aprox. ${SUPER_LIMPIEZA_LIBERADO} MB"
    if [ "$SUPER_LIMPIEZA_LIBERADO" -gt 0 ]; then
        echo "✨ Se han liberado aprox. ${SUPER_LIMPIEZA_LIBERADO} MB."
    else
        echo "Limpieza completada (el sistema ya estaba optimizado)."
    fi
    return 0
}

# ==============================================================================
#  AUDITORÍA DE SEGURIDAD UNIFICADA
#  Rellena: SEC_ALERTAS, SEC_CHECKS, SEC_PASSED, SCORE_SEGURIDAD, RES_SEGURIDAD
# ==============================================================================
stk_auditoria() {
    stk_detectar_gestor
    local sec_checks=0 sec_passed=0
    SEC_ALERTAS=()

    local alerta
    stk_add_alerta() {
        alerta="$1"
        SEC_ALERTAS+=("$alerta")
        registrar_log "$LOG_WARN" "SEG-ALERTA: $alerta"
    }

    ((sec_checks++))
    if [ "$(awk -F: '$3 == 0 {print $1}' /etc/passwd 2>/dev/null | wc -l)" -gt 1 ]; then
        stk_add_alerta "Múltiples usuarios con UID 0 detectados"
    else
        ((sec_passed++))
    fi

    ((sec_checks++))
    if [ -n "$(awk -F: '($2 == "" || $2 == "!!") {print $1}' /etc/shadow 2>/dev/null)" ]; then
        stk_add_alerta "Cuentas inactivas o sin contraseña configurada"
    else
        ((sec_passed++))
    fi

    ((sec_checks++))
    local firewall_ok=false
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "active"; then
        firewall_ok=true
    elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state 2>/dev/null | grep -qi "running"; then
        firewall_ok=true
    elif command -v nft >/dev/null 2>&1 && nft list ruleset 2>/dev/null | grep -q "table"; then
        firewall_ok=true
    elif command -v iptables >/dev/null 2>&1 && iptables -S 2>/dev/null | grep -qv '^-P .* ACCEPT'; then
        firewall_ok=true
    fi
    if [ "$firewall_ok" = true ]; then ((sec_passed++)); else stk_add_alerta "Firewall inactivo o sin reglas configuradas"; fi

    ((sec_checks++))
    if command -v ss >/dev/null 2>&1; then
        if ss -tulpn 2>/dev/null | grep LISTEN | grep -E "0\.0\.0\.0:22|:::22|\*:22" >/dev/null 2>&1; then
            stk_add_alerta "Puerto SSH (22) expuesto públicamente"
        else
            ((sec_passed++))
        fi
    else
        ((sec_passed++))
    fi

    ((sec_checks++))
    if command -v getenforce >/dev/null 2>&1 && [ "$(getenforce 2>/dev/null)" = "Enforcing" ]; then
        ((sec_passed++))
    elif command -v aa-status >/dev/null 2>&1 && aa-status --enabled 2>/dev/null; then
        ((sec_passed++))
    else
        stk_add_alerta "Sin módulo MAC activo (AppArmor/SELinux)"
    fi

    if [ "${Package:-unknown}" = "apt" ]; then
        ((sec_checks++))
        if dpkg -s unattended-upgrades >/dev/null 2>&1 \
           && grep -Rqs 'Unattended-Upgrade[[:space:]]*"1"' /etc/apt/apt.conf.d/ 2>/dev/null; then
            ((sec_passed++))
        else
            stk_add_alerta "Actualizaciones de seguridad automáticas (unattended-upgrades) no activas"
        fi
    fi

    local ssh_activo=false
    if systemctl is-active --quiet ssh 2>/dev/null || systemctl is-active --quiet sshd 2>/dev/null; then
        ssh_activo=true
    fi
    if [ "$ssh_activo" = true ]; then
        ((sec_checks++))
        if systemctl is-active --quiet fail2ban 2>/dev/null || pgrep -x fail2ban-server >/dev/null 2>&1; then
            ((sec_passed++))
        else
            stk_add_alerta "SSH activo sin fail2ban"
        fi

        if [ -f /etc/ssh/sshd_config ]; then
            ((sec_checks++))
            local ssh_root_login="" ssh_pass_auth=""
            if command -v sshd >/dev/null 2>&1 && sshd -T >/dev/null 2>&1; then
                ssh_root_login=$(sshd -T 2>/dev/null | awk '$1 == "permitrootlogin" {print $2}')
                ssh_pass_auth=$(sshd -T 2>/dev/null | awk '$1 == "passwordauthentication" {print $2}')
            else
                ssh_root_login=$(grep -Ei '^[[:space:]]*PermitRootLogin[[:space:]]+' /etc/ssh/sshd_config 2>/dev/null | awk '{print tolower($2)}' | tail -n1)
                ssh_pass_auth=$(grep -Ei '^[[:space:]]*PasswordAuthentication[[:space:]]+' /etc/ssh/sshd_config 2>/dev/null | awk '{print tolower($2)}' | tail -n1)
            fi
            if [ "$ssh_root_login" = "yes" ] || [ "$ssh_pass_auth" = "yes" ]; then
                stk_add_alerta "SSH poco endurecido (PermitRootLogin/PasswordAuthentication en 'yes')"
            else
                ((sec_passed++))
            fi
        fi
    fi

    ((sec_checks++))
    if grep -rEsq '^[[:space:]]*[^#[:space:]].*NOPASSWD' /etc/sudoers /etc/sudoers.d 2>/dev/null; then
        stk_add_alerta "Reglas NOPASSWD en sudoers"
    else
        ((sec_passed++))
    fi

    ((sec_checks++))
    local ww
    ww=$(find /etc /usr/local /var/www -xdev -type f -perm -0002 2>/dev/null | head -n 3 | tr '\n' ' ')
    if [ -n "$ww" ]; then
        stk_add_alerta "Archivos world-writable en rutas críticas: $ww"
    else
        ((sec_passed++))
    fi

    ((sec_checks++))
    if command -v ss >/dev/null 2>&1 \
       && ss -tulpn 2>/dev/null | awk 'NR > 1 {print $5}' \
          | grep -qE '^(0\.0\.0\.0|\[::\]|\*):(21|23|3306|5432|6379|27017|11211)$'; then
        stk_add_alerta "Puertos sensibles expuestos (21/23/3306/5432/6379/27017/11211)"
    else
        ((sec_passed++))
    fi

    SEC_CHECKS=$sec_checks
    SEC_PASSED=$sec_passed
    [ "$sec_checks" -gt 0 ] && SCORE_SEGURIDAD=$(( (sec_passed * 100) / sec_checks )) || SCORE_SEGURIDAD=0
    RES_SEGURIDAD="Puntuación: ${SCORE_SEGURIDAD}% (${sec_passed}/${sec_checks} pruebas). Alertas: ${#SEC_ALERTAS[@]}."
    registrar_log "$LOG_INFO" "SEGURIDAD: $RES_SEGURIDAD"
}

# ==============================================================================
#  SERVICIOS Y REINICIO UNIFICADOS
#  Rellena: SVC_FAILED_ARR, RES_SERVICIOS, REBOOT_REQUIRED, REBOOT_PKGS,
#           KERNEL_PENDIENTE, NEEDRESTART
# ==============================================================================
stk_servicios() {
    SVC_FAILED_ARR=()
    NEEDRESTART=""
    if command -v systemctl >/dev/null 2>&1; then
        local svcs_failed
        svcs_failed=$(systemctl list-units --state=failed --no-legend --plain 2>/dev/null | awk '{print $1}')
        if [ -n "$svcs_failed" ]; then
            mapfile -t SVC_FAILED_ARR < <(printf '%s\n' "$svcs_failed")
            RES_SERVICIOS="⚠️ Detectados ${#SVC_FAILED_ARR[@]} servicio(s) fallido(s): $(printf '%s ' "${SVC_FAILED_ARR[@]}")"
            registrar_log "$LOG_WARN" "SERVICIOS: $RES_SERVICIOS"
        else
            RES_SERVICIOS="✔ Todos los servicios operan correctamente (0 fallidos)."
        fi
    else
        RES_SERVICIOS="N/D (systemd no disponible)."
    fi

    REBOOT_REQUIRED=false
    REBOOT_PKGS=""
    if [ -f /var/run/reboot-required ] || [ -f /run/reboot-required ]; then
        REBOOT_REQUIRED=true
        local f="/var/run/reboot-required.pkgs"
        [ -f "$f" ] || f="/run/reboot-required.pkgs"
        [ -f "$f" ] && REBOOT_PKGS=$(sort -u "$f" 2>/dev/null | tr '\n' ' ')
        registrar_log "$LOG_WARN" "REINICIO RECOMENDADO${REBOOT_PKGS:+: $REBOOT_PKGS}"
    fi

    KERNEL_PENDIENTE=false
    local run_kernel latest_kernel
    run_kernel=$(uname -r 2>/dev/null)
    latest_kernel=$(ls -1 /boot/vmlinuz-* 2>/dev/null | sed 's#.*/vmlinuz-##' | grep -E '[0-9]' | sort -V | tail -n1)
    if [ -n "$latest_kernel" ] && [ "$latest_kernel" != "$run_kernel" ]; then
        KERNEL_PENDIENTE=true
        registrar_log "$LOG_WARN" "KERNEL: nuevo kernel instalado ($latest_kernel); se aplicará al reiniciar"
    fi

    if command -v needrestart >/dev/null 2>&1; then
        NEEDRESTART=$(needrestart -b 2>/dev/null | awk -F': ' '/NEEDRESTART-SVC/ {print $2}' | tr '\n' ' ')
        [ -n "$NEEDRESTART" ] && registrar_log "$LOG_WARN" "NEEDRESTART: $NEEDRESTART"
    fi
}
