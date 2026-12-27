#!/bin/bash
# ==============================================================================
# tests/repair4me.sh - invariantes de REPAIR4ME (verificación y reparación)
# ==============================================================================
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
source "$DIR/repair4me.sh" >/dev/null 2>&1

falla=0
check() {
    if [ "$2" = "$3" ]; then
        printf '  OK   %s\n' "$1"
    else
        printf '  FAIL %s: esperado [%s], obtenido [%s]\n' "$1" "$3" "$2"
        falla=1
    fi
}

printf '=== informe legible ===\n'
norm=$(normalizar_lineas \
    'glslang: 53 archivos totaleadvertencia: java-runtime-common: /usr/lib/jvm/default (la ruta del enlace simbólico no concuerda)')
n=$(printf '%s\n' "$norm" | grep -c '^advertencia:' || true)
check "separa advertencias pegadas" "$n" "1"
errores_reales=$(printf '%s\n' "$norm" | grep -cE '^error:' || true)
check "nombre de paquete no cuenta como error" "$errores_reales" "0"
aviso_benigno 'advertencia: java-runtime-common: /usr/lib/jvm/default (la ruta del enlace simbólico no concuerda)' && b=si || b=no
check "aviso de enlace es benigno" "$b" "si"
aviso_benigno 'advertencia: libvlc: /usr/lib/vlc/plugins/plugins.dat (las sumas de verificación de SHA256 no concuerdan)' && b=si || b=no
check "cache generada es benigna" "$b" "si"
aviso_benigno 'advertencia: electron43: /usr/lib/electron43/icudtl.dat (No existe el fichero o el directorio)' && b=si || b=no
check "fichero ausente no es benigno" "$b" "no"

printf '=== verificacion y remediacion guiada ===\n'
es_verificador 'pacman -Qkk' && v=si || v=no
check "pacman -Qkk es verificador" "$v" "si"
es_verificador 'rpm --rebuilddb' && v=si || v=no
check "rpm --rebuilddb no es verificador" "$v" "no"
paquetes=$(extraer_paquetes_pacman \
    'advertencia: electron43: /usr/lib/electron43/electron (las sumas de verificación de SHA256 no concuerdan)
advertencia: electron43: /usr/lib/electron43/icudtl.dat (No existe el fichero o el directorio)
advertencia: java-runtime-common: /usr/lib/jvm/default (la ruta del enlace simbólico no concuerda)')
check "extraer paquetes pacman sin duplicados" "$paquetes" "electron43"
paquetes=$(extraer_paquetes_pacman \
    'advertencia: java-runtime-common: /usr/lib/jvm/default (la ruta del enlace simbólico no concuerda)')
check "avisos de enlaces no generan reinstalacion" "$paquetes" ""
paquetes=$(extraer_paquetes_pacman \
    'advertencia: libvlc: /usr/lib/vlc/plugins/plugins.dat (las sumas de verificación de SHA256 no concuerdan)')
check "cache generada no genera reinstalacion" "$paquetes" ""
cmd=$(comando_remediacion pacman "electron43")
check "remediacion pacman" "$cmd" "pacman -S --noconfirm electron43"
cmd=$(comando_remediacion dnf "bash coreutils")
check "remediacion dnf" "$cmd" "dnf -y reinstall bash coreutils"
cmd=$(comando_remediacion apt "bash")
check "remediacion apt" "$cmd" "apt-get install --reinstall -y bash"

es_verificador 'dpkg -V' && v=si || v=no
check "dpkg -V es verificador" "$v" "si"
reparaciones_de apt | grep -q 'dpkg -V' && v=si || v=no
check "apt incluye verificacion de archivos" "$v" "si"
reparaciones_de dnf | grep -q 'rpm -Va --quiet' && v=si || v=no
check "dnf incluye verificacion de archivos" "$v" "si"
reparaciones_de zypper | grep -q 'rpm -Va --quiet' && v=si || v=no
check "zypper incluye verificacion de archivos" "$v" "si"
reparaciones_de apk | grep -q 'apk audit' && v=si || v=no
check "apk incluye auditoria" "$v" "si"

dpkg() { printf 'bash: /usr/bin/bash\n'; }
paquetes=$(extraer_paquetes_deb '??5?????? c /usr/bin/bash')
check "extraer paquetes deb" "$paquetes" "bash"

entradas=$(extraer_db_pacman_danada \
    'error: no se pudo abrir /var/lib/pacman/local/electron43-43.8.9-1/files')
check "extraer DB local pacman danada" "$entradas" "electron43-43.8.9-1"
paquetes=$(paquetes_desde_dirs_pacman electron43-43.8.9-1)
check "paquete desde entrada local" "$paquetes" "electron43"

confirmar() { return 1; }
ejecutar_paso() { printf 'EJECUTADO\n'; }
salida_remed=$(ofrecer_remediacion pacman 'advertencia: electron43: x' 2>&1)
case "$salida_remed" in *EJECUTADO*) executa=si ;; *) executa=no ;; esac
check "remediacion rechazada no se ejecuta" "$executa" "no"

printf '=== limpieza de temporales de pacman ===\n'
TMP_CACHE=$(mktemp -d /tmp/opencode/repair4me_cache.XXXXXX)
mkdir -p "$TMP_CACHE/download-AbCdEf" "$TMP_CACHE/download-123456"
cache_dir_pacman() { printf '%s' "$TMP_CACHE"; }
pacman_activo() { return 1; }
confirmar() { return 1; }
salida_limp=$(ofrecer_limpieza_cache_pacman 2>&1)
[ -d "$TMP_CACHE/download-AbCdEf" ] && quedan=si || quedan=no
check "rechazo no borra temporales" "$quedan" "si"

# Con pacman o lock activo no se toca nada, aunque se haya confirmado.
mkdir -p "$TMP_CACHE/download-ZzYyXx"
pacman_activo() { return 0; }
confirmar() { return 0; }
salida_limp=$(ofrecer_limpieza_cache_pacman 2>&1)
[ -d "$TMP_CACHE/download-ZzYyXx" ] && quedan=si || quedan=no
check "con pacman activo no borra" "$quedan" "si"
case "$salida_limp" in *'pacman/lock activo'*) p=si ;; *) p=no ;; esac
check "avisa de gestor activo" "$p" "si"

pacman_activo() { return 1; }
salida_limp=$(ofrecer_limpieza_cache_pacman 2>&1)
[ -d "$TMP_CACHE/download-AbCdEf" ] && quedan=si || quedan=no
check "confirmacion borra temporales" "$quedan" "no"
case "$salida_limp" in *'Temporales retirados: 3'*) p=si ;; *) p=no ;; esac
check "informa temporales retirados" "$p" "si"
rm -rf "$TMP_CACHE"

printf '=== verificaciones sin confirmacion ===\n'
stk_limpiar() { :; }
stk_header() { :; }
confirmar() { printf 'CONFIRMADO\n'; return 1; }
ejecutar_paso() { printf 'PASO:%s\n' "$3"; PASO_RC=0; PASO_SALIDA=''; }
salida_repar=$(reparar_gestor pacman 2>&1)
case "$salida_repar" in *CONFIRMADO*) p=si ;; *) p=no ;; esac
check "verificacion no pide confirmacion" "$p" "no"
case "$salida_repar" in *'pacman -Qkk'*) p=si ;; *) p=no ;; esac
check "verificacion se ejecuta" "$p" "si"

printf '=== avisos benignos: indicaciones y correccion ===\n'
salida_avisos='advertencia: java-runtime-common: /usr/lib/jvm/default (la ruta del enlace simbólico no concuerda)
advertencia: libutempter: /usr/lib/utempter/utempter (el identificador de grupo -GID- no concuerda)
advertencia: libutempter: /usr/lib/utempter/utempter (los permisos no concuerdan)
advertencia: systemd: /var/log/journal (el identificador de grupo -GID- no concuerda)
advertencia: libvlc: /usr/lib/vlc/plugins/plugins.dat (las sumas de verificación de SHA256 no concuerdan)'
rutas=$(rutas_avisos_permisos "$salida_avisos" | tr '\n' ' ')
check "rutas de permisos extraidas" "$rutas" "/usr/lib/utempter/utempter /var/log/journal "

(
    pacman() { [ "$1" = -Qoq ] && printf 'libutempter'; }
    stat() { printf '2755 root:utmp'; }
    esperados_pacman() { printf '2711 root/root'; }
    confirmar() { return 1; }
    out=$(indicaciones_avisos_benignos "$salida_avisos" 2>&1)
    case "$out" in *'archlinux-java status'*) p=si ;; *) p=no ;; esac
    check "indicacion de Java" "$p" "si"
    case "$out" in *'NO lo devuelvas a root:root'*) p=si ;; *) p=no ;; esac
    check "journal no se revierte" "$p" "si"
    case "$out" in *"actual '2755 root:utmp', paquete '2711 root:root'"*) p=si ;; *) p=no ;; esac
    check "indicacion con valores actual y esperado" "$p" "si"
    exit "$falla"
)
[ $? -eq 0 ] || falla=1

(
    pacman() { [ "$1" = -Qoq ] && printf 'libutempter'; }
    stat() { printf '2755 root:utmp'; }
    esperados_pacman() { printf '2711 root/root'; }
    confirmar() { return 0; }
    chown() { printf 'CHOWN:%s:%s\n' "$1" "$2"; }
    chmod() { printf 'CHMOD:%s:%s\n' "$1" "$2"; }
    out=$(ofrecer_correccion_avisos_pacman "$salida_avisos" 2>&1)
    case "$out" in *'CHOWN:root:root'*) p=si ;; *) p=no ;; esac
    check "correccion aplica chown" "$p" "si"
    case "$out" in *'CHMOD:2711'*) p=si ;; *) p=no ;; esac
    check "correccion aplica chmod" "$p" "si"
    case "$out" in *'Corrección posible: /var/log/journal'*) p=si ;; *) p=no ;; esac
    check "journal nunca se corrige" "$p" "no"
    exit "$falla"
)
[ $? -eq 0 ] || falla=1

printf '=== menu guiado de conflictos de archivos ===\n'
salida_conflicto='error: no se pudo realizar la operación (archivos en conflicto)
electron43: /usr/bin/electron43 existe en el sistema de archivos
electron43: /usr/lib/electron43/LICENSE existe en el sistema de archivos
electron43: /usr/lib/electron43/electron existe en el sistema de archivos'
pares=$(printf '%s\n' "$salida_conflicto" | rutas_conflicto_pacman)
check "extrae pares paquete|ruta" "$(printf '%s\n' "$pares" | wc -l)" "3"
check "extrae ruta exacta" "$(printf '%s\n' "$pares" | head -n 1)" "electron43|/usr/bin/electron43"
pares_ing=$(printf 'error: foo: /opt/a exists in filesystem\nfoo: /opt/b exists in filesystem\n' | rutas_conflicto_pacman)
check "acepta ingles y formato agrupado" "$(printf '%s\n' "$pares_ing" | wc -l)" "2"

(
    pacman() { [ "$1" = -Qoq ] && printf 'electron43'; }
    check "ruta propia del paquete" "$(clasificar_conflicto_pacman /usr/bin/electron43 electron43)" "propio:electron43"
    pacman() { [ "$1" = -Qoq ] && printf 'otro-pkg'; }
    check "ruta de otro paquete" "$(clasificar_conflicto_pacman /usr/bin/electron43 electron43)" "ajeno:otro-pkg"
    pacman() { return 1; }
    check "ruta huerfana" "$(clasificar_conflicto_pacman /usr/bin/electron43 electron43)" "huerfana"
    exit "$falla"
)
[ $? -eq 0 ] || falla=1

TMP_CONF=$(mktemp -d /tmp/opencode/repair4me_conf.XXXXXX)
mkdir -p "$TMP_CONF/orig/usr/bin" "$TMP_CONF/backup"
printf 'binario' > "$TMP_CONF/orig/usr/bin/electron43"
backup_conflictos_pacman "$TMP_CONF/backup" "$TMP_CONF/orig/usr/bin/electron43" >/dev/null 2>&1
[ -f "$TMP_CONF/backup$TMP_CONF/orig/usr/bin/electron43" ] && b=si || b=no
check "backup verifica y conserva jerarquia" "$b" "si"
rm -rf "$TMP_CONF"

(
    TMP_CONF=$(mktemp -d /tmp/opencode/repair4me_menu.XXXXXX)
    mkdir -p "$TMP_CONF/orig/usr/bin" "$TMP_CONF/orig/usr/lib/electron43" \
             "$TMP_CONF/backup" "$TMP_CONF/reportes" "$TMP_CONF/tmp"
    printf 'bin' > "$TMP_CONF/orig/usr/bin/electron43"
    printf 'lib' > "$TMP_CONF/orig/usr/lib/electron43/electron"
    REPORT_DIR="$TMP_CONF/reportes"
    BACKUP_BASE_CONFLICTOS="$TMP_CONF/backup"
    TMPDIR="$TMP_CONF/tmp"
    LOG_FILE="$TMP_CONF/stk.log"
    unset ACT_LOG_DETALLE
    CONFLICTO_SIN_PTY=true
    timeout() { shift 3; "$@"; }
    stdbuf() { while [ "$1" != "--" ]; do shift; done; shift; "$@"; }
    pacman_activo() { return 1; }
    ejecutar_paso() { printf 'PASO:%s\n' "$3"; PASO_RC=0; PASO_ACCIONABLE=0; }
    pacman() {
        if [ "$1" = -Qoq ]; then
            case "${MOCK_DUENO:-}" in
                propio) printf 'electron43'; return 0 ;;
                ajeno)  printf 'otro-pkg'; return 0 ;;
                *)      return 1 ;;
            esac
        fi
        printf 'SALIDA_EN_VIVO:%s\n' "$*"
        return "${MOCK_RC:-0}"
    }
    stk_fzf_menu() {
        case "$1" in
            *Origen*) printf '1. \xf0\x9f\x93\x84 Usar el conflicto detectado en %s\n' "$TMPDIR/stk-actualizacion-detalle.log" ;;
            *)        printf '1. Reinstalar\n' ;;
        esac
    }
    salida_conflicto="electron43: $TMP_CONF/orig/usr/bin/electron43 existe en el sistema de archivos
electron43: $TMP_CONF/orig/usr/lib/electron43/electron existe en el sistema de archivos"
    printf '%s\n' "$salida_conflicto" > "$TMPDIR/stk-actualizacion-detalle.log"
    check "detecta conflicto del ultimo intento" "$(conflicto_desde_ultimo_log)" "$TMPDIR/stk-actualizacion-detalle.log"

    # 1) Aviso de peligro rechazado: no se ejecuta nada.
    confirmar() { [ "$1" = "¿Has leído el aviso y deseas continuar?" ] && return 1; return 0; }
    MOCK_DUENO=""
    out=$(menu_conflictos_archivos "$salida_conflicto" 2>&1)
    case "$out" in *SALIDA_EN_VIVO*) p=si ;; *) p=no ;; esac
    check "aviso de peligro rechazado no ejecuta" "$p" "no"

    # 2) Ruta de otro paquete: se bloquea antes del backup.
    confirmar() { return 0; }
    MOCK_DUENO="ajeno"
    out=$(menu_conflictos_archivos "$salida_conflicto" 2>&1)
    case "$out" in *'pertenecen a otros paquetes'*) p=si ;; *) p=no ;; esac
    check "ruta ajena bloquea la resolucion" "$p" "si"
    [ -z "$(ls -A "$TMP_CONF/backup")" ] && b=si || b=no
    check "ruta ajena no crea backup" "$b" "si"

    # 3) Flujo correcto: deteccion automatica, salida en directo, overwrite
    #    exacto y borrado del backup tras exito.
    MOCK_DUENO=""
    MOCK_RC=0
    out=$(menu_conflictos_archivos 2>&1)
    case "$out" in *'Usando la salida del último intento'*) p=si ;; *) p=no ;; esac
    check "usa la salida detectada del ultimo intento" "$p" "si"
    case "$out" in *'SALIDA_EN_VIVO:-S --noconfirm --color never'*"--overwrite $TMP_CONF/orig/usr/bin/electron43"*) p=si ;; *) p=no ;; esac
    check "muestra salida en vivo y overwrite exacto" "$p" "si"
    [ -n "$(find "$TMP_CONF/reportes" -name 'pacman_conflictos_*.log' -print -quit)" ] && b=si || b=no
    check "guarda informe de la transaccion" "$b" "si"
    case "$out" in *'Copia de seguridad eliminada'*) p=si ;; *) p=no ;; esac
    check "pregunta borrar backup y lo elimina" "$p" "si"

    # 4) Si se rechaza borrar, el backup se conserva.
    confirmar() {
        case "$1" in *'¿Borrar ahora la copia de seguridad'*) return 1 ;; *) return 0 ;; esac
    }
    out=$(menu_conflictos_archivos "$salida_conflicto" 2>&1)
    [ -n "$(ls -A "$TMP_CONF/backup")" ] && b=si || b=no
    check "rechazar borrado conserva el backup" "$b" "si"
    case "$out" in *'Copia de seguridad conservada'*) p=si ;; *) p=no ;; esac
    check "informa de backup conservado" "$p" "si"
    rm -rf "$TMP_CONF"
    exit "$falla"
)
[ $? -eq 0 ] || falla=1

printf '\nResultado: %s\n' "$([ "$falla" -eq 0 ] && echo OK || echo FALLIDO)"
exit "$falla"