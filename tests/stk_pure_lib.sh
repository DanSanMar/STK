#!/bin/bash
# ==============================================================================
# tests/stk_pure_lib.sh - caracterización de funciones puras/aislables de stk.sh
# No necesita root ni modifica el sistema. Carga solo definiciones (sin bootstrap).
# Uso: bash tests/stk_pure_lib.sh
# ==============================================================================
set -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
TMP_TEST=$(mktemp -d /tmp/opencode/stk-pure-test.XXXXXX)
trap 'rm -rf "$TMP_TEST"' EXIT

# Cargar definiciones de stk.sh sin ejecutar el arranque (que empieza en
# la comprobación de sudo). Se preserva SCRIPT_DIR real para que stk.sh
# encuentre sus librerías.
awk '/^# --- COMPROBACIÓN DE SUDO ---/{exit} {print}' "$DIR/stk.sh" \
    | sed "s|^SCRIPT_DIR=.*|SCRIPT_DIR=\"$DIR\"|" > "$TMP_TEST/stk_defs.sh"

# Entorno mínimo controlado para el source.
export TMPDIR=/tmp/opencode
set +u
# shellcheck source=/dev/null
source "$TMP_TEST/stk_defs.sh" >/dev/null 2>&1
source_rc=$?
set -o pipefail
# El source instala un trap EXIT propio; restauramos el del test.
trap 'rm -rf "$TMP_TEST"' EXIT
if [ "$source_rc" -ne 0 ]; then
    printf '  FAIL no se pudo cargar definiciones de stk.sh (rc=%s)\n' "$source_rc"
    exit 1
fi

pass=0
fail=0
ok() {
    printf '  OK   %s\n' "$1"
    pass=$((pass + 1))
}
ko() {
    printf '  FAIL %s: esperado [%s], obtenido [%s]\n' "$1" "$3" "$2"
    fail=$((fail + 1))
}
check() {
    if [ "$2" = "$3" ]; then ok "$1"; else ko "$1" "$2" "$3"; fi
}

printf '=== tipo_interfaz / prioridad_interfaz ===\n'
check "loopback"         "$(tipo_interfaz lo)"          "Loopback"
check "wifi wl*"         "$(tipo_interfaz wlan0)"       "Wi-Fi"
check "ethernet en*"     "$(tipo_interfaz enp3s0)"      "Ethernet"
check "ethernet eth*"    "$(tipo_interfaz eth0)"        "Ethernet"
check "virtual docker"   "$(tipo_interfaz docker0)"     "Virtual"
check "virtual veth"     "$(tipo_interfaz veth123)"     "Virtual"
check "vpn tun"          "$(tipo_interfaz tun0)"        "VPN"
check "vpn wg"           "$(tipo_interfaz wg0)"         "VPN"
check "vpn tailscale"    "$(tipo_interfaz tailscale0)"  "VPN"
check "desconocida"      "$(tipo_interfaz foo0)"        "Red"
check "prio ethernet"    "$(prioridad_interfaz eth0)"   "0"
check "prio wifi"        "$(prioridad_interfaz wlan0)"  "0"
check "prio vpn"         "$(prioridad_interfaz tun0)"   "1"
check "prio red"         "$(prioridad_interfaz foo0)"   "2"
check "prio virtual"     "$(prioridad_interfaz docker0)" "3"

printf '=== formato_bytes ===\n'
check "bytes"    "$(formato_bytes 512)"        "512 B"
check "kb"       "$(formato_bytes 1536)"       "1.5 KB"
check "mb"       "$(formato_bytes 1572864)"    "1.5 MB"
check "gb"       "$(formato_bytes 1610612736)" "1.50 GB"
check "cero"     "$(formato_bytes 0)"          "0 B"
check "vacio"    "$(formato_bytes '')"         "0 B"
check "no num"   "$(formato_bytes abc)"        "0 B"

printf '=== get_package_name (matriz por gestor) ===\n'
Package=apt
check "apt fzf"      "$(get_package_name fzf)"      "fzf"
check "apt xsltproc" "$(get_package_name xsltproc)" "xsltproc"
check "apt crontab"  "$(get_package_name crontab)"  "cron"
check "apt host"     "$(get_package_name host)"     "bind9-dnsutils"
check "apt tput"     "$(get_package_name tput)"     "ncurses-bin"
check "apt free"     "$(get_package_name free)"     "procps"
check "apt hostname" "$(get_package_name hostname)" "hostname"
check "apt js"       "$(get_package_name js)"       "nodejs"
check "apt otro"     "$(get_package_name jq)"       "jq"

Package=pacman
check "pacman xsltproc" "$(get_package_name xsltproc)" "libxslt"
check "pacman crontab"  "$(get_package_name crontab)"  "cronie"
check "pacman host"     "$(get_package_name host)"     "bind"
check "pacman tput"     "$(get_package_name tput)"     "ncurses"
check "pacman free"     "$(get_package_name free)"     "procps-ng"
check "pacman hostname" "$(get_package_name hostname)" "inetutils"
check "pacman js"       "$(get_package_name js)"       "js128"

Package=dnf
check "dnf xsltproc" "$(get_package_name xsltproc)" "libxslt"
check "dnf crontab"  "$(get_package_name crontab)"  "cronie"
check "dnf host"     "$(get_package_name host)"     "bind-utils"
check "dnf tput"     "$(get_package_name tput)"     "ncurses"
check "dnf free"     "$(get_package_name free)"     "procps-ng"
check "dnf hostname" "$(get_package_name hostname)" "hostname"
check "dnf js"       "$(get_package_name js)"       "nodejs"

Package=zypper
check "zypper xsltproc" "$(get_package_name xsltproc)" "libxslt-tools"
check "zypper crontab"  "$(get_package_name crontab)"  "cronie"
check "zypper host"     "$(get_package_name host)"     "bind-utils"
check "zypper tput"     "$(get_package_name tput)"     "ncurses-utils"
check "zypper free"     "$(get_package_name free)"     "procps"
check "zypper hostname" "$(get_package_name hostname)" "hostname"
check "zypper js"       "$(get_package_name js)"       "nodejs"

printf '=== check_dependencies (con stubs) ===\n'
STUB="$TMP_TEST/bin"
mkdir -p "$STUB"
# utilidades base necesarias para las funciones bajo prueba
for util in awk sed grep wc tr head tail sort cut cat printf uname rm mkdir chmod ln cp mv touch sleep; do
    p=$(command -v "$util" 2>/dev/null || true)
    [ -n "$p" ] && ln -sf "$p" "$STUB/$util"
done
for cmd in fzf xsltproc host tput free curl wget tar hostname jq rsync crontab js; do
    rm -f "$STUB/$cmd"
    printf '#!/bin/sh\nexit 0\n' > "$STUB/$cmd"
    chmod +x "$STUB/$cmd"
done
PATH="$STUB"
dependencies=(fzf xsltproc host tput free curl wget tar hostname js jq rsync crontab)
missing_tools=()
check_dependencies
check "sin faltantes con stubs" "${#missing_tools[@]}" "0"

rm -f "$STUB/js" "$STUB/jq"
missing_tools=()
check_dependencies
check "faltan 2" "${#missing_tools[@]}" "2"
check "falta js" "${missing_tools[0]}" "js"
check "falta jq" "${missing_tools[1]}" "jq"

printf '=== comprobar_salida_internet (con stubs) ===\n'
# Caso 1: nc responde (TCP DNS)
cat > "$STUB/nc" <<'SH'
#!/bin/sh
exit 0
SH
chmod +x "$STUB/nc"
SALIDA_RED="" ; SALIDA_RED_LATENCIA=""
if comprobar_salida_internet; then rc=0; else rc=1; fi
check "nc ok rc" "$rc" "0"
check "nc ok red" "$SALIDA_RED" "1.1.1.1:53"

# Caso 2: nc falla, ping ok con latencia
cat > "$STUB/nc" <<'SH'
#!/bin/sh
exit 1
SH
cat > "$STUB/ping" <<'SH'
#!/bin/sh
echo "PING 8.8.8.8: 56 data bytes"
echo "64 bytes from 8.8.8.8: icmp_seq=0 ttl=117 time=12.3 ms"
exit 0
SH
chmod +x "$STUB/nc" "$STUB/ping"
SALIDA_RED="" ; SALIDA_RED_LATENCIA=""
if comprobar_salida_internet; then rc=0; else rc=1; fi
check "ping ok rc" "$rc" "0"
check "ping ok red" "$SALIDA_RED" "8.8.8.8"
check "ping latencia" "$SALIDA_RED_LATENCIA" "12.3"

# Caso 3: nc/ping fallan, curl http ok
cat > "$STUB/ping" <<'SH'
#!/bin/sh
exit 1
SH
cat > "$STUB/curl" <<'SH'
#!/bin/sh
exit 0
SH
chmod +x "$STUB/ping" "$STUB/curl"
SALIDA_RED="" ; SALIDA_RED_LATENCIA=""
if comprobar_salida_internet; then rc=0; else rc=1; fi
check "http ok rc" "$rc" "0"
check "http ok red" "$SALIDA_RED" "HTTP"

# Caso 4: todo falla
cat > "$STUB/curl" <<'SH'
#!/bin/sh
exit 1
SH
chmod +x "$STUB/curl"
SALIDA_RED="" ; SALIDA_RED_LATENCIA=""
if comprobar_salida_internet; then rc=0; else rc=1; fi
check "sin red rc" "$rc" "1"
check "sin red vacia" "$SALIDA_RED" ""

printf '=== comprobar_firewall (con stubs) ===\n'
# limpiar stubs de firewall para controlar el escenario
rm -f "$STUB/nft" "$STUB/iptables" "$STUB/ufw" "$STUB/firewall-cmd"

# nft con reglas
cat > "$STUB/nft" <<'SH'
#!/bin/sh
if [ "$1" = "list" ]; then echo "table inet filter"; echo "chain input"; fi
exit 0
SH
chmod +x "$STUB/nft"
if comprobar_firewall; then rc=0; else rc=1; fi
check "nft con reglas" "$rc" "0"

# nft vacío, iptables con regla
cat > "$STUB/nft" <<'SH'
#!/bin/sh
exit 0
SH
cat > "$STUB/iptables" <<'SH'
#!/bin/sh
echo "-P INPUT ACCEPT"
echo "-A INPUT -m conntrack --ctstate ESTABLISHED -j ACCEPT"
exit 0
SH
chmod +x "$STUB/nft" "$STUB/iptables"
if comprobar_firewall; then rc=0; else rc=1; fi
check "iptables con reglas" "$rc" "0"

# sin ningún firewall activo
cat > "$STUB/iptables" <<'SH'
#!/bin/sh
echo "-P INPUT ACCEPT"
exit 0
SH
chmod +x "$STUB/iptables"
if comprobar_firewall; then rc=0; else rc=1; fi
check "sin firewall" "$rc" "1"

# ufw activo (el código busca "status: active" en minúsculas, comportamiento actual)
rm -f "$STUB/nft" "$STUB/iptables"
cat > "$STUB/ufw" <<'SH'
#!/bin/sh
echo "status: active"
exit 0
SH
chmod +x "$STUB/ufw"
if comprobar_firewall; then rc=0; else rc=1; fi
check "ufw activo" "$rc" "0"

printf '=== install_tools (ruta tradicional, con stubs) ===\n'
LOG_FILE="$TMP_TEST/test.log"
: > "$LOG_FILE"
INSTLOG="$TMP_TEST/install.log"
: > "$INSTLOG"
export INSTLOG

# Stub apt: registra invocaciones; falla solo en paquetes cuyo nombre contenga "FAILPKG"
cat > "$STUB/apt" <<SH
#!/bin/sh
echo "apt \$*" >> "$INSTLOG"
for a in "\$@"; do
    case "\$a" in *FAILPKG*) exit 1 ;; esac
done
exit 0
SH
# Stub dnf/zypper/systemctl básicos
for cmd in dnf zypper systemctl; do
    cat > "$STUB/$cmd" <<SH
#!/bin/sh
echo "$cmd \$*" >> "$INSTLOG"
exit 0
SH
done
# pacman: registra y falla solo en FAILPKG
cat > "$STUB/pacman" <<SH
#!/bin/sh
echo "pacman \$*" >> "$INSTLOG"
for a in "\$@"; do
    case "\$a" in *FAILPKG*) exit 1 ;; esac
done
exit 0
SH
chmod +x "$STUB/apt" "$STUB/dnf" "$STUB/pacman" "$STUB/zypper" "$STUB/systemctl"

# Caso 1: apt éxito (incluye mapeo host->bind9-dnsutils y activación cron)
Package=apt; IMMUTABLE=false
: > "$INSTLOG"
if install_tools fzf host crontab >/dev/null 2>&1; then rc=0; else rc=1; fi
check "apt exito rc" "$rc" "0"
grep -q "apt update -y" "$INSTLOG" && v=si || v=no; check "apt refresca repos" "$v" "si"
grep -q "apt install -y fzf" "$INSTLOG" && v=si || v=no; check "apt instala fzf" "$v" "si"
grep -q "apt install -y bind9-dnsutils" "$INSTLOG" && v=si || v=no; check "apt mapea host->bind9-dnsutils" "$v" "si"
grep -q "apt install -y cron" "$INSTLOG" && v=si || v=no; check "apt instala cron" "$v" "si"
grep -q "systemctl enable --now cron" "$INSTLOG" && v=si || v=no; check "apt habilita cron" "$v" "si"

# Caso 2: falla un paquete pero se intentan todos; rc=1
Package=apt; IMMUTABLE=false
: > "$INSTLOG"
# FAILPKG se pasa como nombre de herramienta; get_package_name lo devuelve tal cual
if install_tools fzf FAILPKG jq >/dev/null 2>&1; then rc=0; else rc=1; fi
check "fallo parcial rc=1" "$rc" "1"
grep -q "apt install -y fzf" "$INSTLOG" && v=si || v=no; check "falla parcial: intento fzf" "$v" "si"
grep -q "apt install -y FAILPKG" "$INSTLOG" && v=si || v=no; check "falla parcial: intento FAILPKG" "$v" "si"
grep -q "apt install -y jq" "$INSTLOG" && v=si || v=no; check "falla parcial: intento jq (continua)" "$v" "si"

# Caso 3: refresh falla pero paquetes se instalan -> rc=0 (aviso, no aborta)
cat > "$STUB/apt" <<SH
#!/bin/sh
echo "apt \$*" >> "$INSTLOG"
if [ "\$1" = "update" ]; then exit 1; fi
for a in "\$@"; do
    case "\$a" in *FAILPKG*) exit 1 ;; esac
done
exit 0
SH
chmod +x "$STUB/apt"
Package=apt; IMMUTABLE=false
: > "$INSTLOG"
if install_tools fzf >/dev/null 2>&1; then rc=0; else rc=1; fi
check "refresh falla pero instala rc=0" "$rc" "0"
grep -q "apt install -y fzf" "$INSTLOG" && v=si || v=no; check "refresh falla pero intenta instalar" "$v" "si"

# Caso 4: pacman éxito + mapeo js->js128
cat > "$STUB/pacman" <<SH
#!/bin/sh
echo "pacman \$*" >> "$INSTLOG"
exit 0
SH
chmod +x "$STUB/pacman"
Package=pacman; IMMUTABLE=false
: > "$INSTLOG"
if install_tools js crontab >/dev/null 2>&1; then rc=0; else rc=1; fi
check "pacman exito rc" "$rc" "0"
grep -q "pacman -Sy" "$INSTLOG" && v=si || v=no; check "pacman refresca" "$v" "si"
grep -q "pacman -S --noconfirm js128" "$INSTLOG" && v=si || v=no; check "pacman mapea js->js128" "$v" "si"
grep -q "pacman -S --noconfirm cronie" "$INSTLOG" && v=si || v=no; check "pacman mapea crontab->cronie" "$v" "si"
grep -q "systemctl enable --now cronie" "$INSTLOG" && v=si || v=no; check "pacman habilita cronie" "$v" "si"

# Caso 5: dnf/zypper mapeo básico
Package=dnf; IMMUTABLE=false
: > "$INSTLOG"
if install_tools host >/dev/null 2>&1; then rc=0; else rc=1; fi
check "dnf exito rc" "$rc" "0"
grep -q "dnf makecache" "$INSTLOG" && v=si || v=no; check "dnf refresca" "$v" "si"
grep -q "dnf install -y bind-utils" "$INSTLOG" && v=si || v=no; check "dnf mapea host->bind-utils" "$v" "si"

Package=zypper; IMMUTABLE=false
: > "$INSTLOG"
if install_tools xsltproc >/dev/null 2>&1; then rc=0; else rc=1; fi
check "zypper exito rc" "$rc" "0"
grep -q "zypper refresh" "$INSTLOG" && v=si || v=no; check "zypper refresca" "$v" "si"
grep -q "zypper install -y libxslt-tools" "$INSTLOG" && v=si || v=no; check "zypper mapea xsltproc->libxslt-tools" "$v" "si"

printf '\nResultado: %s PASS, %s FAIL\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
