#!/bin/bash
# ==============================================================================
# tests/unlock4me.sh - invariantes de seguridad del desbloqueo guiado
# ==============================================================================
# No necesita root ni gestores bloqueados: sustituye el escaneo por datos
# sintéticos y comprueba que UNLOCK4ME se niega a actuar cuando no debe.
# ==============================================================================

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
source "$DIR/unlock4me.sh" >/dev/null 2>&1

falla=0
check() {
    if [ "$2" = "$3" ]; then
        printf '  OK   %s\n' "$1"
    else
        printf '  FAIL %s: esperado [%s], obtenido [%s]\n' "$1" "$3" "$2"
        falla=1
    fi
}

LOCK_TMP=$(mktemp 2>/dev/null || printf '/tmp/stk_unlock_test_lock')
trap 'rm -f "$LOCK_TMP"' EXIT

printf '=== mapa multi-distro ===\n'
for g in apt dnf rpm pacman zypper apk rpm-ostree; do
    [ -n "$(reparaciones_de "$g")" ] && printf '  OK   reparaciones: %s\n' "$g" || {
        printf '  FAIL sin reparaciones: %s\n' "$g"; falla=1
    }
done

printf '=== bloqueo activo ===\n'
escanear_procesos() {
    PROC_PID=(1001); PROC_USUARIO=(root); PROC_ESTADO=(S); PROC_TIEMPO=(00:05)
    PROC_GESTOR=(apt); PROC_COMANDO=(apt-get install foo); PROC_MATABLE=(true)
}
escanear_locks() {
    LOCK_RUTA=("$LOCK_TMP"); LOCK_GESTOR=(apt); LOCK_POSEEDOR=(1001)
    LOCK_FECHA=(2026-11-29)
}
escanear_procesos; escanear_locks; calcular_veredicto
check "veredicto activo" "$DIAG_ESTADO" "activo"
hay_vivo_del_gestor apt && vivo=si || vivo=no
check "proceso vivo del gestor" "$vivo" "si"
retirar_locks >/dev/null 2>&1
check "lock conservado con PID vivo" \
      "$([ -e "$LOCK_TMP" ] && echo conservado || echo borrado)" "conservado"

printf '=== proceso en estado D ===\n'
escanear_procesos() {
    PROC_PID=(1002); PROC_USUARIO=(root); PROC_ESTADO=(D); PROC_TIEMPO=(01:00)
    PROC_GESTOR=(apt); PROC_COMANDO=(dpkg); PROC_MATABLE=(false)
}
escanear_procesos; calcular_veredicto
check "veredicto riesgo D" "$DIAG_ESTADO" "riesgo_d"
enviar_senal KILL 2>&1 | grep -q "No hay procesos susceptibles" && \
    printf '  OK   KILL no propuesto en estado D\n' || {
    printf '  FAIL KILL propuesto en estado D\n'; falla=1
}

printf '=== lock huerfano sin TTY ===\n'
escanear_procesos() {
    PROC_PID=(); PROC_USUARIO=(); PROC_ESTADO=(); PROC_TIEMPO=()
    PROC_GESTOR=(); PROC_COMANDO=(); PROC_MATABLE=()
}
escanear_locks() {
    LOCK_RUTA=("$LOCK_TMP"); LOCK_GESTOR=(apt); LOCK_POSEEDOR=(-)
    LOCK_FECHA=(2026-11-29)
}
escanear_procesos; escanear_locks; calcular_veredicto
check "veredicto lock huerfano" "$DIAG_ESTADO" "lock_huerfano"
retirar_locks >/dev/null 2>&1
check "sin confirmacion no se borra" \
      "$([ -e "$LOCK_TMP" ] && echo conservado || echo borrado)" "conservado"

printf '=== sin bloqueo ===\n'
escanear_locks() { LOCK_RUTA=(); LOCK_GESTOR=(); LOCK_POSEEDOR=(); LOCK_FECHA=(); }
escanear_procesos; escanear_locks; calcular_veredicto
check "veredicto libre" "$DIAG_ESTADO" "libre"

printf '=== verificacion y remediacion guiada ===\n'
es_verificador 'pacman -Qkk' && v=si || v=no
check "pacman -Qkk es verificador" "$v" "si"
es_verificador 'rpm --rebuilddb' && v=si || v=no
check "rpm --rebuilddb no es verificador" "$v" "no"
paquetes=$(extraer_paquetes_pacman 'advertencia: electron43: x
advertencia: electron43: y')
check "extraer paquetes pacman sin duplicados" "$paquetes" "electron43"
cmd=$(comando_remediacion pacman "electron43")
check "remediacion pacman" "$cmd" "pacman -S electron43"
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

confirmar() { return 1; }
ejecutar_paso() { printf 'EJECUTADO\n'; }
salida_remed=$(ofrecer_remediacion pacman 'advertencia: electron43: x' 2>&1)
case "$salida_remed" in *EJECUTADO*) executa=si ;; *) executa=no ;; esac
check "remediacion rechazada no se ejecuta" "$executa" "no"

printf '\nResultado: %s\n' "$([ "$falla" -eq 0 ] && echo OK || echo FALLIDO)"
exit "$falla"
