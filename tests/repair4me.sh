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

printf '\nResultado: %s\n' "$([ "$falla" -eq 0 ] && echo OK || echo FALLIDO)"
exit "$falla"