# ==============================================================================
# stk_menu_lib.sh - submenús de STK
# Requiere stk_ui_lib.sh y las funciones de acción de stk.sh.
# ==============================================================================

# --- SUBMENÚ INFORMACIÓN (consultar; el monitor en vivo está en Dashboard) ---
menu_informacion() {
    while true; do
        stk_limpiar
        local preview_info='
            sel="$1"
            case "${sel%%.*}" in
                1)
                    printf "\033[1;36m🌐 RED E INTERFACES\033[0m\n\n"
                    printf "Información de red y auditoría de exposición local.\n\n"
                    printf "\033[33mIncluye:\033[0m\n"
                    printf "  • IP, gateway, DNS y estado de Internet\n"
                    printf "  • Detalle por interfaz (RX/TX, Wi-Fi)\n"
                    printf "  • Inventario de dispositivos y red (LOCALSCAN4ME)\n\n"
                    printf "\033[32mUso:\033[0m Diagnóstico rápido de conectividad e inventario de red.\n"
                    ;;
                2)
                    printf "\033[1;36m⚙️ ESTADO DE SERVICIOS Y TAREAS\033[0m\n\n"
                    printf "Dashboard de servicios y tareas (JOBS4ME).\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Servicios systemd y su estado\n"
                    printf "  • Tareas programadas / cron\n\n"
                    printf "\033[32mUso:\033[0m Consultar fallos o cargas anómalas.\n"
                    ;;
                3)
                    printf "\033[1;36m💽 DISCO Y ALMACENAMIENTO\033[0m\n\n"
                    printf "Dashboard de discos (HARD4ME).\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Salud SMART/NVMe y temperatura\n"
                    printf "  • Uso, inodos, rendimiento y capas\n\n"
                    printf "\033[32mUso:\033[0m Anticipar problemas de almacenamiento.\n"
                    ;;
                4)
                    printf "\033[1;36m📜 BITÁCORA DE STK\033[0m\n\n"
                    printf "Historial completo de eventos de STK.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Acciones del sistema y mantenimiento\n"
                    printf "  • Advertencias y errores\n"
                    printf "  • Cambios de usuarios, servicios y permisos\n\n"
                    printf "\033[32mUso:\033[0m Vista general para auditar lo que hizo STK.\n"
                    ;;
                5)
                    printf "\033[1;36m📦 HISTORIAL DE ACTUALIZACIONES\033[0m\n\n"
                    printf "Vista filtrada solo de actualizaciones.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Actualizaciones de paquetes y sistema\n"
                    printf "  • Errores/incidencias de gestores\n"
                    printf "  • Resultados de apt/dnf/pacman/zypper/rpm-ostree\n\n"
                    printf "\033[32mUso:\033[0m Más rápido para revisar problemas de updates.\n"
                    ;;
                6)
                    printf "\033[1;36m🔄 REINICIO PENDIENTE\033[0m\n\n"
                    printf "Consulta rápida y de solo lectura.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Marca reboot-required y paquetes implicados\n"
                    printf "  • Kernel instalado frente al kernel en uso\n"
                    printf "  • Servicios que needrestart marca para reiniciar\n\n"
                    printf "\033[32mUso:\033[0m Saber si conviene reiniciar antes de seguir.\n"
                    ;;
                7)
                    printf "\033[1;36m🔧 INFORMES DE REPARACIÓN\033[0m\n\n"
                    printf "Bitácora e informes de REPAIR4ME/UNLOCK4ME.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Últimas entradas [REPAIR4ME]/[UNLOCK4ME]\n"
                    printf "  • Informes guardados en /var/log/repair4me\n"
                    printf "  • Permite abrir un informe sin salir de STK\n\n"
                    printf "\033[32mUso:\033[0m Revisar qué verificó o reparó REPAIR4ME.\n"
                    ;;
                8)
                    printf "\033[1;36m📄 RUTA DE BITÁCORA\033[0m\n\n"
                    printf "Dónde se guarda el historial de STK.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Ruta de la bitácora principal\n"
                    printf "  • Historial rotado (.1) y bitácora del cron\n\n"
                    printf "\033[32mUso:\033[0m Copiar o abrir el fichero a mano.\n"
                    ;;
                9)
                    printf "\033[1;36m↩ VOLVER\033[0m\n\n"
                    printf "Regresa al menú principal.\n"
                    ;;
            esac'
        accion=$(echo -e "1. 🌐 Red e interfaces\n2. ⚙️ Estado de servicios y tareas (JOBS4ME)\n3. 💽 Disco y almacenamiento (HARD4ME)\n4. 📜 Bitácora de STK\n5. 📦 Historial de actualizaciones\n6. 🔄 Reinicio pendiente\n7. 🔧 Informes de reparación (REPAIR4ME)\n8. 📄 Ruta de bitácora\n9. ↩ Volver" | \
            stk_fzf preview "Seleccione" "INFORMACIÓN" "$preview_info")
        if [[ $? -ne 0 || "$accion" == *"Volver"* ]]; then break; fi
        case ${accion%%.*} in
            1)
                # --- SUBMENÚ FUSIONADO DE REDES ---
                while true; do
                    stk_limpiar
                    local preview_red='
                        sel="$1"
                        case "${sel%%.*}" in
                            1)
                                printf "\033[1;36m🌐 INFORMACIÓN DE RED\033[0m\n\n"
                                printf "Resumen de conectividad del equipo.\n\n"
                                printf "\033[33mMuestra:\033[0m\n"
                                printf "  • Interfaz activa, IP local/pública\n"
                                printf "  • Puerta de enlace, DNS, estado Internet\n"
                                printf "  • Detalle por interfaz (RX/TX, Wi-Fi)\n"
                                ;;
                            2)
                                printf "\033[1;36m🖧 LOCALSCAN4ME · LOCAL NETWORK DASHBOARD\033[0m\n\n"
                                printf "Dashboard avanzado de la red local (solo lectura).\n\n"
                                printf "\033[33mMuestra:\033[0m\n"
                                printf "  • Interfaces, gateway, DNS y tráfico RX/TX\n"
                                printf "  • Inventario de hosts con MAC y fabricante\n"
                                printf "  • Resumen por red, fabricantes y topología\n"
                                ;;
                            3)
                                printf "\033[1;36m↩ VOLVER\033[0m\n\nRegresa a Información.\n"
                                ;;
                        esac'
                    red_accion=$(echo -e "1. 🌐 Información de red\n2. 🖧 Local Network Dashboard (LOCALSCAN4ME)\n3. ↩ Volver" | \
                        stk_fzf preview "Seleccione" "REDES Y PUERTOS" "$preview_red")
                    if [[ $? -ne 0 || "$red_accion" == *"Volver"* ]]; then break; fi
                    case ${red_accion%%.*} in
                        1) mostrar_info_red ;;
                        2) ejecutar_localscan4me ;;
                    esac
                done
                ;;
            2) ejecutar_jobs4me ;;
            3) ejecutar_hard4me ;;
            4) ver_logs ;;
            5) ver_logs_actualizaciones ;;
            6) stk_estado_reinicio ;;
            7) ver_logs_repair4me ;;
            8) stk_ruta_bitacora ;;
        esac
    done
}
# --- SUBMENÚ SEGURIDAD ---
menu_seguridad() {
    while true; do
        stk_limpiar
        local preview_sec='
            sel="$1"
            case "${sel%%.*}" in
                1)
                    printf "\033[1;36m🔍 ANÁLISIS DE PROCESOS\033[0m\n\n"
                    printf "Investigador de procesos y amenazas (PROC4ME).\n\n"
                    printf "\033[33mPermite:\033[0m\n"
                    printf "  • Revisar procesos en ejecución\n"
                    printf "  • Detectar comportamientos sospechosos\n"
                    printf "  • Inspeccionar consumo y origen\n"
                    ;;
                2)
                    printf "\033[1;36m🛡️ AUDITORÍA DE SEGURIDAD\033[0m\n\n"
                    printf "Revisión de seguridad del sistema.\n\n"
                    printf "\033[33mComprueba:\033[0m\n"
                    printf "  • Usuarios, contraseñas y privilegios\n"
                    printf "  • Puertos, firewall y SSH\n"
                    printf "  • SUID, MAC, parámetros del kernel\n\n"
                    printf "\033[32mResultado:\033[0m Puntuación y sugerencias de acción.\n"
                    ;;
                3)
                    printf "\033[1;36m🔎 AUDITORÍA DE RED CON NMAP\033[0m\n\n"
                    printf "Local Nmap Audit (LOCALNMAP4ME): auditoría de seguridad de la red local.\n\n"
                    printf "\033[33mComprueba:\033[0m\n"
                    printf "  • Dispositivos y router/gateway de la red\n"
                    printf "  • Puertos y servicios expuestos (perfiles Nmap)\n"
                    printf "  • Telnet, FTP, RDP, VNC, UPnP, TR-069 y TLS débil\n"
                    printf "\033[32mResultado:\033[0m resumen claro (ALTO/MEDIO/INFO) e informe TXT/MD.\n"
                    printf "\033[31mAviso:\033[0m solo en redes propias o autorizadas. nmap se instala bajo pregunta.\n"
                    ;;
                4)
                    printf "\033[1;36m🔥 GESTOR DE FIREWALL UFW\033[0m\n\n"
                    printf "Control del cortafuegos (STOP4ME).\n\n"
                    printf "\033[33mPermite:\033[0m\n"
                    printf "  • Ver estado y reglas UFW\n"
                    printf "  • Gestionar puertos y perfiles\n"
                    printf "  • Detectar tráfico sospechoso\n"
                    ;;
                5)
                    printf "\033[1;36m↩ VOLVER\033[0m\n\n"
                    printf "Regresa al menú principal.\n"
                    ;;
            esac'
        accion=$(echo -e "1. 🔍 Análisis de Procesos\n2. 🛡️ Auditoría de Seguridad\n3. 🔎 Auditoría de red con Nmap (LOCALNMAP4ME)\n4. 🔥 Gestor de Firewall UFW\n5. ↩ Volver" | \
            stk_fzf preview "Seleccione" "SEGURIDAD" "$preview_sec")
        if [[ $? -ne 0 || "$accion" == *"Volver"* ]]; then break; fi
        case ${accion%%.*} in
            1) ejecutar_proc4me ;;
            2) auditoria_seguridad ;;
            3) ejecutar_localnmap4me ;;
            4) ejecutar_stop4me ;;
        esac
    done
}
# --- SUBMENÚ SOFTWARE Y ACTUALIZACIONES ---
menu_software() {
    while true; do
        stk_limpiar
        local preview_soft='
            sel="$1"
            case "${sel%%.*}" in
                1)
                    printf "\033[1;36m🔄 ACTUALIZACIÓN MANUAL PROFESIONAL\033[0m\n\n"
                    printf "Menú de actualización con perfiles y opciones profesionales.\n\n"
                    printf "\033[33mPerfiles:\033[0m\n"
                    printf "  • Personal: conservador y práctico\n"
                    printf "  • Servidor: estabilidad y control\n"
                    printf "  • Personalizado: tú eliges cada opción\n\n"
                    printf "\033[33mOpciones:\033[0m\n"
                    printf "  • Estrategia: upgrade / full-upgrade / simulación\n"
                    printf "  • Flatpak, Snap, autoremove, caché\n"
                    printf "  • Reparación dpkg y revisión final\n\n"
                    printf "\033[32mUso:\033[0m Control profesional para equipo personal o servidor.\n"
                    ;;
                2)
                    printf "\033[1;36m🔧 REPARAR GESTOR (REPAIR4ME)\033[0m\n\n"
                    printf "Verificación/reparación y resolución de conflictos de archivos.\n\n"
                    printf "\033[33mIncluye:\033[0m\n"
                    printf "  • Verificación de integridad según distro (dpkg, rpm, pacman, apk)\n"
                    printf "  • Reparación guiada: configure -a, -f install, rebuilddb, fix\n"
                    printf "  • Reinstalación guiada de paquetes con incidencias\n"
                    printf "  • Conflictos pacman «existe en el sistema de archivos»: aviso, backup previo verificado, --overwrite exacto y borrado condicional del backup\n\n"
                    printf "\033[32mUso:\033[0m Antes de actualizar o instalar. Requiere root.\n"
                    ;;
                3)
                    printf "\033[1;36m📦 GESTIONAR PROGRAMAS\033[0m\n\n"
                    printf "Instalación y desinstalación de software.\n\n"
                    printf "\033[33mIncluye:\033[0m\n"
                    printf "  • Instalador por categorías (INSTALL4ME)\n"
                    printf "  • Instalar un paquete por nombre\n"
                    printf "  • Desinstalar un paquete existente\n\n"
                    printf "\033[32mUso:\033[0m Elige el modo que mejor encaje.\n"
                    ;;
                4)
                    printf "\033[1;36m↩ VOLVER\033[0m\n\n"
                    printf "Regresa al menú principal.\n"
                    ;;
            esac'
        accion=$(echo -e "1. 🔄 Actualización manual profesional\n2. 🔧 Reparar gestor (REPAIR4ME)\n3. 📦 Gestionar programas\n4. ↩ Volver" | \
            stk_fzf preview "Seleccione" "SOFTWARE Y ACTUALIZACIONES" "$preview_soft")
        if [[ $? -ne 0 || "$accion" == *"Volver"* ]]; then break; fi
        case ${accion%%.*} in
            1) Actualizar_sistema ;;
            2) ejecutar_repair4me ;;
            3)
                # Instalador por categorías + gestión rápida por nombre.
                while true; do
                    stk_limpiar
                    accion_inst=$(echo -e "1. 📦 Instalador por categorías (INSTALL4ME)\n2. ➕ Instalar por nombre\n3. ➖ Desinstalar por nombre\n4. ↩ Volver" | stk_fzf_menu "Seleccione" "GESTIONAR PROGRAMAS")
                    if [[ $? -ne 0 || "$accion_inst" == *"Volver"* ]]; then break; fi
                    case ${accion_inst%%.*} in
                        1) ejecutar_install4me ;;
                        2) instalar_programa ;;
                        3) desinstalar_programa ;;
                    esac
                done
                ;;
        esac
    done
}
# --- SUBMENÚ ADMINISTRACIÓN ---
menu_administracion() {
    while true; do
        stk_limpiar
        local preview_admin='
            sel="$1"
            case "${sel%%.*}" in
                1)
                    printf "\033[1;36m👤 GESTIÓN DE USUARIOS\033[0m\n\n"
                    printf "Administración de cuentas del sistema.\n\n"
                    printf "\033[33mPermite:\033[0m\n"
                    printf "  • Listar usuarios humanos\n"
                    printf "  • Crear usuarios y asignar permisos\n"
                    printf "  • Modificar roles (estándar/admin)\n"
                    printf "  • Eliminar usuarios\n"
                    ;;
                2)
                    printf "\033[1;36m⚙️ CONTROL DE SERVICIOS (SYSTEMD)\033[0m\n\n"
                    printf "Acción sobre servicios systemd (a diferencia del estado en Información).\n\n"
                    printf "\033[33mPermite:\033[0m\n"
                    printf "  • Ver servicios fallidos/activos\n"
                    printf "  • Reiniciar, detener o ver estado\n"
                    printf "  • Consultar logs (journalctl)\n"
                    printf "  • Habilitar/deshabilitar en arranque\n"
                    ;;
                3)
                    printf "\033[1;36m💾 GESTIÓN DE BACKUPS\033[0m\n\n"
                    printf "Copias de seguridad locales y perfiles.\n\n"
                    printf "\033[33mPermite:\033[0m\n"
                    printf "  • Crear backups comprimidos (.tar.gz)\n"
                    printf "  • Restaurar, inspeccionar o eliminar backups\n"
                    printf "  • Sincronización con COPY4ME/rsync\n"
                    ;;
                4)
                    printf "\033[1;36m↩ VOLVER\033[0m\n\n"
                    printf "Regresa al menú principal.\n"
                    ;;
            esac'
        accion=$(echo -e "1. 👤 Gestión de Usuarios\n2. ⚙️ Control de servicios (systemd)\n3. 💾 Gestión de Backups\n4. ↩ Volver" | \
            stk_fzf preview "Seleccione" "ADMINISTRACIÓN" "$preview_admin")
        if [[ $? -ne 0 || "$accion" == *"Volver"* ]]; then break; fi
        case ${accion%%.*} in
            1) gestionar_usuarios ;;
            2) gestionar_servicios ;;
            3) hacer_backup ;;
        esac
    done
}
# --- SUBMENÚ HERRAMIENTAS (solo acciones; las consultas están en Información) ---
menu_mantenimiento() {
    while true; do
        stk_limpiar
        local preview_mant='
            sel="$1"
            case "${sel%%.*}" in
                1)
                    printf "\033[1;36m🧹 LIMPIEZA AUTO\033[0m\n\n"
                    printf "Ejecuta todos los pasos de limpieza directamente.\n\n"
                    printf "\033[33mIncluye:\033[0m\n"
                    printf "  • Logs del journal antiguos\n"
                    printf "  • Caché de gestores de paquetes\n"
                    printf "  • Miniaturas antiguas\n"
                    printf "  • Paquetes huérfanos/dependencias\n"
                    printf "  • Papelera de usuarios (pide confirmación)\n\n"
                    printf "\033[32mUso:\033[0m Rápido, sin elegir pasos.\n"
                    ;;
                2)
                    printf "\033[1;36m✋ LIMPIEZA MANUAL\033[0m\n\n"
                    printf "Tú eliges qué pasos ejecutar.\n\n"
                    printf "\033[33mPasos disponibles:\033[0m\n"
                    printf "  • Journal\n  • Caché de paquetes\n  • Miniaturas\n"
                    printf "  • Huérfanos/dependencias\n  • Papelera\n\n"
                    printf "\033[32mUso:\033[0m Control fino cuando no quieres limpiar todo.\n"
                    ;;
                3)
                    printf "\033[1;36m🔄 ROTAR LOGS\033[0m\n\n"
                    printf "Mantenimiento del archivo de bitácora.\n\n"
                    printf "\033[33mHace:\033[0m\n"
                    printf "  • Comprueba el tamaño de /var/log/stk_mantenimiento.log\n"
                    printf "  • Si supera el límite, rota y conserva historial en .1\n"
                    printf "  • Reafirma permisos seguros del log\n\n"
                    printf "\033[32mUso:\033[0m Evita que la bitácora crezca sin control.\n"
                    ;;
                4)
                    printf "\033[1;36m🔧 DIAGNÓSTICO DE STK\033[0m\n\n"
                    printf "Compatibilidad de la terminal con STK.\n\n"
                    printf "\033[33mMuestra:\033[0m\n"
                    printf "  • Sistema, Bash, TERM y TTY detectados\n"
                    printf "  • Versión/capacidades de fzf y sockets\n"
                    printf "  • Temporal, bitácora y avisos activos\n\n"
                    printf "\033[32mUso:\033[0m Depurar menús o ejecutar STK por soporte.\n"
                    ;;
                5)
                    printf "\033[1;36m🔓 DESBLOQUEO GUIADO DE GESTORES\033[0m\n\n"
                    printf "Cuando apt/dpkg, dnf, pacman, zypper, apk o rpm-ostree quedan bloqueados.\n\n"
                    printf "\033[33mHace (siempre con confirmación s/N):\033[0m\n"
                    printf "  • Diagnostica procesos, locks, estado y usuario (solo lectura)\n"
                    printf "  • Espera hasta 60 s y propone TERM -> KILL si hace falta\n"
                    printf "  • Retira locks SOLO si no hay ningún PID vivo\n"
                    printf "  • Repara según gestor (dpkg --configure -a, apt-get -f install, ...)\n"
                    printf "  • Verifica y registra todo en la bitácora\n\n"
                    printf "\033[31mNo hace:\033[0m matar procesos en estado D, reiniciar servicios ni reiniciar el equipo.\n\n"
                    printf "\033[32mUso:\033[0m UNLOCK4ME, guiado y multi-distro. Requiere root.\n"
                    ;;
                6)
                    printf "\033[1;36m🔐 COMPROBAR HASH DE DESCARGAS\033[0m\n\n"
                    printf "Verificador rápido de integridad (HASH4ME).\n\n"
                    printf "\033[33mHace:\033[0m\n"
                    printf "  • Selecciona el archivo descargado con FZF\n"
                    printf "  • Detecta el algoritmo por la longitud del hash pegado\n"
                    printf "  • Compara manual o desde el portapapeles (S/MD5, SHA1/256/512)\n"
                    printf "  • Muestra ✅ COINCIDE o ❌ NO COINCIDE y lo registra en la bitácora\n\n"
                    printf "\033[32mUso:\033[0m Comprobar ISOs, paquetes y descargas antes de instalarlos.\n"
                    ;;
                7)
                    printf "\033[1;36m↩ VOLVER\033[0m\n\n"
                    printf "Regresa al menú principal.\n"
                    ;;
            esac'
        accion=$(echo -e "1. 🧹 Limpieza auto\n2. ✋ Limpieza manual\n3. 🔄 Rotar logs\n4. 🔧 Diagnóstico de STK\n5. 🔓 Desbloqueo guiado de gestores\n6. 🔐 Comprobar hash de descargas (HASH4ME)\n7. ↩ Volver" | \
            stk_fzf preview "Seleccione" "HERRAMIENTAS" "$preview_mant")
        if [[ $? -ne 0 || "$accion" == *"Volver"* ]]; then break; fi
        case ${accion%%.*} in
            1) stk_limpiar; mostrar_logo; stk_limpieza completa; stk_volver_menu ;;
            2) stk_limpieza_manual_menu ;;
            3) rotar_logs ;;
            4) stk_limpiar; mostrar_logo; stk_diagnostico; stk_volver_menu ;;
            5) ejecutar_unlock4me ;;
            6) ejecutar_hash4me ;;
        esac
    done
}
