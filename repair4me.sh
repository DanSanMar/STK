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
                '60|Comprobar cola de dpkg (dpkg --audit)|dpkg --audit|Busca paquetes a medio instalar/configurar; si no hay salida, la cola está limpia.' \
                '300|Verificar integridad de archivos (dpkg -V)|dpkg -V|Compara los archivos instalados con lo que esperaba el paquete; avisa de cambios o ficheros ausentes.' \
                '900|Configurar paquetes pendientes (dpkg --configure -a)|dpkg --configure -a|Termina la configuración de paquetes que quedaron a medias tras una instalación interrumpida.' \
                '900|Reparar dependencias rotas (apt-get -f install)|apt-get -f install -y|Intenta instalar o completar dependencias que faltan para que el sistema quede coherente.'
            ;;
        dnf)
            printf '%s\n' \
                '300|Verificar paquetes y dependencias (dnf check)|dnf check|Comprueba que las dependencias instaladas encajen entre sí; sin salida suele significar que todo está bien.' \
                '600|Verificar archivos de paquetes (rpm -Va)|rpm -Va --quiet|Compara archivos con la base RPM; puede avisar de cambios locales, permisos o fechas.' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb|Reconstruye la base de datos de RPM si está dañada o inconsistente. Puede tardar.'
            ;;
        rpm)
            printf '%s\n' \
                '300|Verificar archivos de paquetes (rpm -Va)|rpm -Va --quiet|Compara archivos con la base RPM; puede avisar de cambios locales, permisos o fechas.' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb|Reconstruye la base de datos de RPM si está dañada o inconsistente. Puede tardar.'
            ;;
        pacman)
            printf '%s\n' \
                '600|Verificar integridad (pacman -Qkk)|pacman -Qkk|Comprueba los archivos de los paquetes instalados frente a la base de pacman; puede haber avisos benignos.'
            ;;
        zypper)
            printf '%s\n' \
                '600|Verificar dependencias (zypper verify)|zypper --non-interactive verify|Comprueba dependencias y problemas del resolvedor sin instalar nada.' \
                '600|Verificar archivos de paquetes (rpm -Va)|rpm -Va --quiet|Compara archivos con la base RPM; puede avisar de cambios locales, permisos o fechas.' \
                '900|Reconstruir base de datos RPM (rpm --rebuilddb)|rpm --rebuilddb|Reconstruye la base de datos de RPM si está dañada o inconsistente. Puede tardar.'
            ;;
        apk)
            printf '%s\n' \
                '180|Auditar cambios en el sistema (apk audit)|apk audit|Revisa archivos cambiados respecto a lo instalado; útil para detectar modificaciones inesperadas.' \
                '600|Reparar paquetes APK (apk fix)|apk fix|Reinstala o repara archivos de paquetes para restaurar el estado esperado.'
            ;;
        rpm-ostree)
            printf '%s\n' '60|Estado de transacciones (solo lectura)|rpm-ostree status|Muestra el despliegue actual y transacciones; no modifica el sistema.'
            ;;
    esac
}

es_verificador() {
    case "$1" in
        'dpkg --audit'|'dpkg -V'|'pacman -Qkk'|'rpm -Va --quiet'|'dnf check'|'apk audit'|'zypper --non-interactive verify'|'rpm-ostree status') return 0 ;;
    esac
    return 1
}

# Archivos regenerados por hooks de instalación o en caliente: sus sumas/fecha
# nunca coinciden con la base de datos y una reinstalación no los corrige.
es_archivo_generado() {
    case "$1" in
        */plugins.dat|*/ld.so.cache|*/mime.cache|*/icon-theme.cache|*/gschema.compiled|*/fonts.cache-*|/var/cache/*|*/.cache/*) return 0 ;;
    esac
    return 1
}

extraer_paquetes_pacman() {
    local salida="$1" dir pkg archivo linea
    {
        # Separar avisos pegados (pacman no siempre termina la línea) y
        # quedarse solo con daño real de contenido, no con cachés generadas.
        while IFS= read -r linea; do
            case "$linea" in
                advertencia:*)
                    pkg=${linea#advertencia: }
                    pkg=${pkg%%:*}
                    archivo=$(printf '%s' "$linea" | sed -nE 's/^advertencia: [^:]+: ([^ ]+) .*/\1/p')
                    printf '%s' "$linea" | grep -qE 'sumas de verificación de SHA256 no concuerdan|No existe el fichero|no se pudo abrir' || continue
                    es_archivo_generado "$archivo" && continue
                    printf '%s\n' "$pkg"
                    ;;
            esac
        done < <(printf '%s\n' "$salida" | sed -e 's/advertencia: /\nadvertencia: /g' -e 's/error: /\nerror: /g')
        while IFS= read -r dir; do
            [ -n "$dir" ] || continue
            while IFS= read -r pkg; do
                case "$dir" in "$pkg"-*) printf '%s\n' "$pkg"; break ;; esac
            done < <(pacman -Qq 2>/dev/null)
        done < <(printf '%s\n' "$salida" | sed -nE 's@.*/var/lib/pacman/local/([^/]+)/files.*@\1@p')
    } | sort -u
}

# Entradas locales de pacman con desc/files ilegibles o ausentes.
extraer_db_pacman_danada() {
    printf '%s\n' "$1" | sed -nE 's@.*/var/lib/pacman/local/([^/]+)/(desc|files).*@\1@p' | sort -u
}

paquetes_desde_dirs_pacman() {
    local dir pkg
    for dir in "$@"; do
        [ -n "$dir" ] || continue
        pkg=""
        while IFS= read -r p; do
            case "$dir" in "$p"-*) pkg="$p"; break ;; esac
        done < <(pacman -Qq 2>/dev/null)
        [ -n "$pkg" ] || pkg=$(printf '%s' "$dir" | sed -E 's/-[0-9][^-]*-[0-9][^-]*$//')
        printf '%s\n' "$pkg"
    done | sort -u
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
        done < <(printf '%s\n' "$salida" | awk 'substr($1,1,1)=="S" || $1 ~ /5/ || /missing/ {print $NF}' | sort -u | head -n 40)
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
        pacman) printf 'pacman -S --noconfirm %s' "$paquetes" ;;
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
PASO_ACCIONABLE=0
PASOS_EJECUTADOS=0

# Pacman pega las advertencias a la línea anterior (sin salto) y nombres como
# libgpg-error: parecen errores. Se normaliza solo para contar y mostrar; el
# informe guardado en disco conserva la salida original.
normalizar_lineas() {
    # Solo se separan advertencias/warnings: los errores reales de pacman ya
    # empiezan la línea. Separar "error:" también partiría nombres como
    # libgpg-error: y generaría errores falsos en el resumen.
    printf '%s\n' "$1" | sed -e 's/advertencia: /\nadvertencia: /g' -e 's/warning: /\nwarning: /g'
}

# Avisos que una reinstalación no corrige: enlaces, GID, permisos, fechas,
# tamaño y cachés regeneradas por hooks. Se ocultan en pantalla, pero siguen
# en el informe completo y en la bitácora.
aviso_benigno() {
    local linea="${1:-}" archivo=""
    case "$linea" in
        *'la ruta del enlace simbólico no concuerda'*|\
        *'la fecha de modificación no concuerda'*|\
        *'el identificador de grupo -GID- no concuerda'*|\
        *'los permisos no concuerdan'*|\
        *'el tamaño no concuerda'*) return 0 ;;
    esac
    archivo=$(printf '%s' "$linea" | sed -nE 's/^(advertencia|warning): [^:]+: ([^ ]+) .*/\2/p')
    [ -n "$archivo" ] && es_archivo_generado "$archivo" && return 0
    return 1
}

ejecutar_paso() {
    local seg="$1" label="$2" cmd="$3" gestor="$4"
    local salida rc archivo="" total=0 avisos=0 errores=0 alterados=0
    local normal="" visibles="" benignos=0 reales_av=0 vis_total=0 inicio fin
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
    PASO_ACCIONABLE=0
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
        normal=$(normalizar_lineas "$salida")
        avisos=$(printf '%s\n' "$normal" | grep -cE '^(advertencia|warning):' 2>/dev/null || true)
        errores=$(printf '%s\n' "$normal" | grep -cE '^error:' 2>/dev/null || true)
        alterados=$(printf '%s\n' "$normal" | grep -cE 'archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files' 2>/dev/null || true)
        [[ "$avisos" =~ ^[0-9]+$ ]] || avisos=0
        [[ "$errores" =~ ^[0-9]+$ ]] || errores=0
        [[ "$alterados" =~ ^[0-9]+$ ]] || alterados=0

        # En pantalla solo incidencias accionables: errores, avisos reales y
        # paquetes con archivos alterados causados por avisos no benignos.
        # Un paquete con "2 archivos alterados" solo por enlaces/fechas/GID es
        # benigno: mostrarlo como alterado confunde y dispara remediaciones.
        visibles=$(printf '%s\n' "$normal" | awk '
            function es_benigno(l,    rest, b, f) {
                if (l ~ /la ruta del enlace simb/ || l ~ /la fecha de modificaci/ || \
                    l ~ /identificador de grupo -GID-/ || l ~ /los permisos no concuerdan/ || \
                    l ~ /el tama/ || l ~ /the symbolic link path does not match/ || \
                    l ~ /modification time does not match/ || l ~ /GID mismatch/ || \
                    l ~ /permission mismatch/ || l ~ /size does not match/)
                    return 1
                rest = l
                sub(/^(advertencia|warning): [^:]+: /, "", rest)
                split(rest, b, " ")
                f = b[1]
                if (f ~ /\/plugins\.dat$/ || f ~ /\/ld\.so\.cache$/ || f ~ /\/mime\.cache$/ || \
                    f ~ /\/icon-theme\.cache$/ || f ~ /\/gschema\.compiled$/ || f ~ /\/fonts\.cache-/ || \
                    f ~ /^\/var\/cache\// || f ~ /\/\.cache\//)
                    return 1
                return 0
            }
            /^(advertencia|warning):/ {
                split($0, a, ":"); gsub(/^ +| +$/, "", a[2]); pkg = a[2]
                if (es_benigno($0)) { benignos[pkg]++; next }
                print; accionable[pkg]++; next
            }
            /^error:/ { print; next }
            /archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files/ {
                split($0, a, ":"); gsub(/^ +| +$/, "", a[1]); pkg = a[1]
                if (accionable[pkg]) print
                next
            }
        ')
        reales_av=$(printf '%s\n' "$visibles" | grep -cE '^(advertencia|warning):' 2>/dev/null || true)
        alterados=$(printf '%s\n' "$visibles" | grep -cE 'archivos totales, [1-9][0-9]* archivos alterados|files total, [1-9][0-9]* altered files' 2>/dev/null || true)
        [[ "$reales_av" =~ ^[0-9]+$ ]] || reales_av=0
        [[ "$alterados" =~ ^[0-9]+$ ]] || alterados=0
        benignos=$(( avisos - reales_av ))
        [ "$benignos" -lt 0 ] && benignos=0
        vis_total=$(printf '%s\n' "$visibles" | sed '/^$/d' | wc -l)

        if [ "$vis_total" -gt 0 ]; then
            printf '%s\n' "$visibles" | head -n 10 | sed 's/^/    /'
            [ "$vis_total" -gt 10 ] && nota "... $vis_total línea(s) con incidencias accionables."
        else
            nota "Sin incidencias accionables en pantalla."
        fi
        [ "$benignos" -gt 0 ] && nota "Avisos benignos ocultados: $benignos (enlaces, GID, permisos, fechas o cachés generadas)."
        nota "Informe completo: $total línea(s) en ${archivo:-ningún informe}."
    fi

    if [ "$rc" -eq 0 ]; then
        ok "Paso completado: $label"
        registrar_log "$LOG_INFO" "Paso OK ($gestor): $cmd"
    elif [ "$rc" -eq 1 ] && [ $(( avisos + errores + alterados )) -gt 0 ]; then
        if [ "$errores" -eq 0 ] && [ "$alterados" -eq 0 ] && [ "$reales_av" -eq 0 ]; then
            pintar "$AZUL_BRILLANTE" "ℹ Verificación con avisos benignos: $label"
            nota "$benignos aviso(s) conocidos: no requieren reinstalación."
            registrar_log "$LOG_INFO" "Verificación con avisos benignos ($gestor, rc=$rc, benignos=$benignos): $cmd. Informe: ${archivo:-ninguno}"
        else
            PASO_ACCIONABLE=1
            pintar "$AMARILLO_BRILLANTE" "⚠ Paso con avisos (código 1): $label"
            nota "Resumen: $errores error(es) real(es), $alterados paquete(s) alterado(s), $reales_av aviso(s) accionable(s), $benignos benigno(s)."
            registrar_log "$LOG_WARN" "Verificación con avisos ($gestor, rc=$rc, avisos=$avisos, benignos=$benignos, errores=$errores, alterados=$alterados): $cmd. Informe: ${archivo:-ninguno}"
        fi
    else
        PASO_ACCIONABLE=1
        alerta "Paso terminó con código $rc: $label"
        registrar_log "$LOG_ERR" "Paso con código $rc ($gestor): $cmd. Informe: ${archivo:-ninguno}"
    fi
    return "$rc"
}

# Caso especial de pacman: si falta desc/files en /var/lib/pacman/local,
# una reinstalación normal no puede ni prepararse. Se repara la entrada local
# con copia de seguridad previa, siempre confirmada.
ofrecer_reparacion_db_pacman() {
    local dirs="$1" dir pkg paquetes backup="" rc=0
    paquetes=$(paquetes_desde_dirs_pacman $dirs)

    echo ""
    echo -e " ${ROJO_BRILLANTE}⚠ Base de datos local de pacman dañada:${RESET}"
    for dir in $dirs; do nota "$dir"; done
    echo -e " ${AMARILLO}Una reinstalación normal no puede continuar: pacman no puede leer esos metadatos.${RESET}"
    nota "Procedimiento guiado (3 pasos, con copia de seguridad):"
    nota "  1. Copiar las entradas dañadas a $REPORT_DIR"
    nota "  2. Retirar SOLO esas entradas de /var/lib/pacman/local"
    nota "  3. Reinstalar: ${paquetes:-paquetes afectados}"

    if ! confirmar "¿Reparar la base de datos local de pacman?" N; then
        registrar_log "$LOG_INFO" "Reparación de DB de pacman rechazada: $dirs"
        return 0
    fi

    backup="$REPORT_DIR/db_backup_$(date '+%Y%m%d_%H%M%S')"
    if ! mkdir -p "$backup" 2>/dev/null; then
        alerta "No se pudo crear la copia de seguridad. Se aborta por seguridad."
        registrar_log "$LOG_ERR" "Reparación de DB abortada: no se pudo crear $backup"
        return 1
    fi
    for dir in $dirs; do
        [[ "$dir" =~ ^[A-Za-z0-9._+@-]+$ ]] || {
            alerta "Nombre de entrada no válido, se ignora: $dir"
            continue
        }
        if [ -e "/var/lib/pacman/local/$dir" ]; then
            cp -a "/var/lib/pacman/local/$dir" "$backup/" 2>/dev/null || {
                alerta "No se pudo copiar $dir. Se aborta por seguridad."
                return 1
            }
        fi
    done
    ok "Copia de seguridad guardada en: $backup"
    registrar_log "$LOG_WARN" "Copia de seguridad de DB de pacman en $backup"

    for dir in $dirs; do
        [[ "$dir" =~ ^[A-Za-z0-9._+@-]+$ ]] || continue
        if [ -d "/var/lib/pacman/local/$dir" ]; then
            if rm -rf -- "/var/lib/pacman/local/$dir"; then
                ok "Entrada dañada retirada: $dir"
                registrar_log "$LOG_WARN" "Entrada local de pacman retirada tras copia: $dir"
            else
                alerta "No se pudo retirar la entrada: $dir"
                registrar_log "$LOG_ERR" "No se pudo retirar la entrada local: $dir"
                rc=1
            fi
        fi
    done
    [ "$rc" -ne 0 ] && return "$rc"

    [ -n "$paquetes" ] || { alerta "No se pudieron identificar los paquetes; no se reinstala."; return 1; }
    nota "La confirmación ya se dio arriba: pacman se ejecuta con --noconfirm."
    ejecutar_paso 900 "Reinstalar tras reparar la base de datos" "pacman -S --noconfirm $paquetes" pacman
}

# ------------------------------------------------------------------------------
# Pacman: limpieza guiada de directorios temporales download-* huérfanos.
# Son creados por el sandbox de descargas (DownloadUser) y, si la descarga se
# interrumpe, quedan en CacheDir. pacman -Sc no los borra porque no son
# paquetes: al escanear el caché intenta abrirlos como archivos y aparece el
# error "no se pudo abrir ...: Error reading fd 8".
# Nunca se toca nada si hay un pacman en marcha o un lock activo.
# ------------------------------------------------------------------------------
cache_dir_pacman() {
    local dirs=""
    if command -v pacman-conf >/dev/null 2>&1; then
        dirs=$(pacman-conf CacheDir 2>/dev/null | head -n 1)
    fi
    case "$dirs" in
        /*) printf '%s' "${dirs%/}" ;;
        *)  printf '%s' /var/cache/pacman/pkg ;;
    esac
}

pacman_activo() {
    ps -eo args= 2>/dev/null | grep -qE '(^|/)(pacman|yay|paru)( |$)' && return 0
    [ -e /var/lib/pacman/db.lck ] && return 0
    return 1
}

ofrecer_limpieza_cache_pacman() {
    local cache_dir nombres candidatos=() nombre ruta tamano="" queda=0 retirados=0 fallos=0 archivo="" inicio fin
    cache_dir=$(cache_dir_pacman)
    [ -d "$cache_dir" ] || return 0

    if pacman_activo; then
        nota "Hay un pacman/lock activo: no se toca el caché ahora."
        registrar_log "$LOG_INFO" "Limpieza de temporales de pacman omitida: gestor activo o lock presente."
        return 0
    fi

    # Solo entradas con el nombre exacto del patrón de pacman, para no borrar
    # nada que no sea un temporal suyo.
    while IFS= read -r nombre; do
        [[ "$nombre" =~ ^download-[A-Za-z0-9]{6}$ ]] || continue
        candidatos+=("$nombre")
    done < <(find "$cache_dir" -maxdepth 1 -mindepth 1 -type d -name 'download-*' -printf '%f\n' 2>/dev/null | sort)

    [ ${#candidatos[@]} -gt 0 ] || return 0

    echo ""
    echo -e " ${AMARILLO}☑ Temporales de descarga huérfanos en el caché de pacman:${RESET}"
    nota "Ruta: $cache_dir"
    for nombre in "${candidatos[@]:0:8}"; do
        ruta="$cache_dir/$nombre"
        tamano=$(du -sh "$ruta" 2>/dev/null | cut -f1)
        nota "  $nombre (${tamano:-0})"
    done
    [ ${#candidatos[@]} -gt 8 ] && nota "  ... y $(( ${#candidatos[@]} - 8 )) más"
    nota "Pacman intenta abrirlos como paquetes y emite 'Error reading fd 8'."
    nota "Se retirarán SOLO estos directorios; no se tocan paquetes ni la base de datos."

    if ! confirmar "¿Retirar los temporales huérfanos de pacman?" N; then
        registrar_log "$LOG_INFO" "Limpieza de temporales de pacman rechazada (${#candidatos[@]} dirs)."
        return 0
    fi

    inicio=$(date +%s 2>/dev/null || echo 0)
    archivo="$REPORT_DIR/pacman_cache_$(date '+%Y%m%d_%H%M%S')_$$.log"
    for nombre in "${candidatos[@]}"; do
        [[ "$nombre" =~ ^download-[A-Za-z0-9]{6}$ ]] || continue
        ruta="$cache_dir/$nombre"
        printf '%s\n' "$ruta" >> "$archivo" 2>/dev/null || archivo=""
        if rm -rf -- "$ruta" 2>/dev/null && [ ! -e "$ruta" ]; then
            retirados=$(( retirados + 1 ))
        else
            alerta "No se pudo retirar: $ruta"
            fallos=$(( fallos + 1 ))
        fi
    done
    fin=$(date +%s 2>/dev/null || echo 0)
    PASOS_EJECUTADOS=$(( PASOS_EJECUTADOS + 1 ))
    nota "Duración: $(( fin - inicio ))s"
    ok "Temporales retirados: $retirados"
    [ -n "$archivo" ] && nota "Listado guardado en: $archivo"
    if [ "$fallos" -gt 0 ]; then
        alerta "No se retiraron $fallos directorio(s). Revisa permisos."
        registrar_log "$LOG_ERR" "Limpieza de temporales de pacman: $retirados retirados, $fallos con fallos."
        return 1
    fi
    registrar_log "$LOG_WARN" "Temporales de descarga de pacman retirados ($retirados). Informe: ${archivo:-ninguno}"
    # Comprobación final: la limpieza solo es correcta si no queda ninguno.
    queda=$(find "$cache_dir" -maxdepth 1 -mindepth 1 -type d -name 'download-*' 2>/dev/null | wc -l)
    [ "$queda" -eq 0 ] || nota "Quedan $queda directorio(s) download-* (pueden ser nuevos o no coincidir con el patrón)."
    return 0
}

# ------------------------------------------------------------------------------
# Avisos benignos: qué significan y qué hacer. No se corrigen de forma ciega,
# porque muchos son cambios intencionados (Java, journal) o cachés regeneradas.
# ------------------------------------------------------------------------------
rutas_avisos_permisos() {
    normalizar_lineas "$1" \
        | grep -E 'identificador de grupo -GID-|permisos no concuerdan' \
        | sed -nE 's/^(advertencia|warning): [^:]+: ([^ ]+) .*/\2/p' \
        | sort -u
}

# Modo y propietario esperados, leídos del paquete cacheado (tar + .MTREE).
esperados_pacman() {
    local paquete="$1" ruta="$2" rel="${2#/}" f modo="" prop=""
    for f in "$(cache_dir_pacman)"/"$paquete"-*.pkg.tar.zst; do
        [ -f "$f" ] || continue
        prop=$(tar --zstd -tvf "$f" 2>/dev/null | awk -v p="$rel" '$NF==p {print $2; exit}')
        modo=$(tar --zstd -xOf "$f" .MTREE 2>/dev/null | zstd -dc 2>/dev/null \
            | awk -v p="./$rel" '$1==p {
                for (i = 1; i <= NF; i++) if ($i ~ /^mode=/) { v = $i; sub(/^mode=/, "", v); print v; exit }
            }')
        [ -n "$modo" ] && { printf '%s %s' "$modo" "$prop"; return 0; }
    done
    return 1
}

indicaciones_avisos_benignos() {
    local salida="$1" ruta paquete actual esperado modo prop
    if printf '%s\n' "$salida" | grep -qE '/usr/lib/jvm/(default|default-runtime)'; then
        nota "  → Java: es un enlace seleccionable. 'archlinux-java status' lo muestra;"
        nota "     'sudo archlinux-java set <entorno>' lo fija. No reinstales el paquete."
    fi
    if printf '%s\n' "$salida" | grep -qE '/var/log/journal'; then
        nota "  → /var/log/journal: systemd asigna el grupo systemd-journal en caliente."
        nota "     Es correcto; NO lo devuelvas a root:root (rompería el acceso al journal)."
    fi
    if printf '%s\n' "$salida" | grep -qE 'plugins\.dat|ld\.so\.cache|mime\.cache|icon-theme\.cache|gschema\.compiled'; then
        nota "  → Cachés regeneradas por hooks: no requieren acción ni reinstalación."
    fi
    while IFS= read -r ruta; do
        [ -n "$ruta" ] || continue
        case "$ruta" in /var/log/journal|/run/*|/tmp/*) continue ;; esac
        paquete=$(pacman -Qoq "$ruta" 2>/dev/null | head -n 1)
        [ -n "$paquete" ] || continue
        actual=$(stat -c '%a %U:%G' "$ruta" 2>/dev/null)
        esperado=$(esperados_pacman "$paquete" "$ruta")
        [ -n "$esperado" ] || continue
        modo=${esperado%% *}; prop=${esperado#* }; prop=${prop/\//:}
        [ "$actual" = "$modo $prop" ] && continue
        nota "  → $ruta: actual '$actual', paquete '$modo $prop'."
        case "$ruta" in
            /usr/lib/utempter/utempter)
                nota "     Si tu escritorio usa el grupo utmp, déjalo; si no, restaura:"
                ;;
            *)
                nota "     Si el cambio fue intencionado, déjalo; si no, restaura:"
                ;;
        esac
        nota "     sudo chown $prop '$ruta' && sudo chmod $modo '$ruta'"
    done < <(rutas_avisos_permisos "$salida")
}

# Corrección guiada de grupo/permisos frente al paquete. Nunca toca rutas
# gestionadas en caliente por servicios. Cada cambio pide confirmación s/N.
ofrecer_correccion_avisos_pacman() {
    local salida="$1" ruta paquete actual esperado modo prop cambiados=0
    while IFS= read -r ruta; do
        [ -n "$ruta" ] || continue
        case "$ruta" in /var/log/journal|/run/*|/tmp/*) continue ;; esac
        paquete=$(pacman -Qoq "$ruta" 2>/dev/null | head -n 1)
        [ -n "$paquete" ] || continue
        esperado=$(esperados_pacman "$paquete" "$ruta") || continue
        actual=$(stat -c '%a %U:%G' "$ruta" 2>/dev/null) || continue
        modo=${esperado%% *}; prop=${esperado#* }; prop=${prop/\//:}
        [ "$actual" = "$modo $prop" ] && continue
        echo ""
        nota "Corrección posible: $ruta"
        nota "  actual: $actual · paquete: $modo $prop"
        if confirmar "¿Restaurar grupo/permisos de '$ruta'?" N; then
            if chown "$prop" "$ruta" 2>/dev/null && chmod "$modo" "$ruta" 2>/dev/null; then
                ok "Restaurado: $ruta"
                registrar_log "$LOG_WARN" "Permisos/grupo restaurados ($actual -> $modo $prop): $ruta"
                cambiados=$(( cambiados + 1 ))
            else
                alerta "No se pudo restaurar: $ruta"
                registrar_log "$LOG_ERR" "No se pudieron restaurar permisos/grupo: $ruta"
            fi
        else
            registrar_log "$LOG_INFO" "Corrección de permisos rechazada: $ruta"
        fi
    done < <(rutas_avisos_permisos "$salida")
    [ "$cambiados" -gt 0 ] && nota "Permisos corregidos: $cambiados."
    return 0
}

ofrecer_remediacion() {
    local gestor="$1" salida="$2" solo_db="${3:-false}" paquetes="" cmd="" dirs=""

    # Pacman con metadatos locales dañados: se atiende antes que cualquier
    # reinstalación, que de otro modo fallaría otra vez.
    if [ "$gestor" = pacman ]; then
        dirs=$(extraer_db_pacman_danada "$salida")
        if [ -n "$dirs" ]; then
            ofrecer_reparacion_db_pacman "$dirs"
            return 0
        fi
    fi
    [ "$solo_db" = true ] && return 0

    case "$gestor" in
        apt)            paquetes=$(extraer_paquetes_deb "$salida") ;;
        pacman)         paquetes=$(extraer_paquetes_pacman "$salida") ;;
        dnf|rpm|zypper) paquetes=$(extraer_paquetes_rpm "$salida") ;;
    esac
    paquetes=$(printf '%s\n' "$paquetes" | sed '/^$/d' | sort -u | head -n 20 | tr '\n' ' ')
    paquetes=${paquetes% }
    if [ -z "$paquetes" ]; then
        if printf '%s\n' "$salida" | grep -qiE 'advertencia|warning'; then
            nota "Solo hay avisos de enlaces, permisos, GID o fechas: una reinstalación no los corregiría."
            if [ "$gestor" = pacman ]; then
                indicaciones_avisos_benignos "$salida"
                ofrecer_correccion_avisos_pacman "$salida"
            fi
        else
            nota "No se han podido identificar paquetes concretos; no se propone reinstalación automática."
        fi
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
        # Si la reinstalación falla por metadatos rotos, se ofrece la reparación
        # de la DB local en lugar de proponer la misma reinstalación otra vez.
        if [ "$PASO_RC" -ne 0 ] && [ -n "$(extraer_db_pacman_danada "$PASO_SALIDA")" ]; then
            ofrecer_reparacion_db_pacman "$(extraer_db_pacman_danada "$PASO_SALIDA")"
        fi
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
    echo -e " ${GRIS_CLARO}Las verificaciones (solo lectura) se ejecutan directamente; las reparaciones piden 's'.${RESET}"
    [ "$gestor" = "rpm-ostree" ] && nota "rpm-ostree es transaccional: no hay lock ni reparación dpkg/rpm."

    local seg label cmd desc hay_incidencias=0
    while IFS='|' read -r seg label cmd desc; do
        [ -n "$cmd" ] || continue
        echo ""
        echo -e " ${AZUL_BRILLANTE}➤ $label${RESET}"
        [ -n "$desc" ] && nota "$desc"
        nota "Comando: $cmd  (timeout ${seg}s)"
        # Las verificaciones no modifican nada: se lanzan sin preguntar.
        # Las reparaciones sí requieren confirmación explícita.
        if es_verificador "$cmd"; then
            nota "Verificación de solo lectura: se ejecuta directamente."
        else
            if [ "$hay_incidencias" -eq 0 ]; then
                nota "Las verificaciones previas no han detectado incidencias; este paso suele no ser necesario."
                nota "Puedes omitirlo con N, o ejecutarlo igualmente por precaución."
            fi
            if ! confirmar "¿Ejecutar este paso?" N; then
                registrar_log "$LOG_INFO" "Paso omitido: $label ($gestor)."
                continue
            fi
        fi
        ejecutar_paso "$seg" "$label" "$cmd" "$gestor"
        if es_verificador "$cmd"; then
            if [ "$PASO_ACCIONABLE" -eq 1 ] || [ "$PASO_RC" -gt 1 ]; then
                hay_incidencias=1
            fi
            if [ "$PASO_RC" -ne 0 ] && [ "$PASO_ACCIONABLE" -eq 1 ]; then
                ofrecer_remediacion "$gestor" "$PASO_SALIDA"
            elif [ "$PASO_RC" -ne 0 ] && [ "$PASO_ACCIONABLE" -eq 0 ]; then
                indicaciones_avisos_benignos "$PASO_SALIDA"
                [ "$gestor" = pacman ] && ofrecer_correccion_avisos_pacman "$PASO_SALIDA"
            fi
        elif [ "$PASO_RC" -ne 0 ]; then
            hay_incidencias=1
        fi
    done < <(reparaciones_de "$gestor")

    # Pacman: se ofrece limpiar los directorios download-* huérfanos que hacen
    # fallar 'pacman -Sc' y ensucian la salida de las actualizaciones.
    [ "$gestor" = pacman ] && ofrecer_limpieza_cache_pacman
}

# ==============================================================================
# PACMAN: MENÚ GUIADO PARA CONFLICTOS DE ARCHIVOS ("existe en el sistema...")
# ==============================================================================
# No se basa en -Qkk (que solo revisa paquetes instalados), sino en el error
# de transacción de pacman. Antes de tocar nada: clasifica cada ruta con
# pacman -Qo, hace copia de seguridad verificable y pide confirmación explícita.
# Al terminar correctamente, pregunta si se quiere borrar el backup.
# ==============================================================================

# Extrae pares "paquete|ruta" de los mensajes de conflicto de pacman.
# Acepta tanto "existe en el sistema de archivos" como "exists in filesystem",
# y el formato agrupado (el paquete en una línea y las rutas en las siguientes).
rutas_conflicto_pacman() {
    awk '
        function limpiar(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
        {
            linea = $0
            sub(/^error: /, "", linea)
            if (linea ~ /^[a-zA-Z0-9@._+-]+: .*(existe en el sistema de archivos|exists in filesystem)/) {
                pos = index(linea, ": ")
                pkg = substr(linea, 1, pos - 1)
                ruta = substr(linea, pos + 2)
                sub(/ .*(existe en el sistema de archivos|exists in filesystem).*/, "", ruta)
                ruta = limpiar(ruta)
                if (ruta ~ /^\//) print pkg "|" ruta
                siguiente = 1
                next
            }
            if (siguiente && linea ~ /^[[:space:]]*\/[^[:space:]]+/) {
                ruta = limpiar(linea); sub(/ .*/, "", ruta)
                if (ruta ~ /^\//) print pkg "|" ruta
                next
            }
            siguiente = 0
        }
    ' | sort -u
}

# Clasifica una ruta: huerfana | propio:<pkg> | ajeno:<pkg>
clasificar_conflicto_pacman() {
    local ruta="$1" pkg="$2" dueno=""
    dueno=$(pacman -Qoq -- "$ruta" 2>/dev/null | head -n 1)
    if [ -z "$dueno" ]; then
        printf 'huerfana'
    elif [ "$dueno" = "$pkg" ]; then
        printf 'propio:%s' "$dueno"
    else
        printf 'ajeno:%s' "$dueno"
    fi
}

# Copia de seguridad con la jerarquía original bajo $dest, verificando cada
# elemento copiado. Devuelve 1 y aborta si algo no se pudo copiar.
backup_conflictos_pacman() {
    local dest="$1"; shift
    local ruta destino estado=0
    mkdir -p "$dest" 2>/dev/null || return 1
    for ruta in "$@"; do
        [ -e "$ruta" ] || [ -L "$ruta" ] || continue
        destino="${dest}${ruta}"
        mkdir -p "$(dirname "$destino")" 2>/dev/null || { estado=1; continue; }
        if [ -L "$ruta" ]; then
            cp -a -- "$ruta" "$destino" 2>/dev/null || { estado=1; continue; }
            [ -L "$destino" ] || estado=1
        elif [ -d "$ruta" ]; then
            cp -a -- "$ruta" "$destino" 2>/dev/null || { estado=1; continue; }
            [ -d "$destino" ] || estado=1
        else
            cp -a -- "$ruta" "$destino" 2>/dev/null || { estado=1; continue; }
            cmp -s -- "$ruta" "$destino" 2>/dev/null || estado=1
        fi
        if [ "$estado" -ne 0 ]; then
            alerta "No se pudo verificar la copia de: $ruta"
            return 1
        fi
        nota "  Backup: $destino"
    done
    return 0
}

# Busca el último intento de actualización/instalación que contenga un conflicto
# de archivos de pacman. Así el usuario no tiene que copiar/pegar la salida.
conflicto_desde_ultimo_log() {
    local f visto="" candidatos=()
    [ -n "${ACT_LOG_DETALLE:-}" ] && candidatos+=("$ACT_LOG_DETALLE")
    candidatos+=("${TMPDIR:-/tmp}/stk-actualizacion-detalle.log")
    while IFS= read -r f; do
        [ -n "$f" ] && candidatos+=("$f")
    done < <(ls -t "$REPORT_DIR"/*.log 2>/dev/null | head -n 5)
    candidatos+=("${LOG_FILE:-/var/log/stk_mantenimiento.log}")
    for f in "${candidatos[@]}"; do
        [ -r "$f" ] || continue
        case " $visto " in *" $f "*) continue ;; esac
        visto+=" $f"
        if grep -qE 'existe en el sistema de archivos|exists in filesystem' "$f" 2>/dev/null; then
            printf '%s' "$f"
            return 0
        fi
    done
    return 1
}

# Ejecuta una transacción de pacman en primer plano: la salida se ve en vivo
# (con PTY vía `script` para que pacman dibuje su barra de descarga) y se guarda
# íntegra en el informe. stdin es /dev/null para que nunca se quede esperando
# una confirmación; --noconfirm ya está en los comandos que lo usan.
CONFLICTO_SALIDA=""
CONFLICTO_RC=0
ejecutar_conflicto_pacman() {
    local label="$1"
    shift
    local seg="${CONFLICTO_TIMEOUT:-1800}" rc=0 inicio fin archivo cmd_display cmdstr
    local -a runner=() timeo=()
    local pipe_rc=0

    cmd_display=$(printf '%q ' "$@"); cmd_display=${cmd_display% }
    archivo="$REPORT_DIR/pacman_conflictos_$(date '+%Y%m%d_%H%M%S')_$$.log"
    mkdir -p "$REPORT_DIR" 2>/dev/null || true

    echo ""
    echo -e " ${AZUL_BRILLANTE}➤ $label${RESET}"
    echo -e " ${GRIS_CLARO}   Comando: $cmd_display${RESET}"
    nota "La salida se muestra en directo y se guarda en: $archivo"

    if [ "${CONFLICTO_SIN_PTY:-false}" != true ] \
       && command -v script >/dev/null 2>&1 \
       && script -q -e -c true /dev/null >/dev/null 2>&1; then
        cmdstr=$(printf '%q ' "$@"); cmdstr=${cmdstr% }
        runner=(script -q -e -c "$cmdstr" /dev/null)
    elif command -v stdbuf >/dev/null 2>&1; then
        # Sin PTY pacman pierde la barra, pero al menos no debe quedar en búfer.
        runner=(stdbuf -oL -eL -- "$@")
    else
        runner=("$@")
    fi
    if command -v timeout >/dev/null 2>&1; then
        timeo=(timeout -k 2 "$seg")
    fi

    inicio=$(date +%s 2>/dev/null || echo 0)
    PASOS_EJECUTADOS=$(( PASOS_EJECUTADOS + 1 ))
    (
        export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a UCF_FORCE_CONFFOLD=1
        "${timeo[@]}" "${runner[@]}" </dev/null
    ) 2>&1 | tee "$archivo"
    pipe_rc=${PIPESTATUS[0]}
    rc=$pipe_rc
    fin=$(date +%s 2>/dev/null || echo 0)

    CONFLICTO_SALIDA=$(cat -- "$archivo" 2>/dev/null || true)
    CONFLICTO_RC=$rc
    PASO_SALIDA="$CONFLICTO_SALIDA"
    PASO_RC=$rc
    PASO_ACCIONABLE=0
    if [ "$rc" -ne 0 ] && printf '%s\n' "$CONFLICTO_SALIDA" | grep -qE '^(error|advertencia|warning):'; then
        PASO_ACCIONABLE=1
    fi
    nota "Duración: $(( fin - inicio ))s"
    if [ "$rc" -eq 0 ]; then
        ok "Paso completado: $label"
        registrar_log "$LOG_INFO" "Paso OK (pacman): $cmd_display"
    else
        alerta "Paso fallido (código $rc): $label"
        printf '%s\n' "$CONFLICTO_SALIDA" | grep -E '^(error|advertencia|warning):' | head -n 10 | sed 's/^/    /'
        registrar_log "$LOG_ERR" "Paso fallido (pacman, código $rc): $cmd_display"
    fi
    return "$rc"
}

# Lee líneas desde /dev/tty cuando hay terminal de control (el menú FZF puede
# dejar stdin redirigido), si no, desde stdin. Se termina con "FIN" o Ctrl-D.
leer_lineas_tty() {
    local linea=""
    if : </dev/tty 2>/dev/null; then
        while IFS= read -r linea </dev/tty; do
            [ "$linea" = "FIN" ] && break
            printf '%s\n' "$linea"
        done
    else
        while IFS= read -r linea; do
            [ "$linea" = "FIN" ] && break
            printf '%s\n' "$linea"
        done
    fi
}

# Lee el texto del error: se pega y se termina con una línea "FIN" (o Ctrl-D).
leer_salida_conflicto() {
    echo ""
    nota "Pega la salida del error de pacman y termina con una línea que diga FIN (o Ctrl-D)."
    leer_lineas_tty
}

menu_conflictos_archivos() {
    local gestor="pacman" salida="${1:-}" manual=false paquete="" ruta="" dueno="" clase=""
    local backup="" rc=0 elementos=0 opciones="" sel candidato="" label=""
    local -a pares=() rutas=() paquetes=() overwrite=() conflictos_ajenos=()
    local -a cmd_args=()

    stk_limpiar
    stk_header
    echo -e " ${MAGENTA}--- CONFLICTOS DE ARCHIVOS (PACMAN) ---${RESET}"
    echo -e " ${ROJO_BRILLANTE}⚠️  PELIGRO: esta acción sobrescribe archivos existentes en el sistema.${RESET}"
    nota "Solo debe usarse cuando los archivos son restos huérfanos de una instalación"
    nota "interrumpida o pertenecen al mismo paquete. Nunca se usa --overwrite '*'."
    nota "Se hará una copia de seguridad verificable antes de tocar nada, y no se"
    nota "borrará esa copia salvo que tú lo confirmes al terminar correctamente."
    if ! confirmar "¿Has leído el aviso y deseas continuar?" N; then
        registrar_log "$LOG_INFO" "Conflictos de archivos: descartado tras el aviso de peligro."
        return 1
    fi

    if pacman_activo; then
        alerta "Hay un pacman/lock activo: no se puede resolver ahora."
        registrar_log "$LOG_WARN" "Conflictos de archivos abortados: gestor activo o lock presente."
        return 1
    fi

    if [ -z "$salida" ]; then
        candidato=$(conflicto_desde_ultimo_log 2>/dev/null || true)
        opciones=""
        [ -n "$candidato" ] && opciones+="1. 📄 Usar el conflicto detectado en $candidato"$'\n'
        opciones+="2. 📋 Pegar la salida del error de pacman"$'\n'
        opciones+="3. ✍️  Indicar paquete y rutas manualmente"$'\n'
        opciones+="4. ↩ Volver"
        sel=$(printf '%s\n' "$opciones" | stk_fzf_menu "Origen de los conflictos" "REPAIR4ME · CONFLICTOS" 16) || return 1
        case "$sel" in
            *"detectado en"*)
                salida=$(cat -- "$candidato" 2>/dev/null)
                nota "Usando la salida del último intento: $candidato"
                ;;
            *"Pegar la salida"*)
                salida=$(leer_salida_conflicto)
                ;;
            *"Indicar paquete"*)
                manual=true
                nota "Escribe el nombre del paquete (ej. electron43) y las rutas, una por línea; termina con FIN o Ctrl-D."
                local linea primera=true
                while IFS= read -r linea; do
                    [ -z "$linea" ] && continue
                    if [ "$primera" = true ]; then
                        paquete=$linea; primera=false
                    else
                        pares+=("$paquete|$linea")
                    fi
                done < <(leer_lineas_tty)
                ;;
            *) return 0 ;;
        esac
        if [ "$manual" = false ]; then
            mapfile -t pares < <(printf '%s\n' "$salida" | rutas_conflicto_pacman)
        fi
    else
        mapfile -t pares < <(printf '%s\n' "$salida" | rutas_conflicto_pacman)
    fi

    if [ ${#pares[@]} -eq 0 ]; then
        alerta "No se ha detectado ningún conflicto «existe en el sistema de archivos»."
        nota "Este menú resuelve conflictos de instalación, no archivos alterados (para eso usa «Reparar gestor»)."
        registrar_log "$LOG_INFO" "Conflictos de archivos: no se detectaron rutas en conflicto."
        return 1
    fi

    echo ""
    echo -e " ${AZUL_BRILLANTE}Rutas detectadas y su propiedad actual:${RESET}"
    for par in "${pares[@]}"; do
        paquete=${par%%|*}; ruta=${par#*|}
        [ -e "$ruta" ] || [ -L "$ruta" ] || continue
        clase=$(clasificar_conflicto_pacman "$ruta" "$paquete")
        case "$clase" in
            huerfana)    nota "  [HUÉRFANA]  $paquete → $ruta (no pertenece a ningún paquete)" ;;
            propio:*)    nota "  [DEL PAQUETE] $paquete → $ruta" ;;
            ajeno:*)     conflictos_ajenos+=("$paquete|$ruta|$clase")
                         alerta "  [AJENA]     $paquete → $ruta (pertenece a ${clase#ajeno:})" ;;
        esac
        rutas+=("$ruta")
        case " ${paquetes[*]} " in *" $paquete "*) ;; *) paquetes+=("$paquete") ;; esac
        elementos=$(( elementos + 1 ))
    done

    if [ "$elementos" -eq 0 ]; then
        nota "Ninguna de las rutas existe actualmente; no hay nada que sobrescribir."
        return 0
    fi

    if [ ${#conflictos_ajenos[@]} -gt 0 ]; then
        echo ""
        alerta "Hay ${#conflictos_ajenos[@]} ruta(s) en conflicto que pertenecen a otros paquetes; no se sobrescriben."
        nota "Primero resuelve ese conflicto de paquetes"
        nota "(por ejemplo, desinstala o reemplaza el paquete propietario)."
        registrar_log "$LOG_WARN" "Conflictos de archivos abortados: ${#conflictos_ajenos[@]} ruta(s) pertenecen a otros paquetes."
        return 1
    fi

    # Copia de seguridad ANTES de cualquier cambio, con ruta trazable.
    local base_backup="${BACKUP_BASE_CONFLICTOS:-/var/log/repair4me}"
    [ -w "$base_backup" ] || base_backup="${HOME:-/tmp}/.local/state/stk/repair4me"
    backup="${base_backup}/backup-conflictos-$(date '+%Y%m%d_%H%M%S')_$$"
    echo ""
    nota "Copia de seguridad previa en: $backup"
    if ! confirmar "¿Crear la copia de seguridad y continuar?" S; then
        registrar_log "$LOG_INFO" "Conflictos de archivos: copia de seguridad rechazada."
        return 1
    fi
    if ! backup_conflictos_pacman "$backup" "${rutas[@]}"; then
        alerta "La copia no se pudo verificar. No se ha modificado ningún archivo."
        registrar_log "$LOG_ERR" "Conflictos de archivos abortados: falló la copia de seguridad en $backup."
        return 1
    fi
    ok "Copia de seguridad verificada: $backup"
    registrar_log "$LOG_WARN" "Copia de seguridad antes de sobrescribir conflictos: $backup"

    for ruta in "${rutas[@]}"; do
        overwrite+=(--overwrite "$ruta")
    done

    echo ""
    nota "Las rutas se sobrescribirán solo con coincidencia exacta (--overwrite por ruta)."
    opciones="1. 🔧 Reinstalar solo los paquetes en conflicto
2. 🔄 Reintentar la actualización completa (pacman -Syu)
3. ↩ Volver (conservar la copia de seguridad)"
    sel=$(printf '%s\n' "$opciones" | stk_fzf_menu "Acción" "REPAIR4ME · CONFLICTOS" 14) || sel="3."
    case "${sel%%.*}" in
        1)
            label="Reinstalar paquetes en conflicto"
            cmd_args=(pacman -S --noconfirm --color never "${overwrite[@]}" "${paquetes[@]}")
            ;;
        2)
            label="Reintentar actualización completa (pacman -Syu)"
            cmd_args=(pacman -Syu --noconfirm --color never "${overwrite[@]}")
            ;;
        *)
            nota "Sin cambios. La copia de seguridad permanece en: $backup"
            return 0
            ;;
    esac
    local cmd_display
    cmd_display=$(printf '%q ' "${cmd_args[@]}"); cmd_display=${cmd_display% }
    echo ""
    echo -e " ${AZUL_BRILLANTE}Comando a ejecutar:${RESET} $cmd_display"

    if ! confirmar "¿Ejecutar ahora ese comando?" N; then
        nota "Sin cambios. La copia de seguridad permanece en: $backup"
        registrar_log "$LOG_INFO" "Conflictos de archivos: acción rechazada ($cmd_display)."
        return 1
    fi

    registrar_log "$LOG_WARN" "Resolución de conflictos aceptada: $cmd_display (backup: $backup)"
    ejecutar_conflicto_pacman "$label" "${cmd_args[@]}"
    rc=$?

    if [ "$rc" -eq 0 ]; then
        ok "Conflicto resuelto. Comprobando integridad de: ${paquetes[*]}"
        ejecutar_paso 600 "Verificar paquetes implicados" "pacman -Qkk ${paquetes[*]}" "$gestor"
        if [ "$PASO_RC" -ne 0 ] && [ "$PASO_ACCIONABLE" -eq 1 ]; then
            alerta "pacman -Qkk sigue mostrando incidencias accionables; conserva el backup."
            rc=1
        fi
    else
        alerta "La operación falló (código $rc). El backup NO se ha borrado: $backup"
        registrar_log "$LOG_ERR" "Resolución de conflictos falló (código $rc); backup conservado: $backup"
    fi

    if [ "$rc" -eq 0 ]; then
        echo ""
        if confirmar "¿Borrar ahora la copia de seguridad ($backup), ya que todo salió bien?" N; then
            if rm -rf -- "$backup" 2>/dev/null; then
                ok "Copia de seguridad eliminada."
                registrar_log "$LOG_INFO" "Backup de conflictos eliminado tras éxito: $backup"
            else
                alerta "No se pudo borrar el backup: $backup"
                registrar_log "$LOG_ERR" "No se pudo eliminar el backup: $backup"
            fi
        else
            nota "Copia de seguridad conservada en: $backup"
            registrar_log "$LOG_INFO" "Backup de conflictos conservado por decisión del usuario: $backup"
        fi
    fi
    return "$rc"
}

mostrar_ayuda() {
    echo -e "${CIAN}REPAIR4ME ${VER} - ${DESCRIPCION}${RESET}"
    echo -e "${BLANCO}Autor:${RESET} ${AUTOR}"
    echo ""
    echo -e "${AMARILLO}Uso:${RESET} bash $0 [OPCIÓN]"
    echo ""
    echo -e "  ${VERDE}--gestor, -g GESTOR${RESET} Reparar un gestor concreto sin elegir."
    echo -e "  ${VERDE}--conflictos, -C${RESET}     Menú guiado para conflictos de archivos (pacman)."
    echo -e "  ${VERDE}--stk-header${RESET}       Uso interno para cabeceras vivas de FZF."
    echo -e "  ${VERDE}--help${RESET}              Muestra esta ayuda."
    echo ""
    echo -e "${AZUL}Verificación por gestor:${RESET}"
    echo "  APT/dpkg : dpkg --audit, dpkg -V  → apt-get install --reinstall"
    echo "  DNF/RPM  : dnf check, rpm -Va     → dnf reinstall"
    echo "  Pacman   : pacman -Qkk            → pacman -S --noconfirm"
    echo "  Zypper   : zypper verify, rpm -Va → zypper install --force"
    echo "  APK      : apk audit              → apk fix"
    echo "  OSTree   : rpm-ostree status (solo lectura)"
    echo ""
    echo -e "${AMARILLO}Si faltan desc/files en /var/lib/pacman/local, se ofrece una reparación"
    echo -e "guiada de la DB local (copia + retirada de la entrada + reinstalación).${RESET}"
    echo -e "${AMARILLO}Si hay directorios download-* huérfanos en el caché de pacman, se ofrece"
    echo -e "retirarlos con confirmación (nunca con pacman o lock activo).${RESET}"
    echo -e "${AMARILLO}El menú --conflictos resuelve «existe en el sistema de archivos» con aviso"
    echo -e "de peligro, clasificación con pacman -Qo, backup previo verificado, --overwrite"
    echo -e "solo en rutas exactas y pregunta de borrar el backup si todo salió bien.${RESET}"
    echo ""
    echo -e "${VERDE}Las verificaciones se ejecutan sin preguntar (solo lectura)."
    echo -e "Las reparaciones y reinstalaciones sí piden confirmación s/N.${RESET}"
    echo -e "${GRIS_CLARO}El informe en pantalla solo muestra incidencias accionables; los avisos"
    echo -e "benignos se explican con la acción recomendada. El informe completo se"
    echo -e "guarda en $REPORT_DIR de todos modos.${RESET}"
    echo ""
    echo -e "${ROJO_BRILLANTE}Requiere root. No desbloquea, no reinicia servicios ni el sistema.${RESET}"
}

menu_repair4me() {
    local sel
    while true; do
        stk_limpiar
        stk_header
        echo -e " ${MAGENTA}--- REPAIR4ME · REPARACIÓN DE GESTORES ---${RESET}"
        sel=$(printf '%s\n' \
            "1. 🔧 Verificar / reparar gestor" \
            "2. 🧱 Resolver conflictos de archivos (pacman)" \
            "3. ↩ Volver" | stk_fzf_menu "Seleccione" "REPAIR4ME" 14) || break
        case "$sel" in
            1.*)
                reparar_gestor "" || true
                stk_volver_menu "Presione Enter para volver al menú de REPAIR4ME..."
                ;;
            2.*)
                menu_conflictos_archivos || true
                stk_volver_menu "Presione Enter para volver al menú de REPAIR4ME..."
                ;;
            *) break ;;
        esac
    done
}

punto_entrada() {
    if [ "$(id -u)" -ne 0 ]; then
        echo -e "${ROJO_BRILLANTE}❌ REPAIR4ME necesita privilegios de root.${RESET}" >&2
        echo -e "${AMARILLO}   Ejecuta STK con sudo, o prueba: sudo bash $0${RESET}" >&2
        return 1
    fi

    local gestor="" accion="menu"
    case "${1:-}" in
        --help|-h) mostrar_ayuda; return 0 ;;
        --stk-header) stk_header; return 0 ;;
        --gestor|-g) gestor="${2:-}"; accion="gestor" ;;
        --conflictos|-C) accion="conflictos" ;;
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
    case "$accion" in
        conflictos) menu_conflictos_archivos || rc=$? ;;
        gestor)     reparar_gestor "$gestor" || rc=$? ;;
        *)          menu_repair4me || rc=$? ;;
    esac

    echo ""
    nota "Pasos ejecutados: $PASOS_EJECUTADOS · informes en $REPORT_DIR"
    registrar_log "$LOG_INFO" "REPAIR4ME finalizado (pasos ejecutados: $PASOS_EJECUTADOS, código $rc)."
    stk_volver_menu "Presione Enter para continuar..."
    stk_salir "REPAIR4ME" "Saliendo de REPAIR4ME..."
    return "$rc"
}

# Permite `source repair4me.sh` en pruebas sin disparar la reparación.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    punto_entrada "$@"
    exit $?
fi
