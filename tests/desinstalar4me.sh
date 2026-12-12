#!/bin/bash
# ==============================================================================
# tests/desinstalar4me.sh - desinstalador de dependencias para probar el
# autoinstalador de stk.sh (fzf y el resto de herramientas).
#
# NO forma parte de STK: es una herramienta de prueba que MODIFICA el sistema.
# Elimina paquetes instalados con el gestor nativo (sin autoremove) para poder
# volver a lanzar el flujo de instalación automática de stk.sh.
#
# Seguridad:
#   - Por defecto solo SIMULA: no se borra nada sin --aplicar.
#   - Comprueba dependencias inversas: si otro paquete instalado exige el
#     paquete objetivo, lo marca como PROTEGIDO (salvo con --forzar).
#   - Nunca usa autoremove: no arrastra dependencias ajenas al objetivo.
#   - Solo elimina los enlaces /usr/local/bin/js y /usr/bin/js si apuntan a
#     un motor JS conocido (los que crea crear_enlace_js en stk.sh).
#
# Uso:
#   ./tests/desinstalar4me.sh                 # simulacion de "todo"
#   ./tests/desinstalar4me.sh --estado        # estado de las dependencias
#   sudo ./tests/desinstalar4me.sh -a -f      # desinstala solo fzf
#   sudo ./tests/desinstalar4me.sh -a -r      # desinstala todo menos fzf
#   sudo ./tests/desinstalar4me.sh -a -t      # desinstala todo lo desinstalable
#   sudo ./tests/desinstalar4me.sh -a -p rsync -p jq
#
# Flujo tipico de prueba del autoinstalador:
#   1) sudo ./tests/desinstalar4me.sh -a -t
#   2) sudo ./stk.sh                (responder "s" a la instalacion automatica)
#   3) ./tests/desinstalar4me.sh --estado
# ==============================================================================

VER="1.0"
LOG_FILE="/var/log/stk_desinstalador_pruebas.log"

RESET=$'\033[0m'
ROJO=$'\033[0;31m'
VERDE=$'\033[0;32m'
AMARILLO=$'\033[0;33m'
AZUL=$'\033[0;34m'
CIAN=$'\033[0;36m'
BLANCO=$'\033[1;37m'
GRIS=$'\033[0;90m'

pintar() { printf '%b%s%b\n' "$1" "$2" "$RESET"; }
info()   { pintar "$CIAN" "[INFO] $*"; }
ok()     { pintar "$VERDE" "[OK]   $*"; }
aviso()  { pintar "$AMARILLO" "[WARN] $*"; }
error()  { pintar "$ROJO" "[ERROR] $*"; }

ayuda() {
    cat <<'EOF'
Desinstalador de dependencias de STK (herramienta de pruebas).

Uso: tests/desinstalar4me.sh [opciones]

Modo de trabajo (que se quiere quitar):
  -f, --fzf           Solo fzf.
  -r, --resto         Todas las dependencias menos fzf.
  -t, --todo          Todas las dependencias (por defecto).
  -p, --paquete NOM   Herramienta o paquete concreto (repetible).
                      Al usar -p se ignora -f/-r/-t.

Acciones:
  -n, --simular       Solo muestra el plan (por defecto, no borra nada).
  -a, --aplicar       Ejecuta la desinstalacion (requiere root).
  -e, --estado        Muestra el estado de las dependencias y sale.
      --forzar        Desinstala aunque otro paquete dependa del objetivo.
                      Puede romper el sistema: usalo solo en una VM.
      --conservar-enlaces
                      No revisa ni limpia los enlaces /usr/local/bin/js y
                      /usr/bin/js aunque se desinstale un motor JS.
  -y, --si            No pide confirmacion (pensado para pruebas repetidas).
  -h, --ayuda         Muestra esta ayuda.

Sin --estado, sin --aplicar no se modifica nada.
EOF
}

# --- MIRROR DE stk.sh -------------------------------------------------------
# Mantener sincronizado con la lista y los mapeos de stk.sh.
dependencies=(fzf xsltproc host tput free curl wget tar hostname js jq rsync crontab)

get_package_name() {
    local tool="$1"

    case "$tool" in
        "fzf")
            echo "$tool"
            ;;
        "xsltproc")
            case "$Package" in
                apt)    echo "xsltproc" ;;
                pacman) echo "libxslt" ;;
                dnf)    echo "libxslt" ;;
                zypper) echo "libxslt-tools" ;;
                *)      echo "$tool" ;;
            esac
            ;;
        "crontab")
            case "$Package" in
                apt) echo "cron" ;;
                *)   echo "cronie" ;;
            esac
            ;;
        "host")
            case "$Package" in
                apt)    echo "bind9-dnsutils" ;;
                pacman) echo "bind" ;;
                *)      echo "bind-utils" ;;
            esac
            ;;
        "tput")
            case "$Package" in
                apt)    echo "ncurses-bin" ;;
                zypper) echo "ncurses-utils" ;;
                *)      echo "ncurses" ;;
            esac
            ;;
        "free")
            case "$Package" in
                apt)    echo "procps" ;;
                pacman) echo "procps-ng" ;;
                dnf)    echo "procps-ng" ;;
                zypper) echo "procps" ;;
                *)      echo "$tool" ;;
            esac
            ;;
        "hostname")
            if [[ "$Package" == "pacman" ]]; then
                echo "inetutils"
            else
                echo "hostname"
            fi
            ;;
        "js")
            case "$Package" in
                pacman) echo "js128" ;;
                apt)    echo "nodejs" ;;
                dnf)    echo "nodejs" ;;
                *)      echo "nodejs" ;;
            esac
            ;;
        *)
            echo "$tool"
            ;;
    esac
}

# --- DETECCION DEL ENTORNO --------------------------------------------------
detectar_entorno() {
    Package=""

    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        OS_ID="${ID:-unknown}"
        OS_LIKE="${ID_LIKE:-unknown}"
        OS_NOMBRE="${PRETTY_NAME:-${NAME:-$OS_ID}}"
    else
        OS_ID="unknown"
        OS_LIKE="unknown"
        OS_NOMBRE="desconocido"
    fi

    case "$OS_ID" in
        debian|ubuntu|linuxmint|pop|kali|raspbian) Package="apt" ;;
        fedora|rhel|centos|rocky|almalinux)        Package="dnf" ;;
        arch|manjaro|endeavouros|garuda)           Package="pacman" ;;
        opensuse*|suse)                            Package="zypper" ;;
        *)
            if [[ "$OS_LIKE" == *"debian"* ]]; then Package="apt"
            elif [[ "$OS_LIKE" == *"fedora"* ]] || [[ "$OS_LIKE" == *"rhel"* ]]; then Package="dnf"
            elif [[ "$OS_LIKE" == *"arch"* ]]; then Package="pacman"
            elif [[ "$OS_LIKE" == *"suse"* ]]; then Package="zypper"
            elif command -v apt &>/dev/null;    then Package="apt"
            elif command -v dnf &>/dev/null;    then Package="dnf"
            elif command -v pacman &>/dev/null; then Package="pacman"
            elif command -v zypper &>/dev/null; then Package="zypper"
            else Package="unknown"; fi
            ;;
    esac

    IMMUTABLE=false
    REINICIO_REQUERIDO=false
    if [ -f /run/ostree-booted ] && command -v rpm-ostree &>/dev/null; then
        IMMUTABLE=true
        [ "$Package" = "unknown" ] && Package="dnf"
    fi

    OSTREE_APPLY_LIVE=false
    if [ "$IMMUTABLE" = true ] && rpm-ostree uninstall --help 2>/dev/null | grep -q -- '--apply-live'; then
        OSTREE_APPLY_LIVE=true
    fi
}

registrar_log() {
    local nivel="$1"
    shift
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
    # El grupo silencia el fallo de apertura del archivo (p. ej. sin root).
    { printf '[%s] [%s] %s\n' "$(date '+%F %T')" "$nivel" "$*" >> "$LOG_FILE"; } 2>/dev/null \
        || return 0
    chmod 640 "$LOG_FILE" 2>/dev/null
    return 0
}

# --- ESTADO DE PAQUETES Y HERRAMIENTAS --------------------------------------
paquete_instalado() {
    local pkg="$1"

    case "$Package" in
        pacman)      LC_ALL=C pacman -Qq "$pkg" &>/dev/null ;;
        apt)         LC_ALL=C dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null \
                         | grep -q 'install ok installed' ;;
        dnf|zypper)  LC_ALL=C rpm -q "$pkg" &>/dev/null ;;
        *)           return 1 ;;
    esac
}

herramienta_en_path() {
    local tool="$1" exe

    MOTOR_JS=""
    if [[ "$tool" == "js" ]]; then
        for exe in js js128 js115 qjs gjs node nodejs; do
            if command -v "$exe" &>/dev/null; then
                MOTOR_JS="$exe"
                return 0
            fi
        done
        return 1
    fi

    command -v "$tool" &>/dev/null
}

# Devuelve el paquete real a gestionar para una herramienta.
# Prioridad: paquete mapeado si esta instalado; si no, paquete propietario
# del binario real (cubre casos como curl-minimal en Fedora).
paquete_real_de_herramienta() {
    local tool="$1" pkg="$2" ruta real
    if paquete_instalado "$pkg"; then
        printf '%s' "$pkg"
        return 0
    fi

    ruta=""
    if [ "$tool" = "js" ]; then
        ruta=$(command -v "${MOTOR_JS:-}" 2>/dev/null || true)
        if [ -z "$ruta" ]; then
            local exe
            for exe in js js128 js115 qjs gjs node nodejs; do
                ruta=$(command -v "$exe" 2>/dev/null || true)
                [ -n "$ruta" ] && break
            done
        fi
    else
        ruta=$(command -v "$tool" 2>/dev/null || true)
    fi

    if [ -n "$ruta" ]; then
        case "$Package" in
            dnf|zypper)
                real=$(LC_ALL=C rpm -qf --qf '%{NAME}\n' "$ruta" 2>/dev/null | head -n1)
                ;;
            apt)
                real=$(LC_ALL=C dpkg-query -S "$ruta" 2>/dev/null | head -n1 | sed 's/:.*$//')
                ;;
            pacman)
                real=$(LC_ALL=C pacman -Qoq "$ruta" 2>/dev/null | head -n1)
                ;;
            *)
                real=""
                ;;
        esac
        case "$real" in
            ''|'no package'* ) real="" ;;
        esac
        if [ -n "$real" ]; then
            printf '%s' "$real"
            return 0
        fi
    fi

    printf '%s' "$pkg"
}

# Dependencias inversas instaladas de un paquete. Devuelve una por linea.
dependencias_inversas() {
    local pkg="$1" cap

    case "$Package" in
        pacman)
            LC_ALL=C pacman -Qi "$pkg" 2>/dev/null \
                | awk -F': *' '/^Required By/{print $2}' \
                | tr ' ' '\n' \
                | grep -v -x -e '' -e 'None' -e "$pkg"
            ;;
        apt)
            LC_ALL=C apt-cache rdepends --installed --no-recommends --no-suggests --no-enhances "$pkg" 2>/dev/null \
                | sed 's/^[[:space:]]*//; s/^|//' \
                | grep -v -x -e '' -e 'Reverse Depends:' -e "$pkg" \
                | awk '{print $1}' \
                | sort -u
            ;;
        dnf|zypper)
            {
                LC_ALL=C rpm -q --whatrequires "$pkg" --qf '%{NAME}\n' 2>/dev/null
                # RPM permite requisitos por capacidad (sonames, etc.):
                # se consultan tambien las que provee el paquete.
                while IFS= read -r cap; do
                    [ -n "$cap" ] || continue
                    LC_ALL=C rpm -q --whatrequires "$cap" --qf '%{NAME}\n' 2>/dev/null
                done < <(LC_ALL=C rpm -q --provides "$pkg" 2>/dev/null | awk '{print $1}' | head -20)
                # rpm escribe un mensaje ("no package requires <cap>",
                # traducido segun el locale) cuando una capacidad no tiene
                # dependientes. Los nombres de paquete nunca llevan espacios,
                # asi que cualquier linea con espacios es un mensaje y no una
                # dependencia inversa.
            } | grep -v '[[:space:]]' \
              | grep -v -x -e '' -e "$pkg" \
              | sort -u
            ;;
    esac
}

# --- CONSTRUCCION DEL PLAN --------------------------------------------------
agregar_paquete() {
    local p="$1" existente
    for existente in "${PAQUETES_OBJETIVO[@]}"; do
        [[ "$existente" == "$p" ]] && return
    done
    PAQUETES_OBJETIVO+=("$p")
}

construir_plan() {
    local t p entrada

    HERRAMIENTAS_OBJETIVO=()
    PAQUETES_OBJETIVO=()

    case "$MODO" in
        fzf)
            HERRAMIENTAS_OBJETIVO=(fzf)
            ;;
        resto)
            for t in "${dependencies[@]}"; do
                [[ "$t" == "fzf" ]] || HERRAMIENTAS_OBJETIVO+=("$t")
            done
            ;;
        todo)
            HERRAMIENTAS_OBJETIVO=("${dependencies[@]}")
            ;;
        personalizado)
            for entrada in "${ENTRADAS_PERSONALIZADAS[@]}"; do
                for t in "${dependencies[@]}"; do
                    if [[ "$entrada" == "$t" ]]; then
                        HERRAMIENTAS_OBJETIVO+=("$t")
                        entrada=""
                        break
                    fi
                done
                [ -n "$entrada" ] && PAQUETES_OBJETIVO+=("$entrada")
            done
            ;;
    esac

    for t in "${HERRAMIENTAS_OBJETIVO[@]}"; do
        agregar_paquete "$(paquete_real_de_herramienta "$t" "$(get_package_name "$t")")"
    done

    # Deduplicar los paquetes pasados a mano contra los ya resueltos.
    local directos=("${PAQUETES_OBJETIVO[@]}")
    PAQUETES_OBJETIVO=()
    for p in "${directos[@]}"; do
        agregar_paquete "$p"
    done
}

clasificar_plan() {
    A_BORRAR=()
    PROTEGIDOS=()
    AUSENTES=()
    local pkg dep motivo

    for pkg in "${PAQUETES_OBJETIVO[@]}"; do
        if ! paquete_instalado "$pkg"; then
            AUSENTES+=("$pkg")
            continue
        fi

        if [ "$FORZAR" = true ]; then
            A_BORRAR+=("$pkg")
            continue
        fi

        motivo=""
        while IFS= read -r dep; do
            [ -z "$dep" ] && continue
            [[ " ${PAQUETES_OBJETIVO[*]} " == *" $dep "* ]] && continue
            motivo="${motivo:+$motivo, }$dep"
        done <<< "$(dependencias_inversas "$pkg")"

        if [ -n "$motivo" ]; then
            PROTEGIDOS+=("$pkg|$motivo")
        else
            A_BORRAR+=("$pkg")
        fi
    done
}

objetivo_js() {
    local p
    for p in "${PAQUETES_OBJETIVO[@]}"; do
        case "$p" in
            js128|js115|nodejs|node) return 0 ;;
        esac
    done
    return 1
}

# --- PRESENTACION -----------------------------------------------------------
mostrar_plan() {
    local etiqueta
    if [ "$SIMULAR" = true ]; then
        etiqueta="SIMULACION"
    else
        etiqueta="APLICAR"
    fi

    pintar "$AZUL" "=================================================================="
    pintar "$BLANCO" " Desinstalador de dependencias de STK (pruebas) v$VER"
    pintar "$AZUL" "=================================================================="
    printf ' %bSistema:%b %s\n' "$CIAN" "$RESET" "$OS_NOMBRE"
    printf ' %bGestor:%b  %s (inmutable: %s)\n' "$CIAN" "$RESET" "$Package" "$IMMUTABLE"
    printf ' %bModo:%b    %s / %s\n\n' "$CIAN" "$RESET" "$MODO" "$etiqueta"

    printf ' %b%-18s %-14s %s%b\n' "$BLANCO" "PAQUETE" "ESTADO" "ACCION" "$RESET"
    pintar "$GRIS" " ------------------------------------------------------------------"

    local pkg protegido
    for pkg in "${PAQUETES_OBJETIVO[@]}"; do
        protegido=false
        for entrada in "${PROTEGIDOS[@]}"; do
            [[ "$entrada" == "$pkg|"* ]] && protegido=true
        done

        if paquete_instalado "$pkg"; then
            if [ "$protegido" = true ]; then
                printf ' %b%-18s %-14s %s%b\n' "$AMARILLO" "$pkg" "instalado" "PROTEGIDO" "$RESET"
            else
                printf ' %b%-18s %-14s %s%b\n' "$VERDE" "$pkg" "instalado" "DESINSTALAR" "$RESET"
            fi
        else
            printf ' %b%-18s %-14s %s%b\n' "$GRIS" "$pkg" "ausente" "nada que hacer" "$RESET"
        fi
    done

    if objetivo_js && [ "$CONSERVAR_ENLACES" = false ]; then
        printf '\n %bEnlaces JS:%b se revisaran /usr/local/bin/js y /usr/bin/js\n' "$CIAN" "$RESET"
    fi

    if [ ${#PROTEGIDOS[@]} -gt 0 ]; then
        echo ""
        aviso "Paquetes protegidos por dependencias inversas:"
        for entrada in "${PROTEGIDOS[@]}"; do
            printf '        - %s (requerido por: %s)\n' "${entrada%%|*}" "${entrada#*|}"
        done
        aviso "Usa --forzar solo en una maquina de pruebas desechable."
    fi

    if [ ${#AUSENTES[@]} -gt 0 ]; then
        aviso "Ya no estan instalados: ${AUSENTES[*]}"
    fi

    echo ""
    pintar "$BLANCO" " Plan: ${#A_BORRAR[@]} paquete(s) a desinstalar, ${#PROTEGIDOS[@]} protegido(s), ${#AUSENTES[@]} ausente(s)."
    echo ""
}

mostrar_estado() {
    local t p presente estado_pkg marca detalle

    pintar "$AZUL" "=================================================================="
    pintar "$BLANCO" " Estado de dependencias de STK (v$VER)"
    pintar "$AZUL" "=================================================================="
    printf ' %bSistema:%b %s\n' "$CIAN" "$RESET" "$OS_NOMBRE"
    printf ' %bGestor:%b  %s\n\n' "$CIAN" "$RESET" "$Package"

    printf ' %b%-12s %-24s %-19s %-18s%b\n' "$BLANCO" "HERRAMIENTA" "PAQUETE" "COMANDO" "PAQUETE" "$RESET"
    pintar "$GRIS" " ---------------------------------------------------------------------------"

    for t in "${dependencies[@]}"; do
        p=$(get_package_name "$t")

        detalle=""
        if herramienta_en_path "$t"; then
            [[ "$t" == "js" && -n "$MOTOR_JS" ]] && detalle=" ($MOTOR_JS)"
            presente="${VERDE}si${detalle}${RESET}"
            marca="OK"
        else
            presente="${ROJO}no${RESET}"
            marca="FALTA"
        fi

        p_real=$(paquete_real_de_herramienta "$t" "$p")
        p_mostrar="$p"
        [ "$p_real" != "$p" ] && p_mostrar="$p_real ($p)"

        if [ "$Package" = "unknown" ]; then
            estado_pkg="${GRIS}?${RESET}"
        elif paquete_instalado "$p_real"; then
            estado_pkg="${VERDE}instalado${RESET}"
        else
            estado_pkg="${GRIS}ausente${RESET}"
        fi

        printf ' %-12s %-24s %-19b %-18b [%s]\n' "$t" "$p_mostrar" "$presente" "$estado_pkg" "$marca"
    done

    echo ""
    info "Si falta 'fzf' el menu de stk.sh no arrancara: es la senal de prueba."
}

# --- DESINSTALACION ---------------------------------------------------------
desinstalar_paquete() {
    local pkg="$1"

    if [ "$IMMUTABLE" = true ]; then
        local rc
        if [ "$OSTREE_APPLY_LIVE" = true ]; then
            rpm-ostree uninstall --apply-live "$pkg"
            rc=$?
        else
            rpm-ostree uninstall "$pkg"
            rc=$?
            [ "$rc" -eq 0 ] && REINICIO_REQUERIDO=true
        fi
        return "$rc"
    fi

    case "$Package" in
        pacman) LC_ALL=C pacman -R --noconfirm "$pkg" ;;
        apt)    DEBIAN_FRONTEND=noninteractive apt-get remove -y "$pkg" ;;
        dnf)    dnf remove -y "$pkg" ;;
        zypper) zypper --non-interactive remove "$pkg" ;;
        *)      return 127 ;;
    esac
}

limpiar_enlaces_js() {
    local f destino base motor
    local motores=(js128 js115 qjs gjs node nodejs)

    for f in /usr/local/bin/js /usr/bin/js; do
        [ -L "$f" ] || continue
        destino=$(readlink "$f" 2>/dev/null) || continue
        base="${destino##*/}"

        for motor in "${motores[@]}"; do
            [[ "$base" == "$motor" ]] || continue

            # Si el destino sigue existiendo, el motor no se ha eliminado:
            # se conserva el enlace para no tocar configuraciones ajenas.
            if [ -e "$f" ]; then
                if [ "$SIMULAR" = true ]; then
                    info "[simulado] se conservaria $f -> $destino (motor disponible)"
                else
                    aviso "Se conserva $f -> $destino (el motor sigue disponible)"
                fi
            elif [ "$SIMULAR" = true ]; then
                info "[simulado] rm $f -> $destino (enlace roto)"
            else
                rm -f -- "$f" && ok "Enlace roto eliminado: $f -> $destino"
            fi
            break
        done
    done
}

aplicar_plan() {
    if [ "$EUID" -ne 0 ]; then
        error "Para desinstalar se necesita root. Prueba con: sudo $0 $ORIG_ARGS"
        exit 1
    fi

    if [ ${#A_BORRAR[@]} -eq 0 ]; then
        aviso "No hay paquetes desinstalables en el plan."
        exit 0
    fi

    if [ "$FORZAR" = true ]; then
        pintar "$ROJO" "MODO FORZADO: se ignoran las dependencias inversas."
        pintar "$ROJO" "En apt/dnf/zypper el gestor puede arrastrar paquetes dependientes."
    fi

    if [ "$SI" = false ]; then
        echo "Se van a desinstalar: ${A_BORRAR[*]}"
        if [ "$FORZAR" = true ]; then
            printf 'Escribe %bFORZAR%b para continuar (cualquier otra cosa cancela): ' "$AMARILLO" "$RESET"
            read -r respuesta
            if [[ "$respuesta" != "FORZAR" ]]; then
                aviso "Cancelado. No se ha modificado nada."
                exit 0
            fi
        else
            printf 'Escribe %bSI%b para continuar (cualquier otra cosa cancela): ' "$AMARILLO" "$RESET"
            read -r respuesta
            if [[ "$respuesta" != "SI" && "$respuesta" != "si" ]]; then
                aviso "Cancelado. No se ha modificado nada."
                exit 0
            fi
        fi
    fi

    registrar_log "INFO" "Inicio desinstalacion (modo=$MODO, gestor=$Package): ${A_BORRAR[*]}"

    local pkg rc fallos=0
    for pkg in "${A_BORRAR[@]}"; do
        echo ""
        pintar "$AZUL" "==> Desinstalando $pkg ($Package)"
        desinstalar_paquete "$pkg"
        rc=$?
        if [ "$rc" -eq 0 ]; then
            ok "Desinstalado: $pkg"
            registrar_log "INFO" "Desinstalado: $pkg"
        else
            error "Fallo al desinstalar $pkg (rc=$rc)"
            registrar_log "ERR" "Fallo al desinstalar $pkg (rc=$rc)"
            fallos=$((fallos + 1))
        fi
    done

    if objetivo_js && [ "$CONSERVAR_ENLACES" = false ]; then
        echo ""
        pintar "$AZUL" "==> Revisando enlaces de compatibilidad de js"
        limpiar_enlaces_js
    fi

    echo ""
    if [ "$fallos" -eq 0 ]; then
        ok "Desinstalacion completada. Lanza 'sudo ./stk.sh' y responde 's' para probar el autoinstalador."
    else
        aviso "Terminado con $fallos fallo(s). Revisa la salida anterior."
    fi

    if [ "$IMMUTABLE" = true ]; then
        aviso "Sistema inmutable: si no se aplico en vivo, reinicia antes de probar stk.sh."
    fi

    registrar_log "INFO" "Fin desinstalacion (fallos=$fallos)"
}

# --- ARGUMENTOS -------------------------------------------------------------
MODO="todo"
SIMULAR=true
FORZAR=false
SI=false
CONSERVAR_ENLACES=false
MOSTRAR_ESTADO=false
ENTRADAS_PERSONALIZADAS=()
ORIG_ARGS="$*"

while [ $# -gt 0 ]; do
    case "$1" in
        -a|--aplicar)           SIMULAR=false ;;
        -n|--simular)           SIMULAR=true ;;
        -f|--fzf)               MODO="fzf" ;;
        -r|--resto)             MODO="resto" ;;
        -t|--todo)              MODO="todo" ;;
        -p|--paquete)
            if [ -z "${2:-}" ] || [[ "$2" == -* ]]; then
                error "Falta el nombre tras $1"
                exit 2
            fi
            MODO="personalizado"
            ENTRADAS_PERSONALIZADAS+=("$2")
            shift
            ;;
        -e|--estado)            MOSTRAR_ESTADO=true ;;
        --forzar)               FORZAR=true ;;
        --conservar-enlaces)    CONSERVAR_ENLACES=true ;;
        -y|--si)                SI=true ;;
        -h|--ayuda)             ayuda; exit 0 ;;
        *)
            error "Opcion desconocida: $1"
            ayuda
            exit 2
            ;;
    esac
    shift
done

detectar_entorno

if [ "$MOSTRAR_ESTADO" = true ]; then
    mostrar_estado
    exit 0
fi

if [ "$Package" = "unknown" ]; then
    error "No se ha podido detectar un gestor de paquetes compatible."
    exit 2
fi

construir_plan

if [ ${#PAQUETES_OBJETIVO[@]} -eq 0 ]; then
    error "No hay paquetes objetivo. Revisa las opciones con --ayuda."
    exit 2
fi

clasificar_plan
mostrar_plan

if [ "$SIMULAR" = true ]; then
    info "Simulacion: no se ha modificado nada. Anade --aplicar para ejecutar."
    exit 0
fi

aplicar_plan
