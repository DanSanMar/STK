#!/bin/bash
# ==============================================================================
# tests/stk_auto_lib.sh - invariantes de la biblioteca del modo automático
# Cubre el resumen de progreso y la clasificación/limpieza del lock de pacman.
# No necesita root ni terminal interactiva.
# Uso: bash tests/stk_auto_lib.sh
# ==============================================================================
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
# La bitácora real exige root; en las pruebas el registro es un no-op.
registrar_log() { :; }
# shellcheck source=../stk_auto_lib.sh
source "$DIR/stk_auto_lib.sh" >/dev/null 2>&1

falla=0
check() {
    if [ "$2" = "$3" ]; then
        printf '  OK   %s\n' "$1"
    else
        printf '  FAIL %s: esperado [%s], obtenido [%s]\n' "$1" "$3" "$2"
        falla=1
    fi
}

TMP_TEST=$(mktemp -d "${TMPDIR:-/tmp}/stk-auto-test.XXXXXX")
trap 'rm -rf "$TMP_TEST"' EXIT

# El parser deja el resultado en STK_RESUMEN y devuelve 0/1 (sin forks).
resumen() {
    stk_progreso_resumen_linea "$1" "$2"
    printf '%s' "$STK_RESUMEN"
}

printf '=== resumen de progreso (pacman) ===\n'
check "contador de paquete" \
    "$(resumen pacman '(37/212) upgrading firefox')" \
    '(37/212) upgrading firefox'
check "total de paquetes" \
    "$(resumen pacman 'Packages (12) foo-1.0-1  bar-2.0-1')" \
    '12 paquete(s) por cambiar'
check "sincronizacion" \
    "$(resumen pacman ':: Synchronizing package databases...')" \
    'sincronizando bases de datos'
check "sincronizacion en español" \
    "$(resumen pacman ':: Sincronizando bases de datos...')" \
    'sincronizando bases de datos'
check "contador en español" \
    "$(resumen pacman '(1/2) actualizando firefox')" \
    '(1/2) actualizando firefox'
check "hooks posteriores" \
    "$(resumen pacman ':: Running post-transaction hooks...')" \
    'ejecutando hooks posteriores'
check "descarga pacman" \
    "$(resumen pacman ' foo-1.2-3-x86_64 downloading...')" \
    'descargando foo-1.2-3-x86_64'
check "linea de apt no se interpreta como pacman" \
    "$(resumen pacman 'Unpacking firefox (120.0-1)')" \
    ''

printf '=== resumen de progreso (apt/dnf/zypper) ===\n'
check "unpacking apt" \
    "$(resumen apt 'Unpacking firefox (120.0-1)')" \
    'Unpacking firefox'
check "desempaquetando apt" \
    "$(resumen apt 'Desempaquetando firefox (120.0-1) sobre (119.0-1) ...')" \
    'Desempaquetando firefox'
check "setting up apt" \
    "$(resumen apt 'Setting up firefox (120.0-1)')" \
    'Setting up firefox'
check "descarga apt" \
    "$(resumen apt 'Get:1 http://deb.debian.org/debian bookworm/main amd64 firefox amd64 120.0-1 [70.0 MB]')" \
    'descargando firefox'
check "upgrading dnf" \
    "$(resumen dnf '  Upgrading        : firefox-120.0-1.fc39.x86_64')" \
    'Upgrading firefox-120.0-1.fc39.x86_64'
check "installing zypper" \
    "$(resumen zypper '(1/3) Installing: firefox-120.0-1.x86_64')" \
    '(1/3) Installing: firefox-120.0-1.x86_64'

printf '=== barras de progreso en vivo ===\n'
stk_progreso_es_barra pacman ' firefox-120.0-1-x86_64 12.3 MiB 5.2 MiB/s 00:10 [#####     ] 62%' && v=si || v=no
check "barra pacman detectada" "$v" "si"
stk_progreso_es_barra pacman '(37/212) upgrading firefox' && v=si || v=no
check "contador no es barra" "$v" "no"
stk_progreso_es_barra apt 'Progress: [ 45%]' && v=si || v=no
check "barra apt detectada" "$v" "si"
check "resumen de barra pacman" \
    "$(resumen pacman ' firefox-120.0-1-x86_64   12.3 MiB  5.2 MiB/s 00:10 [#####     ]  62%')" \
    'firefox-120.0-1-x86_64 62% 5.2 MiB/s'
check "resumen de barra sin porcentaje" \
    "$(resumen pacman ' firefox-120.0-1-x86_64   12.3 MiB  5.2 MiB/s 00:10 [#####     ]')" \
    'firefox-120.0-1-x86_64 5.2 MiB/s'
check "resumen de barra apt" "$(resumen apt 'Progress: [ 45%]')" 'progreso 45%'
check "resumen de barra sin nombre" "$(resumen pacman '[#####     ] 62%')" 'progreso 62%'
check "barra de transaccion detectada" \
    "$(stk_progreso_es_barra pacman '(1/2) upgrading firefox    [####      ]  45%' && echo si)" \
    'si'
check "resumen de barra de transaccion" \
    "$(resumen pacman '(1/2) upgrading firefox                        [####      ]  45%')" \
    '(1/2) upgrading firefox'
check "filtro CR separa lineas" \
    "$(printf 'a\rb\r' | "${STK_FILTRO_CR[@]}")" \
    $'a\nb'

# Filtro completo: las barras intermedias no deben inflar el log.
LOG_PRUEBA="$TMP_TEST/act.log"
EST_PRUEBA="$TMP_TEST/act.estado"
STK_ACT_LOG="$LOG_PRUEBA"
STK_ACT_MODO=resumen
STK_PROGRESO_ARCHIVO="$EST_PRUEBA"
Package=pacman
stk_act_out <<'EOF'
:: Retrieving packages...

 firefox-120.0-1-x86_64 12.3 MiB 5.2 MiB/s 00:10 [#####     ] 10%
 firefox-120.0-1-x86_64 12.3 MiB 5.2 MiB/s 00:10 [##########] 100%
error: boom

EOF
check "barra intermedia no va al log" "$(grep -c '10%' "$LOG_PRUEBA")" "0"
check "barra final va al log" "$(grep -c 'firefox-120.0-1-x86_64 100% 5.2 MiB/s' "$LOG_PRUEBA")" "1"
check "error real va al log" "$(grep -c 'error: boom' "$LOG_PRUEBA")" "1"
check "lineas vacias no van al log" "$(grep -c '^$' "$LOG_PRUEBA")" "0"
check "estado vivo con la barra" "$(cat "$EST_PRUEBA")" \
    'firefox-120.0-1-x86_64 100% 5.2 MiB/s'
STK_ACT_LOG=""
STK_PROGRESO_ARCHIVO=""

printf '=== deteccion de avisos ===\n'
stk_progreso_es_aviso apt 'E: Sub-process /usr/bin/dpkg returned an error code (1)' && v=si || v=no
check "error apt" "$v" "si"
stk_progreso_es_aviso pacman 'error: failed to commit transaction (conflicting files)' && v=si || v=no
check "error pacman" "$v" "si"
stk_progreso_es_aviso pacman '(37/212) upgrading firefox' && v=si || v=no
check "progreso pacman no es aviso" "$v" "no"
stk_progreso_es_aviso apt 'Unpacking firefox (120.0-1)' && v=si || v=no
check "accion apt no es aviso" "$v" "no"

printf '=== formato de duracion ===\n'
check "segundos" "$(stk_formato_duracion 5)" "5s"
check "minutos" "$(stk_formato_duracion 65)" "01:05"
check "horas" "$(stk_formato_duracion 3661)" "1:01:01"

printf '=== estado del gestor y lock de pacman ===\n'
Package=pacman
STK_GESTOR_LOCK_PACMAN="$TMP_TEST/db.lck"
proceso_vivo=1   # 1 = sin proceso (return 1)

stk_gestor_proceso() { return "$proceso_vivo"; }
stk_pacman_proceso() { return "$proceso_vivo"; }

rm -f "$STK_GESTOR_LOCK_PACMAN"
stk_gestor_estado; estado=$?
check "libre sin lock ni proceso" "$estado" "0"

printf 'x' > "$STK_GESTOR_LOCK_PACMAN"
stk_gestor_estado; estado=$?
check "bloqueado con lock huerfano" "$estado" "2"

proceso_vivo=0
stk_gestor_estado; estado=$?
check "ocupado con proceso vivo" "$estado" "1"

proceso_vivo=1
inicio=$(( $(date +%s) - 10 ))
stk_pacman_lock_limpiar_propio true "$inicio"; limpio=$?
[ -e "$STK_GESTOR_LOCK_PACMAN" ] && queda=si || queda=no
check "no retira un lock preexistente" "$limpio" "1"
check "el lock preexistente sigue ahi" "$queda" "si"

proceso_vivo=0
stk_pacman_lock_limpiar_propio false "$inicio"; limpio=$?
[ -e "$STK_GESTOR_LOCK_PACMAN" ] && queda=si || queda=no
check "no retira con proceso vivo" "$limpio" "1"
check "el lock con proceso sigue ahi" "$queda" "si"

proceso_vivo=1
stk_pacman_lock_limpiar_propio false "$(( $(date +%s) + 100 ))"; limpio=$?
[ -e "$STK_GESTOR_LOCK_PACMAN" ] && queda=si || queda=no
check "no retira si el lock es anterior al inicio" "$limpio" "1"
check "el lock ajeno sigue ahi" "$queda" "si"

stk_pacman_lock_limpiar_propio false "$inicio"; limpio=$?
[ -e "$STK_GESTOR_LOCK_PACMAN" ] && queda=si || queda=no
check "retira el lock propio" "$limpio" "0"
check "el lock propio desaparece" "$queda" "no"

printf '=== comando en una sola línea ===\n'
STK_ACT_LOG="$TMP_TEST/cmd.log"
: > "$STK_ACT_LOG"
salida=$(stk_act_cmd "pacman -Syu" pacman -Syu)
stk_limpiar_linea "$salida" salida_limpia
check "comando único pacman" "$salida_limpia" '   $ pacman -Syu'
salida=$(stk_act_cmd "apt upgrade" timeout --kill-after=30s 300 apt-get upgrade -y \
    -o Acquire::http::Timeout=30 -o 'Dpkg::Options::=--force-confold')
stk_limpiar_linea "$salida" salida_limpia
check "comando único apt sin opciones" "$salida_limpia" '   $ apt-get upgrade -y'
check "sin límite de tiempo en pantalla" \
    "$(printf '%s\n' "$salida" | grep -c 'límite de tiempo')" "0"
check "comando exacto en el log" \
    "$(grep -c -- 'timeout --kill-after=30s 300 apt-get upgrade -y -o Acquire::http::Timeout=30 -o Dpkg::Options::=--force-confold' "$STK_ACT_LOG")" "1"
STK_ACT_LOG=""

printf '=== avisos de vigilancia ===\n'
stk_cmd_vigilado() { return 0; }
salida=$(stk_fase_ejecutar AUTO apt-update "apt update" 600 apt-get update -y)
check "sin aviso antes de la fase" \
    "$(printf '%s\n' "$salida" | grep -c 'se cancela tras')" "0"
stk_limpiar_linea "$salida" salida_limpia
check "la fase muestra el comando" "$salida_limpia" '   $ apt-get update -y'
stk_cmd_vigilado() { STK_CMDL_MOTIVO=maximo; return 124; }
salida=$(stk_fase_ejecutar AUTO apt-upgrade "apt upgrade" 600 apt-get upgrade -y)
check "sin aviso aunque se cancele" \
    "$(printf '%s\n' "$salida" | grep -c 'se cancela tras')" "0"
# Se llama sin $(...) para que ACT_MOTIVO persista en el proceso de pruebas.
stk_fase_ejecutar AUTO apt-upgrade "apt upgrade" 600 apt-get upgrade -y >/dev/null
check "motivo de cancelación" "$ACT_MOTIVO" "maximo"
check "texto de cancelación" "$(stk_motivo_cancelacion maximo)" "tiempo máximo (7200s)"

printf '=== paquetes realmente procesados ===\n'
cat > "$TMP_TEST/apt.log" <<'EOF'
Get:1 http://deb.debian.org/debian bookworm/main amd64 firefox amd64 120.0-1 [70.0 MB]
Unpacking firefox (120.0-1) over (119.0-1) ...
Setting up firefox (120.0-1) ...
Unpacking bash (5.2-1) over (5.1-1) ...
Unpacking bash (5.2-1) over (5.1-1) ...
EOF
stk_extraer_paquetes_log apt "$TMP_TEST/apt.log"
check "apt: solo desempaquetados, sin duplicados" "${STK_PKGS_ACT[*]}" "firefox bash"

cat > "$TMP_TEST/pacman.log" <<'EOF'
:: Synchronizing package databases...
(1/3) upgrading firefox
(2/3) installing nano
(3/3) upgrading firefox
EOF
stk_extraer_paquetes_log pacman "$TMP_TEST/pacman.log"
check "pacman: nombres sin versión" "${STK_PKGS_ACT[*]}" "firefox nano"

cat > "$TMP_TEST/dnf.log" <<'EOF'
  Upgrading        : firefox-120.0-1.fc39.x86_64
  Installing       : nano-7.2-1.fc39.x86_64
EOF
stk_extraer_paquetes_log dnf "$TMP_TEST/dnf.log"
check "dnf: nombres normalizados" "${STK_PKGS_ACT[*]}" "firefox nano"

cat > "$TMP_TEST/zypper.log" <<'EOF'
(1/2) Installing: firefox-120.0-1.x86_64
(2/2) Upgrading: nano-7.2-1.x86_64
EOF
stk_extraer_paquetes_log zypper "$TMP_TEST/zypper.log"
check "zypper: nombres normalizados" "${STK_PKGS_ACT[*]}" "firefox nano"

cat > "$TMP_TEST/apk.log" <<'EOF'
Upgrading bash (5.2.26-r0 -> 5.2.37-r0)
Installing nano (7.2-r0)
EOF
stk_extraer_paquetes_log apk "$TMP_TEST/apk.log"
check "apk: nombres" "${STK_PKGS_ACT[*]}" "bash nano"

cat > "$TMP_TEST/flatpak.log" <<'EOF'
Updating org.mozilla.firefox/x86_64/stable to 120.0
Installing org.gnome.gedit/x86_64/stable
EOF
stk_extraer_paquetes_log flatpak "$TMP_TEST/flatpak.log"
check "flatpak: id sin rama" "${STK_PKGS_ACT[*]}" "org.mozilla.firefox org.gnome.gedit"

: > "$TMP_TEST/vacio.log"
stk_extraer_paquetes_log apt "$TMP_TEST/vacio.log"
check "sin cambios: array vacío" "${#STK_PKGS_ACT[@]}" "0"

printf '=== salida localizada y respaldos ===\n'
cat > "$TMP_TEST/pacman_es.log" <<'EOF'
:: Sincronizando bases de datos...
Packages (2) firefox-119.0-1 -> firefox-120.0-1  linux-6.6 -> linux-6.7
(1/2) actualizando firefox
(2/2) actualizando linux
EOF
stk_extraer_paquetes_log pacman "$TMP_TEST/pacman_es.log"
check "pacman en español" "${STK_PKGS_ACT[*]}" "firefox linux"

cat > "$TMP_TEST/pacman_pares.log" <<'EOF'
Packages (2) firefox-119.0-1 -> firefox-120.0-1  nano-7.2 -> nano-7.3
EOF
stk_extraer_paquetes_log pacman "$TMP_TEST/pacman_pares.log"
check "pacman: respaldo Packages ->" "${STK_PKGS_ACT[*]}" "firefox nano"

cat > "$TMP_TEST/apt_es.log" <<'EOF'
Desempaquetando firefox (120.0-1) sobre (119.0-1) ...
Configurando firefox (120.0-1) ...
EOF
stk_extraer_paquetes_log apt "$TMP_TEST/apt_es.log"
check "apt en español" "${STK_PKGS_ACT[*]}" "firefox"

cat > "$TMP_TEST/flatpak_es.log" <<'EOF'
Actualizando 1/2: org.mozilla.firefox/x86_64/stable to 120.0
Instalando org.gnome.gedit/x86_64/stable
EOF
stk_extraer_paquetes_log flatpak "$TMP_TEST/flatpak_es.log"
check "flatpak con contador" "${STK_PKGS_ACT[*]}" "org.mozilla.firefox org.gnome.gedit"

# flatpak >= 1.17 imprime "Updating 1/N:" sueltos y una tabla con los IDs.
cat > "$TMP_TEST/flatpak_fancy.log" <<'EOF'
Looking for updates…
Updating 1/9:
Updating 2/9:
Updating 3/9:

        ID                          Arch    Branch    Op   Remote    Download
 1.     org.mozilla.firefox          x86_64  stable    u    flathub
 2.     org.gnome.gedit              x86_64  stable    u    flathub
 3.     com.spotify.Client           x86_64  stable    u    flathub
EOF
stk_extraer_paquetes_log flatpak "$TMP_TEST/flatpak_fancy.log"
check "flatpak tabla fancy (sin contadores)" \
    "${STK_PKGS_ACT[*]}" "org.mozilla.firefox org.gnome.gedit com.spotify.Client"

stk_log_tiene_cambios "$TMP_TEST/pacman_es.log" && v=si || v=no
check "detecta cambios mencionados en el log" "$v" "si"
stk_log_tiene_cambios "$TMP_TEST/vacio.log" && v=si || v=no
check "log vacío sin cambios" "$v" "no"

printf '=== incidencias: solo errores reales ===\n'
ACT_INCIDENCIAS=()
Package=pacman
cat > "$TMP_TEST/incidencias.log" <<'EOF'
[STK] CMD: pacman -Syu --noconfirm --color never
             lib32-glibc-2.44+r95+ga19add984c22-1  python-filelock-4.2.2-1
      python-filelock-4.2.2-1-any
      python-filelock-...   325,4 KiB  1247 KiB/s 00:00 [######################] 100%
      (5/5) actualizando python-filelock
error: failed to commit transaction (conflicting files)
warning: foo se omitió
EOF
stk_extraer_incidencias "$TMP_TEST/incidencias.log"
check "solo avisos reales" "${#ACT_INCIDENCIAS[@]}" "2"
check "filelock no cuenta como incidencia" \
    "$(printf '%s\n' "${ACT_INCIDENCIAS[*]}" | grep -c 'filelock')" "0"
check "error real conservado" "${ACT_INCIDENCIAS[0]}" \
    "error: failed to commit transaction (conflicting files)"
check "aviso real conservado" "${ACT_INCIDENCIAS[1]}" "warning: foo se omitió"

echo ""
if [ "$falla" -eq 0 ]; then
    echo "RESULTADO: OK"
    exit 0
fi
echo "RESULTADO: $falla fallo(s)"
exit 1
