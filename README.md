<div align="center">

<!-- BANNER PRINCIPAL -->
<img width="500" height="300" alt="STK Banner" src="https://github.com/DanSanMar/STK/blob/main/img/1.png" />

<!-- ETIQUETAS ESENCIALES -->
![Version](https://img.shields.io/badge/versión-7.1.30-blue?style=flat-square&logo=github)
![Estado](https://img.shields.io/badge/estado-En%20Desarrollo-yellow?style=flat-square&logo=github)
![Linux](https://img.shields.io/badge/plataforma-Linux-success?style=flat-square&logo=linux)
![Bash](https://img.shields.io/badge/bash-4.0+-brightgreen?style=flat-square&logo=gnu-bash)
![Licencia](https://img.shields.io/badge/licencia-MIT-orange?style=flat-square&logo=opensourceinitiative)

![GitHub stars](https://img.shields.io/github/stars/DanSanMar/System-Tool-Kit?style=flat-square&logo=github)
![GitHub last commit](https://img.shields.io/github/last-commit/DanSanMar/System-Tool-Kit?style=flat-square&logo=github)

# 🛠️ STK - System Tool Kit (v7.1.30)

</div>

**System Tool Kit (STK)** es una solución integral de administración y mantenimiento para sistemas Linux (probada en Debian, Ubuntu, Kali, Arch Linux, Fedora, openSUSE y entornos WSL2). Diseñada para ofrecer la máxima flexibilidad, permite la gestión rápida del sistema mediante **banderas por línea de comandos (CLI flags),** mediante una interfaz gráfica de terminal interactiva potenciada por **FZF** o con tareas programadas con Cron.

## 🚀 Características Principales

* **Abstracción de Paquetes:** Motor de detección inteligente que unifica la sintaxis de `apt`, `dnf`, `pacman` y `zypper`, con soporte para `rpm-ostree` en sistemas inmutables.
* **Interfaz Dinámica:** Menús interactivos potenciados por `fzf` con previsualizaciones en tiempo real.
* **Monitor de Rendimiento:** Tablero visual en tiempo real con barras de estado para **CPU**, **RAM** y **Disco**.
* **Gestión de Backups Pro:** Sistema de copias de seguridad con verificación de espacio, integridad **SHA256** y rotación automática.
* **Seguridad y Auditoría:** Registro de actividad (Logs) persistente y comprobación estricta de privilegios.
* **Funciones de la v.5.8.1:** Se añade una opción para restaurar los Backups y una pequeña Auditoria de Seguridad. 
* **Funciones de la v.5.9.1:** Se añade un Modo Auto al menú principal, una forma directa de actualizar, limpiar, auditar la seguridad y revisar los servicios fallidos. 
* **Nuevas funciones de la v.5.9.4:** Se añade una opción de gestión de Firewall con UFW dentro del menú de Auditoria de Seguridad.
* **Nuevas funciones de la v.5.9.5:** Se añade menú de gestión de tareas programadas con Cron.
* **Nuevas funciones de la v.5.9.7:** Se añaden flags para la utilización directa de las funciones más habituales y una ayuda para recordarlas.
* **Nuevas funciones de la v.6.5.0:** Logo renovado al estilo PROC4ME y dashboard de estado en los menús con servicios fallidos, puertos abiertos, temperatura, UFW, SSH e Internet.
* **Nuevas funciones de la v.6.6.0:** Cabecera animada (colores cada 3 s y reloj en vivo) y Modo Auto reforzado con ejecución directa, preflight, snapshot previo, timeouts, auditoría ampliada e informe en pantalla y bitácora.
* **Mejoras de la v.6.6.1:** Menús sin esperas al salir, dashboard con carga/RAM/disco/temperatura y bloque de seguridad refrescado en segundo plano.
* **Mejoras de la v.6.6.2:** Comprobación de Internet unificada y fiable (estilo dash4me), informe JSON del Modo Auto generado con `jq`, limpieza de huérfanos de `pacman` corregida, nueva sección **Seguridad** en el menú principal y **JOBS4ME**, dashboard de análisis de servicios y tareas programadas con explorador FZF.
* **Mejoras de la v.6.6.4:** Integración de **INSTALL4ME** como instalador por categorías en el menú de Software, con paleta FZF y log unificados con STK, y biblioteca `stk_header.sh` de cabeceras responsive.
* **Mejoras de la v.6.6.5:** Modo Auto con limpieza segura (sin desinstalación de paquetes ni papeleras), informe sin JSON —resumen en pantalla y bitácora con avisos e incidencias—, lógica compartida con el programador Cron mediante `stk_auto_lib.sh` y lock exclusivo común, y notificaciones de escritorio revisadas.
* **Mejoras de la v.6.6.6:** `hard4me.sh`, dashboard de monitorización del disco con salud SMART/NVMe, veredictos interpretados, capacidad e inodos, rendimiento, capas (LVM/RAID/Btrfs/ZFS/LUKS/swap) y temperatura. Solo lectura, sin exigir root, con instalación de dependencias bajo pregunta.
* **Mejoras de la v.6.6.7:** `hard4me.sh` v1.1 adopta la cabecera compartida `stk_header.sh` (la misma que `install4me`), con modos completo/normal/compacto y FZF unificado; la búsqueda de directorios usa rutas seguras con `du -x` y `timeout`, y el dashboard se adapta a terminales estrechas sin desbordes.
* **Corrección de la v.6.6.8:** El explorador `[f]` de `hard4me` v1.2 vuelve a mostrar la cabecera (`stk_header` + `stk_header_cmd`), perdida al migrar; con un solo disco muestra el detalle directamente en lugar de un FZF inútil.
* **Nuevo en la v.7.1.8: REPAIR4ME.** La reparación/verificación de gestores se extrae a un módulo propio e independiente (`repair4me.sh`). **Software y actualizaciones → 2. Reparar gestor** abre REPAIR4ME (ya no el menú de Mantenimiento/UNLOCK4ME); al cerrar vuelve directamente al submenú de Software. UNLOCK4ME reutiliza REPAIR4ME desde su opción «Reparar gestor» y desde el final del asistente. Los comandos largos muestran un latido de progreso en `/dev/tty` con el tiempo transcurrido, y guardan su informe en `/var/log/repair4me/`.
* **Mejoras de la v.7.1.7 en UNLOCK4ME:** **Software y actualizaciones → 2. Reparar gestor (UNLOCK4ME)** ejecuta solo la reparación/verificación del gestor, sin el desbloqueo completo. «Gestionar programas» pasa a ser la opción 3 y «Volver» la 4; el asistente completo sigue en **Mantenimiento → 5** y en `-U, --unlock`. El módulo admite `--reparar` para esta acción directa.
* **Mejoras de la v.7.1.5 en UNLOCK4ME:** La verificación de integridad se extiende a todos los gestores —`dpkg --audit` + `dpkg -V` (APT), `dnf check` + `rpm -Va` (DNF/RPM), `pacman -Qkk`, `zypper verify` + `rpm -Va`, `apk audit` y `rpm-ostree status`— y, cuando detecta paquetes concretos con incidencias, **continúa con una remediación guiada** (`apt-get install --reinstall`, `dnf -y reinstall`, `pacman -S`, `zypper install --force`), siempre con confirmación `s/N` y aviso de posible sobrescritura de configuración.
* **Nuevo en la v.7.1.3: UNLOCK4ME.** Desbloqueo guiado, multi-distro y explicativo para gestores bloqueados (`apt`/dpkg, `dnf`/RPM, `pacman`, `zypper`, `apk` y `rpm-ostree`). Diagnostica en solo lectura, espera, propone `SIGTERM` → `SIGKILL` confirmados, retira locks **solo si no hay PID vivo**, repara según gestor y verifica. Nunca mata procesos en estado D, no reinicia servicios ni el sistema. Se accede desde **Mantenimiento → 5. Desbloqueo guiado de gestores** o con `-U, --unlock`; el modo auto y el cron solo muestran una pista informativa, nunca desbloquean por su cuenta.
* **Local Network Dashboard (LOCALSCAN4ME):** `localscan4me.sh` descubre **todas** las redes IPv4 activas, las separa en físicas/virtuales (Docker, VPN, puentes) y muestra un panel avanzado: interfaces con MAC/estado/tráfico RX/TX, Wi-Fi, gateway, DNS y ruta externa, más un inventario unificado de hosts (ARP; `nmap -sn` como respaldo) con fabricante, resumen por red y topología. Permite elegir redes, un CIDR manual o un host concreto y actualizar el descubrimiento. Solo lectura, sin perfiles de auditoría: esa parte vive en LOCALNMAP4ME. Se accede desde **Información → 1. Red e interfaces**. Usa `stk_header.sh` y el log central con etiqueta `[LOCALSCAN4ME]`.
* **Local Nmap Audit (LOCALNMAP4ME):** `localnmap4me.sh` audita la seguridad de la red local con Nmap: descubre dispositivos, selecciona el gateway y ofrece seis perfiles (identificación, chequeo rápido recomendado, servicios/versiones, router/gateway, TLS/SSL y auditoría completa). Genera un resumen en lenguaje claro con severidades ALTO/MEDIO/INFO y qué hacer, y guarda informes `.txt`/`.md` en el Escritorio. Se accede desde **Seguridad → 3. Auditoría de red con Nmap**. `nmap` **no** está en las dependencias globales de STK: se pregunta si se quiere instalar solo al abrir este módulo (gestor nativo o `rpm-ostree`); `arp-scan` es opcional porque hay respaldo `nmap -sn`. Bitácora con etiqueta `[LOCALNMAP4ME]` y cabecera/dashboard propia.
* **Compatibilidad (fase 1):** Nueva capa de degradación elegante en `stk_header.sh`: sanea `TERM` desconocido (Ghostty, Kitty, tmux…), detecta la versión real de `fzf` antes de usar sockets UNIX (`--listen` requiere ≥ 0.66), retira opciones no soportadas, ignora `FZF_DEFAULT_OPTS` en los menús, sustituye `clear`/`tput` por secuencias ANSI y ofrece menú textual sin TTY. Avisos deduplicados, resumen al salir y flag `-d, --diagnostico`.
* **Compatibilidad (fase 2):** Todos los módulos (`hard4me`, `jobs4me`, `dash4me`, `proc4me`, `stop4me`, `stk_cron`, `install4me`, `localscan4me`) cargan la capa, sustituyen `clear`/`tput` por los equivalentes ANSI y enrutan sus menús FZF por `stk_fzf_ejecutar`, heredando los fallbacks.
* **Compatibilidad (fase 3):** El resto de selectores (menús secundarios, exploradores de directorios y backups, selecciones interactivas y búsquedas de logs e informes) también pasan por el wrapper. Se añade aviso de locale sin UTF-8, el chequeo de red deja de ser un error fatal y la detección de TTY usa `/dev/tty` para no dar falsos avisos dentro de `$(...)`.
* **Actualización con dos perfiles:** `stk_auto_lib.sh` separa el **perfil auto** (directo, una sola pasada, sin preguntas, `upgrade` —nunca `full-upgrade` por defecto—, sin `dpkg --configure -a` automático, timeouts por fase con `SIGKILL` de respaldo, stdin `/dev/null` y fd del lock cerrado en los hijos) del **perfil manual profesional** (menú con perfiles Personal/Servidor/Personalizado: estrategia `upgrade`/`full-upgrade`/simulación, Flatpak/Snap, autoremove, caché y política de reparación dpkg, con confirmación previa). Ambos comparten lock, preflight y bitácora. El modo auto muestra un latido de progreso en TTY y registra inicio/fin/código/duración de cada fase con etiqueta `[AUTO]` o `[MANUAL]`; el resumen final incluye las duraciones por fase, el detalle real de paquetes (también cuando no hay cambios) y un estado final inequívoco: completado, completado con avisos, cancelado (con motivo) o error.
* **Snap y Flatpak son opcionales:** Si el comando no está instalado, STK omite ese bloque sin error. En el perfil auto se pueden desactivar con `AUTO_FLATPAK_UPDATE=false` y `AUTO_SNAP_REFRESH=false`. Para Snap se comprueba primero si hay paquetes instalados y se usa `snap refresh --list` (solo lectura) para no refrescar si no hay nada pendiente. **Snap no es necesario para las instantáneas de STK**: `stk_snapshot` usa `snapper`, `timeshift` o, como mínimo, una lista de paquetes en `/var/lib/stk/snapshots`, y funciona igual en ext4, XFS o btrfs.
---
<div align="center">
<img width="500" height="300" alt="Información STK" src="https://github.com/DanSanMar/STK/blob/main/img/2.png" />
</div>

## 🏗️ Arquitectura y Robustez Técnica

### 1. Motor de Detección de Distribuciones
El script lee las variables de `/etc/os-release` con lógica de caída escalonada (*fallback*) para garantizar compatibilidad completa en distros basadas en Debian, Arch, RedHat y SUSE.
* **Sistemas Compatibles:** Debian, Ubuntu, Linux Mint, Kali Linux, Fedora, RHEL, CentOS, Rocky Linux, Arch Linux, Manjaro, openSUSE, entornos integrados bajo **WSL2** y sistemas inmutables basados en OSTree (Fedora Silverblue, Kinoite y COSMIC Atomic).

### 2. Gestión Inteligente de Dependencias y Entornos
* **Verificación de Herramientas:** Comprueba automáticamente la disponibilidad de las 13 utilidades esenciales del sistema (`fzf`, `xsltproc`, `host`, `tput`, `free`, `curl`, `wget`, `tar`, `hostname`, `jq`, `rsync`, `crontab`).
* **Sintaxis y Compatibilidad JS:** Detecta dinámicamente el motor de JavaScript disponible en la máquina (`js`, `js128`, `js115`, `qjs`, `gjs`, `node`, `nodejs`) y genera un enlace simbólico de compatibilidad en `/usr/local/bin/js` cuando es necesario.
* **Resolución Automática:** Ofrece la instalación guiada de herramientas faltantes adaptándose al gestor de paquetes de la distribución detectada, incluido `rpm-ostree` en sistemas inmutables.

### 3. Optimización de Rendimiento
* **Mínimo Overhead:** Basado en herramientas nativas de administración del sistema (`awk`, `sed`, `grep`, `du`, `jq`).
* **Refresco Visual Eficiente:** Uso de `tput` y secuencias de escape ANSI en el monitor de rendimiento (intervalos de 5 segundos) para actualizar el tablero en pantalla sin parpadeos ni consumo innecesario de procesador.

### 4. Cabeceras Responsive Compartidas
`stk_header.sh` centraliza la estética de los módulos (colores, menús FZF y salida) para que cualquier script nuevo herede el mismo aspecto con unas pocas líneas:
* **API única:** `stk_init MODULO VERSION SUBTITULO [EXTRA]`, `stk_header`, `stk_fzf_menu`, `stk_salir` y `stk_header_cmd` (para cabeceras vivas en FZF).
* **Barra llena adaptativa:** el título se centra con relleno de `━` según el ancho real; no se usa centrado con espacios, que descuadra con emoji.
* **Medición fiable:** `stty size` → `tput cols` → `$COLUMNS` → 80, y `wc -L` para contar columnas visibles (caracteres anchos incluidos).
* **Tres modos:** completo (≥90 columnas y ≥20 filas), normal (≥60) y compacto (pantallas estrechas o bajas), con truncado seguro del título cuando no cabe (corregido en v6.6.7).
* **Estilo PROC4ME:** módulo, subtítulo, `By: DanSanMar`, versión y hora con colores rotativos por segmentos; el autor siempre en la barra superior.
* **Módulos migrados:** `install4me` y `hard4me` (v1.1) ya comparten esta cabecera; `stk_header_cmd` alimenta la cabecera viva del explorador FZF de discos.

### 5. Capa de Compatibilidad y Degradación Elegante
`stk_header.sh` incluye un sondeo único (`stk_caps_init`) que evita que diferencias de entorno rompan la interfaz:
* **TERM desconocido:** si `infocmp`/`tput` no reconocen el terminal (p. ej. `xterm-ghostty` en Debian con ncurses antiguo, `xterm-kitty`, `tmux-256color`), se usa el primer candidato válido (`xterm-256color`, `screen-256color`, `xterm`, `vt100`) y se avisa con el comando para instalar el terminfo.
* **fzf antiguo:** los sockets UNIX de `--listen` solo existen desde fzf **0.66.0**. En versiones anteriores se desactiva la cabecera animada (no es un error) y se retiran `--border-label` y el `~` de `--height=~90%`. Si fzf rechaza opciones (`rc=2`) se reintenta con un conjunto mínimo.
* **Sin TTY o sin fzf:** los menús pasan a un menú textual con `select`; en cron o redirecciones se devuelve un fallo controlado en lugar de un error de fzf.
* **Aislamiento:** `FZF_DEFAULT_OPTS` se vacía en los menús de STK para que la configuración del usuario no provoque conflictos.
* **Rutas y logs:** el directorio temporal se elige entre `TMPDIR`, `XDG_RUNTIME_DIR`, `/run/user/$UID`, `/tmp` y `/dev/shm`; si `/var/log` no es escribible se redirige la bitácora a `$HOME/.local/state/stk/`.
* **Cobertura:** la capa la usan `stk.sh` y todos los módulos; **todas** las selecciones FZF pasan por `stk_fzf_ejecutar` (salvo el reintento mínimo interno de emergencia).
* **Diagnóstico:** `./stk.sh --diagnostico` (o `-d`) imprime todo el estado detectado sin arrancar menús. Las pruebas están en `tests/compat.sh`.
---

## 🛡️ Medidas de Seguridad y Fiabilidad

* **Control de Privilegios:** Verificación obligatoria de `EUID 0` (`root`) al iniciar el script para evitar fallos de ejecución a mitad de tareas del sistema.
* **Gestión de Señales (Traps):** Captura de interrupciones `SIGINT` (Ctrl+C) y `SIGTERM` para garantizar una salida limpia, restaurando las propiedades del terminal y finalizando los procesos en segundo plano (*spinners*).
* **Logs y Auditoría del Sistema:**
  * **Bitácora Principal:** Almacenada en `/var/log/stk_mantenimiento.log` con permisos restringidos `0640`.
  * **Registro de Tareas Programadas:** Salida del módulo cron en `/var/log/stk_cron.log`.
  * **Rotación Automática:** Truncado e inicio limpio del log central al superar los **500 KB** de tamaño.
* **Fiabilidad en Backups (Local y COPY4ME):**
  * **Verificación Espacial:** Cálculo del tamaño del directorio origen frente al espacio en disco disponible antes de iniciar la copia o sincronización.
  * **Protección de Archivos:** Asignación de permisos `0600` en las copias comprimidas (`.tar.gz`) para restringir lecturas no autorizadas.
  * **Integridad Garantizada:** Generación y verificación de suma de comprobación **SHA256** para los respaldos empaquetados.
  * **Rotación y Perfiles:** Límite máximo de 5 ficheros por subcarpeta de respaldo en `/var/backups/stk_backups/` y almacenamiento seguro de la configuración de perfiles en `config.json`.
---

## 📋 Módulos del Sistema

### 📊 Información y Seguridad
* **Dashboard (DASH4ME):** Monitor en tiempo real con refresco de 5s para uso de CPU, memoria RAM y almacenamiento con **barras de estado en color**. Acceso directo desde el menú principal.
* **Diagnóstico de Red:** Lectura de IP local, interfaces activas e IP pública mediante API externa con consulta DNS de contingencia.
* **Local Network Dashboard (LOCALSCAN4ME):** `localscan4me.sh` descubre todas las redes IPv4 activas (WiFi, Ethernet, VPN, Docker…), distingue físicas y virtuales y muestra un dashboard avanzado con interfaces, gateway/DNS, tráfico RX/TX e inventario de hosts con MAC y fabricante, resumen por red y topología. Solo lectura, sin auditoría de puertos. Se accede desde **Información → 1. Red e interfaces** (submenú «Redes y puertos»).
* **Local Nmap Audit (LOCALNMAP4ME):** `localnmap4me.sh` audita la seguridad de la red local con Nmap: seis perfiles (identificación, chequeo rápido, servicios, router, TLS y completa), hallazgos explicados con severidades y recomendaciones, e informes TXT/Markdown en el Escritorio. Se accede desde **Seguridad → 3. Auditoría de red con Nmap**. Requiere root y pregunta si desea instalar `nmap` al abrirlo; no es dependencia del arranque de STK. Solo en redes propias o autorizadas.
* **Seguridad y Firewall:** Control del cortafuegos (`ufw`), verificación de permisos SUID, cuentas con UID 0, firmas y análisis de accesos no autorizados.
* **Investigador de Procesos (PROC4ME):** Análisis de procesos, puertos, persistencia y amenazas silenciosas, con informes exportables a texto y Markdown desde el menú de **Seguridad**.
* **Analizador de Servicios (JOBS4ME):** Dashboard de servicios, consumo y tareas programadas con veredictos interpretados y explorador FZF.
* **Monitor de Disco (HARD4ME v1.2):** Salud SMART/NVMe con veredicto explicado, capacidad e inodos, rendimiento por dispositivo, capas (LVM/RAID/Btrfs/ZFS/LUKS/swap), temperatura y top de espacio bajo demanda. Usa la cabecera compartida `stk_header.sh` y un dashboard adaptable a terminales estrechas. Solo lectura; si faltan `smartctl`/`nvme` pregunta antes de instalar y puede degradar a `N/D` sin root. Se accede desde **Información → 3. Disco y almacenamiento** o con `-D, --disk`.


### 📦 Gestión de Software
* **Sincronización Multidistro:** Actualización centralizada para `apt`, `pacman`, `dnf`, `zypper`, además de gestores secundarios como `flatpak` y `snap`.
* **Instalación Segura:** Instalación y purga completa de aplicaciones con validación estricta de entradas para prevenir inyecciones de comandos.
* **Instalador por Categorías:** `install4me.sh` ofrece aplicaciones organizadas por escritorio, desarrollo, sistemas, seguridad y utilidades, con fuentes híbridas (repositorios nativos, Flatpak, GitHub y AUR) y soporte para sistemas inmutables. Se accede desde **Software → 2. Instalador por categorías**.

### 🔧 Reparación de Gestores (REPAIR4ME)
* **Reparación guiada multi-distro:** Módulo independiente que verifica y repara `apt`/dpkg, DNF/RPM, `pacman`, `zypper`, `apk` y consulta `rpm-ostree` (solo lectura). Muestra un latido de progreso mientras corre cada comando, identifica paquetes con incidencias y propone reinstalarlos con confirmación. Se accede desde **Software y actualizaciones → 2. Reparar gestor**; UNLOCK4ME lo reutiliza desde Mantenimiento. Admite `--gestor|-g` y `--help`.
* **Menú guiado de conflictos de archivos (pacman):** Para el error `existe en el sistema de archivos` (p. ej. `electron43: /usr/bin/electron43 existe en el sistema de archivos`), integrado en el menú de REPAIR4ME: detecta automáticamente el conflicto del último intento de actualización (`/tmp/stk-actualizacion-detalle.log` o informes recientes) y, si no lo encuentra, permite pegar la salida o indicar paquete/rutas. Muestra aviso de peligro y confirmación explícita, clasifica cada ruta con `pacman -Qo` (bloquea si pertenece a otro paquete), crea una **copia de seguridad previa verificada** en `/var/log/repair4me/backup-conflictos-*`, aplica `--overwrite` **solo en las rutas exactas** (nunca `'*'`) para reinstalar el paquete o reintentar `pacman -Syu` mostrando la salida de pacman **en directo** (con PTY/barras de descarga si hay `script`) y con `stdin` cerrado para que no se quede esperando, verifica con `pacman -Qkk` y, solo si todo salió bien, pregunta si se debe borrar el backup. Se accede desde **Software y actualizaciones → 2. Reparar gestor (REPAIR4ME) → 2. Resolver conflictos de archivos**, con `-C, --conflictos` o `bash repair4me.sh --conflictos`. Requiere root y no actúa si hay pacman/lock activo. **Alcance actual: solo pacman**; otros gestores (`dpkg`/`apt`, `rpm`/`dnf`, `zypper`, `apk`) tienen conflictos de archivos equivalentes pero requieren su propio adaptador (formato de error, consulta de propietario y opción de sobrescritura distintos).

### ⚙️ Administración y Servicios
* **Gestión de Usuarios:** Creación, edición y eliminación interactiva mediante `fzf` de usuarios estándar (UID >= 1000) con asignación dinámica de grupos administrativos (`sudo`/`wheel`).
* **Control de Systemd:** Explorador visual de servicios del sistema (activos, fallidos o búsqueda manual) con acciones para iniciar, detener, reiniciar y revisar la bitácora con `journalctl`.

<div align="center">
  <img width="500" height="300" alt="Administración STK" src="https://github.com/DanSanMar/STK/blob/main/img/3.png" />
</div>

### 🧹 Mantenimiento, Tareas y Copias de Seguridad
* **Comprobador de hash de descargas (HASH4ME):** `hash4me.sh` verifica la integridad de cualquier descarga en tres pasos: elegir archivo con FZF (recientes en Descargas/Downloads/$HOME, ruta manual o búsqueda recursiva, con el **nombre del archivo resaltado en negrita** al principio y tamaño/carpeta atenuados), calcular el hash con barra de progreso y pegar el hash esperado (a mano o automáticamente desde el portapapeles si hay `wl-paste`/`xclip`/`xsel`). Detecta el algoritmo por la longitud del hash (MD5, SHA1, SHA224, SHA256, SHA384, SHA512), acepta formatos habituales (`sha256: <hex>`, `SHA256 (archivo) = <hex>`, `<hex>  archivo` o ficheros `.sha256` multilínea) y compara solo el hex. Muestra el **hash calculado en una tarjeta en cuanto se elige el archivo** y un **panel comparativo** con ambos hashes en bloques legibles, marcar carácter a carácter (`·` igual / `^` distinto), barra de porcentaje, metadatos del archivo (ruta, tamaño, fecha, tiempo de cálculo, origen del hash) y veredicto ✅ COINCIDE / ❌ NO COINCIDE. Solo lectura, avisa si se usa MD5/SHA1 y registra el resultado en la bitácora. Se accede desde **Herramientas → 6. Comprobar hash de descargas** o con `bash hash4me.sh archivo [hash]` (devuelve `0` si coincide, `1` si no).
* **Desbloqueo guiado de gestores (UNLOCK4ME):** Cuando `apt`/dpkg, `dnf`, `pacman`, `zypper`, `apk` o `rpm-ostree` quedan bloqueados, muestra un asistente paso a paso con la cabecera compartida de STK: diagnóstico (procesos, locks, usuario, estado y tiempo), espera de 60 s, `TERM` → `KILL` con confirmación `s/N`, retirada de locks huérfanos, reparación específica del gestor (`dpkg --configure -a`, `apt-get -f install`, `dnf check`, `rpm --rebuilddb`, `pacman -Qkk`, `zypper verify`, `apk fix`) y verificación final. Tras una verificación con avisos identifica los paquetes implicados y ofrece reinstalarlos de forma guiada. La reparación se delega en REPAIR4ME, que guarda sus informes en `/var/log/repair4me/`. Requiere root; sin TTY solo informa. Todo queda en la bitácora. El asistente completo se accede desde **Mantenimiento → 5. Desbloqueo guiado de gestores** o con `-U, --unlock`; desde **Software y actualizaciones → 2. Reparar gestor** se abre directamente REPAIR4ME.
* **Limpieza segura (modo auto):** Solo cachés del gestor, logs del journal con más de 7 días y miniaturas sin uso; no desinstala paquetes ni toca papeleras ni archivos personales. Muestra siempre lo que va a hacer.
* **Limpieza completa (menú / `-c`):** Añade `autoremove` (sin `--purge`), paquetes huérfanos y vaciado de papeleras, este último con confirmación explícita e irreversible.
* **Motor COPY4ME & Backups:** 
  * **Empaquetado Local:** Respaldos compresión `.tar.gz` de directorios clave (`/etc`, `/var/www`, `/home`) o personalizados, con cálculo de hash **SHA256** y rotación de un máximo de 5 ficheros.
  * **Sincronización Avanzada:** Sincronización incremental, espejo o bidireccional mediante `rsync`, con perfiles persistentes en `/var/backups/stk_backups/config.json`.
* **Programador (Cron):** Integración con `stk_cron.sh` para la automatización y consulta de tareas programadas en el sistema. El wrapper y el modo auto comparten `stk_auto_lib.sh` y el mismo lock `flock`. Las notificaciones de escritorio no instalan dependencias por su cuenta, leen el último bloque completo del resumen y se activan/desactivan desde la opción **5. Notificaciones** del menú de tareas automáticas.

### 🤖 Modo Auto Integral
* **Modo auto directo:** Ejecuta sin checklist un flujo seguro y práctico: actualización, limpieza segura, auditoría y revisión de servicios. Sin terminal interactiva funciona igual, con las mismas protecciones (lock, preflight, snapshot y bitácora). Si una fase se cancela por inactividad o por el tope de tiempo, se explica el motivo y se devuelve el código `124`; no se presenta como un error genérico.
* **Preflight:** Comprueba red, espacio libre, gestor de paquetes ocupado y batería antes de empezar. Si algo no es seguro, omite la actualización y continúa con el resto.
* **Snapshot previo:** Punto de recuperación con `snapper`, `timeshift` o respaldo de la lista de paquetes en `/var/lib/stk/snapshots/`.
* **Ejecución robusta:** Lock `flock` compartido con el cron contra ejecuciones simultáneas, timeouts por paso y `Ctrl+C` que libera el bloqueo y vuelve al menú.
* **Informe:** Resumen por módulo, duración por paso, preflight, espacio liberado, incidencias de actualización, alertas y reinicio pendiente. No se genera JSON: todo queda en pantalla y en la bitácora `/var/log/stk_mantenimiento.log` (con rotación que conserva el historial en `.1`).
* **Códigos de salida:** `0` todo correcto, `1` completado con avisos, `2` error grave y `3` ya había una ejecución en curso.


<div align="center">
   <img width="500" height="300" alt="image" src="https://github.com/DanSanMar/STK/blob/main/img/4.png" />
   </div>

---

## 🛠️ Instalación y Uso

1.  **Clona el proyecto:**
    ```bash
    git clone [https://github.com/DanSanMar/System-Tool-Kit.git](https://github.com/DanSanMar/System-Tool-Kit.git)
    cd System-Tool-Kit
    ```
2.  **Ejecuta el script con privilegios:**
    ```bash
    sudo ./stk.sh
    ```

### 🧊 Entornos inmutables (Fedora Silverblue / Kinoite / COSMIC Atomic)

STK detecta automáticamente los sistemas basados en OSTree (`/run/ostree-booted`) y usa
`rpm-ostree` en lugar de `dnf` para instalar las dependencias. La pregunta de siempre
(`s` instalar automáticamente / `i` ver instrucciones / `n` continuar) sigue funcionando.

Si ya has clonado STK, ejecuta `sudo ./stk.sh` y elige `s` cuando falten herramientas.

- Si `rpm-ostree` puede aplicar los paquetes en vivo, STK continúa sin reiniciar.
- Si no, prepara una nueva capa y te pide reiniciar. Después del reinicio, vuelve a ejecutar STK.
- Instalación manual de todas las dependencias:
  ```bash
  sudo rpm-ostree install --idempotent --allow-inactive \
      fzf libxslt bind-utils ncurses procps-ng curl wget tar hostname nodejs jq rsync cronie
  sudo systemctl reboot
  ```
- Para no tocar la imagen base, también puedes ejecutar STK dentro de un **Toolbox** o
  **Distrobox** de Fedora.
- El módulo `stop4me.sh` instala UFW con `rpm-ostree` cuando no está presente. En Fedora,
  recuerda que `firewalld` puede estar activo y entrar en conflicto con UFW.
- `stk_cron.sh` necesita `cronie`; instálalo con `stk.sh` o con
  `sudo rpm-ostree install --idempotent --allow-inactive cronie`. Para las notificaciones de
  escritorio se usa `notify-send` (`libnotify`), que suele venir ya instalado en el escritorio.
  Si no las quieres, desactívalas desde **Tareas Automáticas → 5. Notificaciones**.

---

<div align="center">
   <img width="500" height="300" alt="image" src="https://github.com/DanSanMar/STK/blob/main/img/5.png" />
   </div>

## 📝 Registro de Cambios

### 📝 v7.2.5 (Actual)
* **REPAIR4ME: menú guiado de conflictos de archivos (pacman):** nuevo flujo dentro de REPAIR4ME para el error `existe en el sistema de archivos`: aviso de peligro, detección automática del conflicto del último intento (o pegado/manual), clasificación con `pacman -Qo` (bloquea rutas de otros paquetes), backup previo verificado, `--overwrite` solo en rutas exactas y borrado del backup solo si todo salió bien tras `pacman -Qkk`.
* **Progreso visible y sin bloqueo:** la reinstalación o el `pacman -Syu` se muestran en directo con PTY/barras si hay `script` (o `stdbuf` como respaldo) y `stdin` cerrado; se guarda el informe en `/var/log/repair4me/`. El resumen del modo auto avisa del conflicto y remite a la reparación. Acceso: **Software → 2. Reparar gestor → 2. Resolver conflictos** y `-C, --conflictos`.
* **Alcance:** de momento solo pacman; queda documentado que otros gestores necesitan adaptadores propios.

### 📝 v7.2.4
* **HASH4ME: sin saltos de línea y selección más legible:** todas las líneas del panel (bordes, metadatos, hashes, marcas, barra y avisos) se ajustan al ancho real del terminal con margen, de modo que no se parten en dos renglones. En el selector FZF el **nombre del archivo aparece primero y resaltado en negrita**, seguido del tamaño y la carpeta atenuados y recortados; el preview sigue mostrando ruta, tamaño y tipo del archivo elegido.

### 📝 v7.2.3
* **HASH4ME más visual e informativo:** al elegir el archivo se muestra de inmediato una tarjeta con el hash calculado (algoritmo, tamaño, fecha y tiempo), antes de pedir el hash esperado. El resultado se presenta en un panel comparativo con ambos hashes en bloques, marca carácter a carácter de las diferencias (`·` / `^`), barra de coincidencia, porcentaje y origen del hash (portapapeles, pegado a mano o argumento), manteniendo el veredicto binario de integridad.

### 📝 v7.2.2
* **Nuevo módulo HASH4ME (`hash4me.sh`):** gestor directo de comprobación de hash de descargas. Selecciona el archivo con FZF, calcula el hash con progreso y compara contra el hash pegado manualmente o detectado en el portapapeles. Detecta el algoritmo automáticamente por la longitud (MD5/SHA1/SHA224/SHA256/SHA384/SHA512), tolera los formatos habituales de sitios web y ficheros de sumas, y muestra un veredicto claro sin modificar el archivo. Integrado en **Herramientas → 6** y con modo directo `bash hash4me.sh archivo [hash]`.

### 📝 v7.1.30
* **Incidencias bien clasificadas:** Las líneas de progreso, contadores `(5/5) actualizando …`, barras de descarga y nombres de paquetes ya no se cuentan como incidencias. El caso que hacía aparecer `python-filelock` como error está corregido: `lock`/`bloqueado` solo se buscan como palabra completa.
* **Mensaje más honesto:** El aviso pasa a decir «aviso(s) real(es) detectado(s) en la salida» y el resumen «Errores/avisos reales de la actualización», en vez de «incidencias registradas».

### 📝 v7.1.29
* **Detalle de paquetes en Arch/pacman:** El extractor reconoce ahora la salida localizada (`(1/2) actualizando firefox`) y la inglesa, y usa como respaldo la línea `Packages (n) paquete-viejo -> paquete-nuevo`. Corrige el resumen que mostraba `0 actualizados` cuando el detalle sí tenía actualizaciones.
* **Sin falsos «sin cambios»:** Si la salida del gestor menciona cambios pero no se pueden extraer los nombres, el bloque indica «No identificado» y remite al detalle completo, en vez de afirmar que no había actualizaciones.
* **Latido en vivo localizado:** Los mensajes de fase y las líneas de paquetes se resumen también en español (`Sincronizando bases de datos…`, `Desempaquetando …`, `Actualizando …`).

### 📝 v7.1.28
* **Sin avisos engañosos en modo auto:** La línea «se cancela tras 600 s sin actividad o 7200 s en total» ya no se muestra antes de cada fase. Los umbrales se registran en la bitácora y solo se avisa en pantalla si la fase se cancela realmente, indicando el motivo (inactividad, tiempo máximo o usuario). El resumen termina con un **estado final inequívoco**: completado, completado con avisos, cancelado o error, con su código.
* **Un solo comando en pantalla:** Cada fase muestra únicamente `$ comando real`, sin la etiqueta repetida ni la línea del `timeout`. El comando exacto (con envoltorio y opciones) y el límite siguen en el log de detalle y en la bitácora.
* **Detalle de paquetes con resultado real:** El bloque «Detalle de Paquetes Actualizados» aparece siempre. Se extrae de la salida real de cada gestor (APT, pacman, DNF, zypper, APK, Flatpak y Snap), se deduplica y distingue entre *sin cambios*, *cancelado*, *no ejecutado* y *sin detalle aplicable*. APT ya no cuenta los paquetes pendientes previos como si estuvieran instalados.
* **Código de salida:** una cancelación por vigilancia devuelve `124` (antes se informaba como error genérico `2`).

### 📝 v7.1.27
* **Barra de descarga en vivo:** En modo auto, pacman ya no oculta la barra (`--noprogressbar`) y STK le da un pseudo-terminal (`script`) para que muestre el porcentaje y la velocidad reales aunque su salida se filtre. Sus actualizaciones (separadas por retorno de carro) se reducen a una única línea que se sobrescribe en el sitio: paquete, porcentaje, velocidad, fase y tiempo transcurrido. Los errores y avisos reales siguen imprimiéndose de forma permanente.
* **Bitácora sin ruido:** Los repintados intermedios de la barra no se guardan; solo la línea final al 100 % de cada paquete, ya sin códigos ANSI. Así se ve el progreso real sin que el log de detalle crezca sin control.
* **Con red de seguridad:** Si `script` no está disponible (o no soporta `-e`), pacman se ejecuta directamente y STK resume sus líneas de descarga. Sin terminal, el progreso se procesa igual y la actualización termina correctamente; simplemente se actualiza por bloques.

### 📝 v7.1.26
* **Progreso real sin ruido en modo auto:** La actualización deja de parecer congelada. Se muestra una única línea viva con la fase, la última actividad del gestor y el tiempo transcurrido (`(37/212) upgrading firefox`, `descargando …`, `aplicando cambios`). Los errores y avisos reales se imprimen de forma permanente; el resto de la salida sigue yendo al log de detalle y a la bitácora.
* **Vigilancia por inactividad:** Cada fase del gestor se cancela solo si deja de emitir salida durante `AUTO_TIMEOUT_SINACTIVIDAD` (600 s) o supera `AUTO_TIMEOUT_MAXIMO` (7200 s). Se elimina el timeout fijo de 900 s que mataba actualizaciones largas pero activas. Desde v7.1.28 los umbrales no se imprimen antes de cada fase: solo aparece el motivo si la fase llega a cancelarse.
* **Fin de los bloqueos de pacman:** El preflight distingue gestor libre, ocupado y bloqueado por un `db.lck` huérfano. Si una fase se cancela, STK retira únicamente el lock que creó esa misma ejecución (sin proceso de pacman vivo y con fecha posterior al inicio); nunca toca locks ajenos ni mata procesos de terceros. Los bloqueos se derivan a UNLOCK4ME (`sudo stk.sh -U`).
* **Ctrl+C controlado:** Cancelar el modo auto detiene el gestor y su árbol de procesos, evita dejar el lock cogido y presenta el resumen como «cancelado por el usuario».
* **Pruebas de la librería:** Nuevo `tests/stk_auto_lib.sh` con invariantes del resumen de progreso, la clasificación del estado del gestor y la limpieza segura del lock propio.

### 📝 v7.1.25
* **Un solo ejecutable:** `stk.sh` es ahora el punto de entrada oficial del proyecto. Se retira `stk2.sh` del repositorio (se mantiene solo como copia local, ignorada por Git) y se actualizan todas las referencias del README a `sudo ./stk.sh` y `./stk.sh --diagnostico`.
* **Documentación y verificación:** `verificar_stk.sh` ya no exige el hash de `stk2.sh` y comprueba únicamente `stk.sh` y sus librerías. El inventario histórico de `stk2.sh` también se retira del repositorio.

### 📝 v7.1.24
* **Detección de gestor robusta:** Si un módulo anterior dejó `Package=apt` en el entorno, `stk_detectar_gestor` ahora comprueba que el binario exista (`apt-get`, `dnf`, `pacman`, `zypper`, `apk`) antes de conservarlo; si no existe, vuelve a detectar. Evita que en Arch se ejecute `apt-get` y falle con «No existe el fichero o el directorio».

### 📝 v7.1.23
* **Comandos limpios en pantalla:** Las opciones `-o ...` de apt (`Acquire::*`, `DPkg::*`, `Dpkg::*`) ya no se muestran en la línea `$`; siguen en el log de detalle. La línea visible es solo `apt-get update -y` / `apt-get upgrade -y`.
* **Falsas incidencias eliminadas:** Las líneas `[STK] CMD:` que STK escribe en el log (y que contienen `Timeout`/`lock` en las opciones) ya no se cuentan como incidencias de actualización.

### 📝 v7.1.22
* **Comandos por fase más legibles:** En modo auto se muestra el comando real precedido de `$` (como se escribiría en la terminal) y el envoltorio `timeout` ya no aparece mezclado: ahora se omite por completo en pantalla: queda una sola línea `$ comando real`. El comando exacto con timeout y el límite siguen en el log de detalle y en la bitácora.

### 📝 v7.1.21
* **Pausa antes del resumen en modo auto:** El flujo se detiene antes de mostrar el informe y resumen final; tras pulsar Enter se limpia la pantalla y se presenta el resumen, para que no haya que subir a revisarlo.
* **Comandos de actualización más claros:** Se corrige el formato de la línea «Comando:» (colores con `%b`) y el comando ejecutado se guarda también en el log de detalle de la sesión.
* **Dashboard Update:** Si la caché de estado de actualizaciones está fría o no disponible, muestra `N/D` en vez de `?`.

### 📝 v7.1.20
* **Modo auto más claro:** Antes de cada fase de actualización muestra el comando exacto que se va a ejecutar (`apt-get update`, `apt-get upgrade`, `pacman -Syu`, `flatpak update`, etc.).
* **Sin volcado masivo:** En modo auto la salida detallada de los gestores se guarda en un log de sesión (`/tmp/stk-actualizacion-detalle.log`) en lugar de inundar la pantalla; se mantienen los latidos de progreso y el resumen. Al final del informe se ofrece «Presione Enter para ver el detalle completo de la actualización».
* **Ruta de logs corregida:** El resumen final apunta a «Información → Historial de actualizaciones» (antes indicaba Mantenimiento).

### 📝 v7.1.19
* **Compatibilidad awk (Debian/mawk):** El filtro de avisos usaba `match()` con 3 argumentos (gawk), lo que provocaba errores de sintaxis en Debian donde `awk` suele ser `mawk`. Se reescribió a awk compatible POSIX/mawk.
* **Pasos de reparación innecesarios:** Cuando las verificaciones previas no detectan incidencias, REPAIR4ME avisa antes de los pasos de reparación (p. ej. `dpkg --configure -a`, `apt-get -f install`) que normalmente no son necesarios, dejando claro que se pueden omitir con `N` o ejecutar por precaución.

### 📝 v7.1.18
* **Descripciones de pasos en REPAIR4ME:** Cada verificación/reparación muestra ahora una breve explicación de qué hace y qué significa un resultado normal (dpkg --audit, dpkg -V, apt-get -f install, rpm --rebuilddb, etc.), para que el flujo sea comprensible en Debian/Ubuntu y otras distros.
* **Informes de reparación dentro de STK:** Nuevo apartado en Información → «Informes de reparación (REPAIR4ME)». Muestra las últimas entradas `[REPAIR4ME]/[UNLOCK4ME]` de la bitácora y permite abrir informes guardados en `/var/log/repair4me/` con FZF, sin salir del programa. La ruta también aparece en «Ruta de bitácora».

### 📝 v7.1.17
* **Qué hacer con los avisos benignos:** REPAIR4ME ya no se limita a ocultarlos. Para cada patrón conocido muestra una indicación concreta: enlaces de Java (`archlinux-java status` / `archlinux-java set`), cachés regeneradas por hooks (sin acción) y cambios de grupo/permisos con el **valor actual frente al esperado**. Los valores esperados se leen del paquete cacheado de pacman (`.MTREE` + cabeceras del tar), no se inventan.
* **Corrección guiada de permisos:** Cuando un aviso de GID/permisos se puede contrastar con el paquete, se ofrece restaurar `chown`/`chmod` con confirmación `s/N`. Nunca se tocan rutas gestionadas en caliente: `/var/log/journal` se explica pero no se revierte (devolverlo a `root:root` rompería el acceso al journal).
* **Presentación calmada:** Si todos los avisos son benignos, se muestra un informe azul informativo en vez de una alerta de remediación; los paquetes «alterados» solo por enlaces/fechas/GID/permisos no se tratan como incidencias accionables.

### 📝 v7.1.16
* **Informe de verificación legible:** `pacman -Qkk` pega las advertencias a la línea anterior y genera más de mil líneas de «0 archivos alterados». Ahora se separan las advertencias, se ocultan en pantalla los avisos benignos (enlaces simbólicos, GID, permisos, fechas y cachés regeneradas) y solo se muestran los errores, avisos reales y paquetes con archivos alterados. El informe completo sigue guardándose en `/var/log/repair4me/`.
* **Resumen de errores correcto:** Nombres de paquete como `libgpg-error:` o `perl-error:` ya no se cuentan como errores (`grep` buscaba `error:` en cualquier posición). El resumen distingue ahora avisos benignos, errores reales y paquetes alterados.

### 📝 v7.1.15
* **Limpieza guiada de temporales de pacman:** REPAIR4ME detecta los directorios `download-XXXXXX` huérfanos en `CacheDir` (los que provocan `error: no se pudo abrir ...: Error reading fd 8` al actualizar o al usar `pacman -Sc`, porque no son paquetes sino restos de descargas interrumpidas del sandbox `DownloadUser`). Los lista con su tamaño, comprueba que **no hay pacman/lock activo** y, solo con confirmación `s/N`, retira únicamente los nombres que coinciden con `download-[A-Za-z0-9]{6}`. Nunca toca paquetes ni la base de datos; guarda el listado en `/var/log/repair4me/` y registra cada acción en la bitácora.

### 📝 v7.1.14
* **Cachés regeneradas por hooks:** Archivos como `/usr/lib/vlc/plugins/plugins.dat` se regeneran en el post-install (`Updating the vlc plugin cache`) y nunca coinciden con la base de datos. Aunque tengan aviso de SHA256, ya no se consideran incidencias de paquete ni disparan reinstalaciones. Se aplica también a `ld.so.cache`, `mime.cache`, `icon-theme.cache`, `gschema.compiled`, `fonts.cache-*` y `/var/cache`.
* **Avisos pegados:** `pacman` a veces emite varias advertencias en una sola línea; ahora se separan antes de analizarlas, para que un aviso de caché no opaque una incidencia real de otro paquete.

### 📝 v7.1.13
* **Remediaciones inútiles evitadas:** La extracción de paquetes con incidencias solo considera daños reales de contenido (sumas SHA256, ficheros ausentes, errores de apertura; en RPM, cambios de tamaño/digest o ficheros perdidos). Los avisos de enlaces simbólicos, GID, permisos o fecha —típicos de `/usr/lib/jvm/default`, `/var/log/journal` o plugins generados— se informan pero no disparan reinstalaciones que no los corregirían.

### 📝 v7.1.12
* **Reinstalación de pacman no interactiva:** Tras reparar la DB local, `pacman -S` preguntaba «¿Continuar con la instalación?» dentro de una salida capturada y abortaba con código 1. Ahora se usa `pacman -S --noconfirm`, porque la confirmación ya se pidió en el procedimiento guiado. Igual criterio para la remediación normal de paquetes.

### 📝 v7.1.11
* **Verificaciones sin preguntas:** `dpkg --audit`, `dpkg -V`, `rpm -Va`, `dnf check`, `pacman -Qkk`, `zypper verify`, `apk audit` y `rpm-ostree status` son de solo lectura y se ejecutan directamente, sin el prompt «¿Ejecutar este paso?». Se eliminó la frase «Cada comando se propone por separado» del encabezado.
* **Confirmaciones donde importan:** Las reparaciones (`dpkg --configure -a`, `apt-get -f install`, `rpm --rebuilddb`, `apk fix`) y las reinstalaciones siguen pidiendo `s/N`, igual que la reparación de la DB local de pacman.

### 📝 v7.1.10
* **Pacman con base de datos local dañada:** Cuando `pacman -Qkk` o una reinstalación informan de `desc`/`files` ilegibles en `/var/lib/pacman/local/...`, REPAIR4ME ya no propone una reinstalación que no puede ni prepararse. Detecta las entradas rotas y ofrece un procedimiento guiado: copia de seguridad en `/var/log/repair4me/`, retirada **solo** de esas entradas (nombre validado) y reinstalación del paquete deducido. Todo con confirmación y registro en bitácora.
* Si la reinstalación vuelve a fallar por metadatos rotos, se ofrece directamente la reparación de la DB local en lugar de repetir el mismo comando.

### 📝 v7.1.9
* **REPAIR4ME no parece cerrarse en vacío:** Al volver de un menú FZF podía quedar un Enter pendiente en el tty que consumía la primera confirmación; con un solo paso (p. ej. `pacman -Qkk`) el módulo terminaba al instante y el padre limpiaba la pantalla. Ahora se descarta ese Enter sobrante antes de empezar.
* **Resultado visible:** Al terminar se muestra siempre un resumen (`Pasos ejecutados`, ruta de informes) y una pausa antes de volver a Software, de modo que no se pierde la salida aunque el menú padre redibuje.

### 📝 v7.1.8
* **Módulo `repair4me.sh`:** Se extrae de UNLOCK4ME toda la lógica de verificación y reparación (mapa multi-distro, extracción de paquetes, remediación, timeouts, informes y bitácora) y se convierte en un módulo independiente con cabecera propia. UNLOCK4ME lo invoca como hijo desde su opción «Reparar gestor» y desde el final del asistente.
* **Software y actualizaciones:** La opción 2 llama ahora a `ejecutar_repair4me` en lugar de `unlock4me --reparar`, de modo que al cerrar se vuelve al submenú de Software y no aparece el menú de Mantenimiento/UNLOCK4ME.
* **Indicador de progreso:** Latido cada segundo en `/dev/tty` (`⏱ fase · Ns`) durante los comandos largos; se limpia al terminar y se muestra la duración. Sin TTY no se dibuja nada.
* **Pruebas:** Nuevo `tests/repair4me.sh` con las invariantes de verificación/remediación, separado de `tests/unlock4me.sh`.

### 📝 v7.1.7
* **Acción directa en Software:** `Software y actualizaciones → 2. Reparar gestor (UNLOCK4ME)` lanza únicamente la reparación/verificación del gestor (`unlock4me.sh --reparar`), sin diagnóstico de bloqueos, espera ni señales. Se reordena el submenú (`Gestionar programas` → 3, `Volver` → 4).
* **El asistente completo no cambia:** sigue en `Mantenimiento → 5. Desbloqueo guiado de gestores` y en `-U, --unlock`; se añade `--reparar` a la ayuda del módulo.
* **Robustez:** `confirmar` comprueba que `/dev/tty` se puede abrir realmente (no solo que exista) antes de pedir confirmación; sin terminal de control se rechaza la acción con aviso en lugar de intentar leer.

### 📝 v7.1.6
* **Integración inicial en Software:** Se añadió UNLOCK4ME como opción 2 del menú de Software y actualizaciones; en v7.1.7 esa entrada se limitó a la acción «Reparar gestor» a petición del usuario.

### 📝 v7.1.5
* **Remediación guiada tras la verificación:** Cuando `dpkg -V`, `rpm -Va`, `pacman -Qkk` o `apk audit` encuentran incidencias, UNLOCK4ME extrae los paquetes afectados (deduciendo el nombre desde rutas de archivo cuando es necesario) y propone una reinstalación concreta: `apt-get install --reinstall -y`, `dnf -y reinstall`, `pacman -S` o `zypper --non-interactive install --force`. Nunca se ejecuta sin confirmación y se avisa de la posible sobrescritura de `.pacnew`/`.pacsave`.
* **Cobertura multi-distro:** Añadida verificación de integridad de archivos en APT (`dpkg -V`) y en DNF/Zypper (`rpm -Va`), además de la auditoría de APK (`apk audit`); DNF, RPM y Zypper comparten el mismo análisis y las mismas reglas de remediación.
* **Refactorización:** La ejecución de pasos (timeout, entorno no interactivo, filtrado de avisos, informe completo y bitácora) se centralizó en `ejecutar_paso`, reutilizado por reparaciones y remediaciones.
* **Pruebas:** `tests/unlock4me.sh` añade comprobaciones de extracción de paquetes (deb/rpm/pacman), comandos de remediación y rechazo de la remediación.

### 📝 v7.1.4
* **UNLOCK4ME: salida de verificaciones legible.** Los comandos como `pacman -Qkk` imprimen cientos de líneas «0 archivos alterados» que ocultaban los avisos reales; ahora se filtran y muestran primero las líneas de `advertencia`/`error`/archivos alterados, con un resumen de conteos y la ruta del informe completo en `/var/log/unlock4me/` (o `$HOME/.local/state/stk/unlock4me/`).
* **Código de salida correctamente interpretado:** un `rc=1` con avisos se informa como *«paso con avisos»* (`LOG_WARN`) en lugar de un error genérico; no se aplica ninguna reparación automática.

### 📝 v7.1.3
* **Nuevo módulo `unlock4me.sh` (UNLOCK4ME):** Desbloqueo guiado y multi-distro de gestores de paquetes. Flujo: diagnóstico en solo lectura → espera → `SIGTERM` → `SIGKILL` (solo si TERM falla y se confirma) → retirada de locks huérfanos → reparación por gestor → verificación. Usa `stk_header.sh`, bitácora central y menús FZF con fallback textual.
* **Seguridad:** El lock nunca se retira con un PID vivo; jamás se señalizan procesos en estado D/I/Z/X; PID 1 y el propio módulo quedan fuera; `rpm-ostree` se trata como transacción aparte; sin TTY no se ejecuta nada destructivo. Cada acción crítica se registra con `LOG_WARN`/`LOG_ERR`.
* **Integración:** Nueva opción **Mantenimiento → 5. Desbloqueo guiado de gestores** (Volver pasa a 6), wrapper `ejecutar_unlock4me()` y flag `-U, --unlock`. El preflight del modo auto añade una pista hacia UNLOCK4ME cuando el gestor sigue bloqueado, sin auto-reparar.
* **No incluido (a propósito):** No reinicia servicios ni el sistema; no modifica `stk.sh`.

### 📝 v7.1.2
* **Corrección de cuelgues en actualización manual:** Los comandos de gestores/Flatpak/Snap en modo manual se ejecutan con `</dev/null` y timeouts, evitando bloqueos por prompts inesperados (caso reportado: Flatpak en Arch).

### 📝 v7.1.1
* **Manual multi-distro real:** El menú de actualización manual adapta opciones al gestor detectado (APT, DNF, Pacman, Zypper, APK, rpm-ostree/inmutable). Oculta acciones no soportadas (p. ej. reparación dpkg solo en APT, autoremove/caché según gestor) y ajusta etiquetas de estrategia/simulación.
* **UI coherente por gestor:** Resumen, previews y menús personalizados muestran solo opciones aplicables al sistema actual, evitando mezclas entre gestores.

### 📝 v7.1.0
* **Modo auto directo:** Se elimina el checklist interactivo. El modo auto ejecuta directamente un flujo seguro y práctico: actualización, limpieza segura, auditoría y revisión de servicios, con lock, preflight, snapshot y bitácora.
* **Actualización manual profesional:** La selección se traslada a `Software y actualizaciones → Actualización manual profesional`. Incluye perfiles **Personal**, **Servidor** y **Personalizado**, con estrategia `upgrade`/`full-upgrade`/simulación, Flatpak/Snap, autoremove, limpieza de caché, política de reparación dpkg (APT) y revisión final de reinicio/servicios.
* **Perfiles seguros por defecto:** El auto mantiene `upgrade` sin acciones destructivas; el manual requiere confirmación previa y respeta compatibilidad legacy para callers que no configuren el nuevo perfil manual.

### 📝 v7.0.0
* **Actualizaciones más robustas:** Separación clara entre modo automático directo (no interactivo, perfil seguro: `upgrade`, sin reparación automática, sin acciones destructivas) y actualización manual profesional (menú con perfiles Personal/Servidor/Personalizado, estrategia `upgrade`/`full-upgrade`/simulación, Flatpak/Snap, autoremove, caché y política de reparación dpkg). APT con timeouts de red/bloqueo y `NEEDRESTART_MODE=a` en auto; timeouts por fase con `SIGKILL` de respaldo. `AUTO_APT_METODO=full-upgrade` permite activar explícitamente el modo más agresivo en el perfil auto.
* **Menú principal reorganizado:** Enlaces directos para **Modo auto** (directo y seguro), **Dashboard** (DASH4ME) y **Auditoría rápida**, separados por una línea atenuada que el cursor salta automáticamente (`focus:transform`) de los submenús **Información** (antes Monitorización; sin DASH4ME, con bitácora e historial de actualizaciones), **Seguridad**, **Administración** (Control de servicios), **Software y actualizaciones** (actualización manual profesional + gestionar programas) y **Mantenimiento** (solo limpieza y rotación de logs).
* **Consultas rápidas añadidas:** **Información** incorpora *Reinicio pendiente* (`reboot-required`, kernel instalado frente al en uso y `needrestart`) y *Ruta de bitácora* (bitácora principal, historial rotado y log del cron); **Mantenimiento** incorpora *Diagnóstico de STK* (`stk_diagnostico`, también accesible con `-d, --diagnostico`). Todas son de solo lectura.
* **Menús con previews:** Submenús de Información, Seguridad, Administración, Software y actualizaciones y Mantenimiento con previews `fzf` (altura ampliada y pista `Shift+↑/↓`), opción `Actualización manual profesional` con perfiles Personal/Servidor/Personalizado y `Limpieza auto/manual` directa.
* **Superlimpieza flexible:** `stk_limpieza` soporta `auto | completa | manual` con selección de pasos (`journal,cache,thumbnails,orphans,trash`). La papelera muestra vista previa de elementos antes de confirmar el borrado.
* **Modo auto directo:** Se elimina el checklist interactivo. El modo auto ejecuta directamente un flujo seguro: actualización, limpieza segura, auditoría y revisión de servicios. La selección de opciones se traslada a **Actualización manual profesional**, con perfiles Personal/Servidor/Personalizado y controles de estrategia, simulación, Flatpak/Snap, autoremove, caché y reparación dpkg.

### 📝 v6.6.9
* **Compatibilidad:** Nueva capa de degradación elegante en `stk_header.sh` para sobrevivir a entornos distintos (Debian con ncurses/fzf antiguos, Ghostty/Kitty/tmux, sudo con `env_reset`, sin TTY, cron, locales C).
* **Errores resueltos:** `invalid listen port: …fzf_….sock` (fzf < 0.66 no entiende sockets UNIX en `--listen`) y `'xterm-ghostty': unknown terminal type` (terminfo ausente + `clear`/`tput`).
* **Menús:** `stk_fzf_ejecutar` centraliza todas las selecciones: retira opciones no soportadas, aísla `FZF_DEFAULT_OPTS`, ofrece menú textual sin TTY/sin fzf y reintenta con opciones mínimas solo ante error real de fzf.
* **Módulos:** `hard4me`, `jobs4me`, `dash4me`, `proc4me`, `stop4me`, `stk_cron`, `install4me` y `localscan4me` cargan la capa y usan secuencias ANSI en lugar de `tput`.
* **Diagnóstico:** Nuevo flag `-d, --diagnostico`, avisos deduplicados y resumen de compatibilidad al salir. Pruebas en `tests/compat.sh` (23 PASS).

### 📝 v6.6.8
* **Corrección:** `hard4me.sh` v1.2 restaura `--header` en el explorador FZF (`f`), que se había quedado sin logo al eliminar `logo_texto` durante la migración a `stk_header.sh`. La cabecera viva sigue refrescándose con `stk_header_cmd`.
* **Mejora:** Con un solo disco detectado, `[f]` muestra el detalle en árbol directamente en pantalla; con varios discos se abre FZF con preview.

### 📝 v6.6.7
* **Unificación:** `hard4me.sh` (v1.1) adopta `stk_header.sh`, la misma cabecera responsive de `install4me`: `stk_init`, `stk_header`, `stk_salir` y `stk_header_cmd` para la cabecera viva del explorador FZF. Se retiran la paleta, el logo y las utilidades de ancho duplicadas.
* **Corrección:** `stk_header.sh` recorta el título con variantes cortas cuando no cabe en modo normal (p. ej. 60 columnas), evitando desbordes también en install4me.
* **Robustez:** La tecla `[d]` usa solo rutas seguras (`/home`, `/var`, `/tmp`, `/root`, `/opt`, `/srv`) con `du -x`, `timeout -k` y sin `/` por defecto; si `timeout` no está disponible se omite con aviso en lugar de colgarse.
* **Vista:** Dashboard adaptable al ancho real: tablas compactas, separadores dinámicos y secciones vacías ocultas con nota; verificado de 48 a 120 columnas sin desbordes. En modo básico (sin SMART/NVMe) el estado muestra **DATOS PARCIALES**.

### 📝 v6.6.6
* **Nuevo:** `hard4me.sh` (v1.0), dashboard de análisis y monitorización del disco con el mismo estilo que JOBS4ME: logo animado, cabecera viva de FZF, redibujo sin parpadeo y modo sin TTY.
* **Discos:** Inventario `lsblk`, tipo SSD/HDD/NVMe y bus, salud SMART (`smartctl`) y NVMe (`nvme smart-log`) con veredictos explicados (sectores reasignados/pendientes, temperatura, vida restante, errores, autotest), capacidad e inodos, rendimiento desde `/proc/diskstats`, capas LVM/mdadm/Btrfs/ZFS/LUKS/swap y temperatura.
* **Seguridad:** Solo lectura: no lanza auto-tests, scrubs ni reparaciones. No exige root (degrada a `N/D` con nota). Si faltan `smartctl`/`nvme-cli`, pregunta `s/N` antes de instalar con el gestor nativo; sin TTY nunca instala.
* **Interacción:** Teclas `[f]` explorar con preview en árbol, `[d]` top de espacio por directorios y archivos grandes con `timeout`, `[r]` refrescar, `[i]` informe en `/var/log/hard4me/` y `[q]` salir.
* **Integración:** Nueva opción **Monitorización → 4. Análisis de Disco (HARD4ME)**, flag `-D, --disk` y `ejecutar_hard4me()` en `stk.sh`.

### 📝 v6.6.5
* **Seguridad:** La limpieza del Modo Auto pasa a ser segura y transparente: solo cachés, logs (7 días) y miniaturas. Fuera del auto se eliminaron `install -f -y` y `autoremove --purge -y`; la papelera y el `autoremove` viven en la limpieza completa con confirmación.
* **Informe:** Se eliminan `last_auto.json` y `auto_history.jsonl` y la dependencia de `jq` en el informe. El resumen incorpora preflight, incidencias de actualización, kernel pendiente y `needrestart`; todos los avisos se registran ahora en la bitácora.
* **Unificación:** Nueva `stk_auto_lib.sh` con una sola implementación de lock, preflight, snapshot, actualización, limpieza, auditoría y servicios para `stk.sh` y el wrapper del cron, con umbrales y lock compartidos.
* **Notificaciones:** El wrapper del cron ya no instala `libnotify`, lee el último bloque completo del resumen (antes se perdían los resultados) y envía por DBus con `runuser`/`sudo -u` sin depender de `DISPLAY`.
* **Bitácora:** La rotación conserva el historial en `LOG_FILE.1` en lugar de vaciar el archivo.

### 📝 v6.6.4
* **Nuevo:** Integración de `install4me.sh` (v2.5.0) en el menú **Software** como opción 2. Instala por categorías desde repositorios nativos, Flatpak, GitHub Releases y AUR, con soporte para sistemas inmutables (`rpm-ostree`).
* **Adaptación:** `install4me` usa ahora la paleta de colores FZF de STK, `--border-label` en sus menús y el log central `/var/log/stk_mantenimiento.log` con etiqueta `[INSTALL4ME]`.
* **Menú:** El submenú de Software queda como `1. Actualización`, `2. Instalador por categorías`, `3. Instalar / Desinstalar programa` (submenú con las funciones rápidas ya existentes) y `4. Volver`.
* **Nuevo:** Biblioteca `stk_header.sh` para cabeceras responsive compartidas: barra llena adaptativa, medición con `wc -L`, tres modos según ancho/alto y paleta/Menús FZF centralizados. `install4me` es el primer módulo migrado.
* **Estilo:** El logo superior usa colores rotativos por segmentos y lleva `By: DanSanMar` en la barra, en lugar de repetirlo en las líneas inferiores.

### 📝 v6.6.3
* **Versión:** Alineación del número de versión del script.

### 📝 v6.6.2
* **Corrección:** La comprobación de salida a Internet usaba un único destino (`1.1.1.1` por ICMP) y mostraba «sin salida» en redes donde ese host no responde. Se unifica en la función `comprobar_salida_internet()`, con los tres métodos de dash4me: TCP a `1.1.1.1:53`, ICMP a `8.8.8.8` y HTTP como último recurso.
* **Mejora:** El dashboard bajo el logo muestra únicamente `✔` o `⚠ sin red`, sin detalles del método, mientras que **Información de red** sí indica el método y la latencia (p. ej. `✔ conectado (8.8.8.8, 9.05 ms)`).
* **Corrección:** El informe JSON del Modo Auto se genera ahora con `jq` en lugar de concatenar cadenas, evitando errores con comillas, acentos y caracteres especiales.
* **Corrección:** La eliminación de paquetes huérfanos en `pacman` usa un array con `mapfile` para manejar varios resultados sin problemas de expansión.
* **Mejora:** El umbral de binarios SUID en la auditoría es configurable mediante `AUTO_LIMITE_SUID` (por defecto 60).
* **Menú:** Nueva sección **2. Seguridad** en el menú principal. PROC4ME, auditoría de seguridad y el gestor de UFW se mudan desde Monitorización, que ahora contiene rendimiento, red y análisis de servicios.
* **Nuevo:** `jobs4me.sh`, dashboard de análisis (sin menú, sin exigir root) con top de consumo, timers, cron, veredictos interpretados y explorador FZF con detalle en árbol de cada servicio. Integrado en Monitorización como **3. Análisis de Servicios**.
* **Corrección (JOBS4ME v1.1):** El redibujado cada 3 segundos ya no parpadea. Se calculan los datos antes de mover el cursor y se usa la misma técnica de `dash4me`: `\e[H` sin borrar, `\e[K` por línea y `\e[J` al final.

### 📝 v6.6.1
* **Corrección:** El mini-dashboard vuelve a mostrarse en la cabecera de todos los menús (se había perdido al quitar las líneas de separación).
* **Mejora:** La cabecera lleva una línea separadora bajo el logo y el `uptime` se muestra al final de la línea de seguridad, junto a Red.
* **Mejora:** Dashboard tipo semáforo, al estilo de dash4me: carga CPU en porcentaje, RAM, disco `/` y temperatura con verde (correcto), naranja (sobre la media) y rojo (peligroso), con ✔ verde o ⚠ de aviso. Se eliminan los textos “ok”, “activo” y “conectado”.
* **Corrección:** Los menús FZF ya no se quedan esperando hasta 3 segundos al salir. El refresco de la cabecera usa ahora un `sleep` interrumpible, por lo que abrir un submenú es inmediato.
* **Mejora:** Dashboard rediseñado con métricas dinámicas y útiles: carga del sistema, uso de RAM, disco `/` y temperatura. El bloque de seguridad (servicios fallidos, firewall, SSH y red) se cachea 180 segundos y se refresca en segundo plano, sin bloquear el menú.
* **Mejora:** La detección de posibles reverse shells sale del dashboard y pasa a la auditoría de seguridad, donde se explica con más contexto.
* **Mejora:** Se elimina la comprobación de `fzf --help` en cada menú y la caché del dashboard se precalienta al arrancar. El `ping` inicial usa timeout de 1 segundo.
* **Mejora:** `Listar usuarios` ya no hace una pausa de 2 segundos por cada usuario.

### 📝 v6.6.0
* **Nuevo:** Cabecera animada en todos los menús FZF: el logo (`STK`, `ALL4ME` y versión) cambia de color cada 3 segundos y el reloj se actualiza en vivo.
* **Mejora:** El dashboard de estado se cachea 30 segundos para refrescar la cabecera sin lanzar comprobaciones costosas en cada ciclo.
* **Nuevo:** Modo Auto con checklist `fzf` para elegir los pasos (actualización, limpieza, auditoría y servicios). Sin terminal interactiva se ejecutan todos.
* **Nuevo:** Preflight del modo auto: red, espacio libre, gestor de paquetes ocupado y batería. La actualización se omite si no es seguro ejecutarla, sin detener el resto.
* **Nuevo:** Snapshot previo con `snapper`, `timeshift` o respaldo de la lista de paquetes en `/var/lib/stk/snapshots/`.
* **Nuevo:** Lock exclusivo (`flock`) contra ejecuciones simultáneas y timeouts configurables por paso.
* **Nuevo:** Auditoría ampliada: `unattended-upgrades`, `fail2ban`, endurecimiento SSH, reglas `NOPASSWD`, archivos *world-writable* y puertos sensibles expuestos.
* **Nuevo:** Detección de reinicio pendiente, kernel nuevo instalado y servicios que necesitan reinicio (`needrestart`).
* **Nuevo:** Informe JSON en `/var/lib/stk/last_auto.json`, historial `auto_history.jsonl` y códigos de salida (`0` OK, `1` avisos, `2` error, `3` ya en ejecución).
* **Corrección:** El paso de limpieza vuelve a ejecutarse y ahora informa del espacio liberado; corregido el recuento de paquetes actualizados en `pacman`.

### 📝 v6.5.2
* **Mejora:** Cabecera y menús con marco global estilo PROC4ME, opciones visibles sin deslizamiento y colores unificados en todos los FZF.
* **Mejora:** La cabecera se adapta al alto de la terminal: en pantallas pequeñas se recorta para no cortar las opciones del menú.
* **Mejora:** El dashboard sustituye el recuento de puertos por un aviso de posibles reverse shells (`✔ ninguna` / `⚠ N sospechosa(s)`).
* **Mejora:** `By: DanSanMar` pasa a la línea de versión, el marco muestra `SYSTEM TOOL KIT` y el título `STK - ALL4ME`. Se elimina la palabra “Dashboard” y el gestor de paquetes de la cabecera.
* **Mejora:** Información de red más clara: latencia, servidores DNS, tipo de interfaz, MAC, IPv4/IPv6, tráfico RX/TX y detalle Wi-Fi (SSID, señal y calidad), con las interfaces físicas primero.

### 📝 v6.5.0
* **Nuevo:** Logo de cabecera renovado al estilo PROC4ME, con paleta de colores dinámica cada 5 segundos.
* **Nuevo:** Dashboard rápido en el menú principal y submenús: servicios fallidos, puertos a la escucha, temperatura, UFW, SSH e Internet.
* **Nuevo:** PROC4ME integrado en Monitorización → Procesos y Amenazas.
* **Nuevo:** Notificaciones de tareas Cron activables o desactivables desde el gestor de tareas automáticas.

### 📝 v6.0.0
* **Nuevo:** Soporte para sistemas inmutables basados en OSTree (`rpm-ostree`): Fedora Silverblue, Kinoite y COSMIC Atomic.
* **Mejora:** Detección automática del entorno inmutable e instalación de dependencias con `rpm-ostree` (`--apply-live`), con preparación de capas y aviso de reinicio cuando es necesario.
* **Mejora:** Ramas específicas de `rpm-ostree` para actualizar el sistema, instalar/desinstalar programas, limpiar metadatos y ejecutar el modo automático.
* **Módulo UFW:** `stop4me.sh` instala UFW con `rpm-ostree` y avisa si hace falta reiniciar.
* **Nuevo:** Opción **Notificaciones** en el gestor de tareas automáticas para activar o desactivar los avisos de escritorio de Cron sin tocar las tareas programadas.

### 📝 v5.9.7
* **Nuevo:** Soporte para ejecución directa por línea de comandos mediante banderas CLI (`-m`, `-a`, `-u`, `-c`, `-l`, `-b`, `-A`, `-d/--diagnostico`, `-v`, `-h`).
* **Mejora:** Sistema interactivo de ayuda (`--help`) para recordar el uso de las flags desde la terminal.
* **Optimización:** Resolución dinámica y creación de enlace simbólico de compatibilidad para el intérprete de JavaScript (`js`).

### 📝 v5.9.4
* **Nuevo:** Integración completa de UFW Firewall Manager dentro del menú de auditoría.
* **Mejora:** Menús optimizados para la gestión de reglas y auditoría de tráfico en tiempo real.
* **Seguridad:** Detección de escaneos de puertos y bloqueos ante intentos de fuerza bruta.

### 📝 v5.9.1
* **Nuevo:** Integración del ejecutor rápido `modo_auto` para mantenimiento automatizado y auditoría integral del sistema.
* **Mejora:** Detección inteligente de gestores de paquetes principales (`apt`, `pacman`, `dnf`, `zypper`) y secundarios (`flatpak`, `snap`).
* **Optimización:** Limpieza profunda con cálculo dinámico de espacio en disco recuperado y gestión de `journalctl`.
* **Seguridad:** Evaluación de seguridad con sistema de puntuación porcentual y verificación del estado de servicios en `systemd`.

### 📝 v5.8.5
* **Nuevo:** Función de creación de usuarios con gestión de permisos y modificación de perfiles.
* **Mejora:** Menús `fzf` unificados para los dos sistemas de backups (Local y COPY4ME).
* **Optimización:** Mejoras visuales y mayor robustez para la detección de distros.
* **Seguridad:** Implementación de auditoría de seguridad del sistema extendida.

### 📝 v5.7
* **Nuevo:** Función de borrado manual de backups directamente desde la interfaz.
* **Mejora:** Menús `fzf` con previsualización de información del sistema en tiempo real.
* **Optimización:** Refactorización del código de detección de IP pública para evitar bloqueos por DNS.
* **Seguridad:** Implementación de rotación automática de logs por tamaño.

---
**Autor:** [DanSanMar](https://github.com/DanSanMar)  
**Descripción:** Herramienta integral de mantenimiento para Linux.

> **Nota:** Este script se distribuye "tal cual", con el objetivo de facilitar la administración, pero siempre se recomienda revisar las rutas de backup personalizadas antes de procesos masivos.
