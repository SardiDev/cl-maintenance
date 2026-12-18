#!/usr/bin/env bash

# cl-maintenance
# WordPress maintenance and update script.

set -Eeuo pipefail

# Project information
CL_SCRIPT_NAME="cl-maintenance"
CL_SCRIPT_VERSION="0.1.0"

# Project paths
CL_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CL_CONFIG_DIR="${CL_SCRIPT_DIR}/config"
CL_CONFIG_FILE="${CL_CONFIG_DIR}/cl-maintenance.conf"

# Display application information.
cl_show_info() {
    echo "======================================"
    echo "  ${CL_SCRIPT_NAME} v${CL_SCRIPT_VERSION}"
    echo "  WordPress maintenance tool"
    echo "======================================"
}

# Display the main menu.
cl_show_menu() {
    echo
    echo "Instalación seleccionada: $CL_SELECTED_INSTALLATION"
    echo "Directorio de copias: $CL_BACKUP_DIR"
    echo "Formato de copias: $CL_BACKUP_FORMAT"
    echo "Nivel de compresión: $CL_COMPRESSION_LEVEL"
    echo
    echo "1. Copia completa"
    echo "2. Copia solo de la base de datos"
    echo "3. Copia de la base de datos y wp-content"
    echo "4. Consultar actualizaciones disponibles"
    echo "5. Actualizar WordPress, plugins o temas"
    echo "6. Seleccionar otra instalación o revisar configuración"
    echo "0. Salir"
}

# Handle the main menu.
cl_main_menu() {
    local option

    while true; do
        cl_show_menu

        if ! read -r -p "Selecciona una opción: " option; then
            echo
            echo "Saliendo de cl-maintenance."
            break
        fi

        case "$option" in
            1)
                if ! cl_backup_full; then
                    echo "La copia de seguridad ha fallado."
                fi
                ;;
            2)
                if ! cl_backup_database; then
                    echo "La copia de seguridad ha fallado."
                fi
                ;;
            3)
                if ! cl_backup_files; then
                    echo "La copia de seguridad ha fallado."
                fi
                ;;
            4)
                echo "Funcionalidad pendiente: consultar actualizaciones."
                ;;
            5)
                echo "Funcionalidad pendiente: menú de actualizaciones."
                ;;
            6)
                echo "Funcionalidad pendiente: selección de instalación y configuración."
                ;;
            0)
                echo "Saliendo de cl-maintenance."
                break
                ;;
            *)
                echo "Opción no válida. Inténtalo de nuevo."
                ;;
        esac
    done
}

# Check if a command is available.
cl_check_command() {
    local command_name="$1"

    if command -v "$command_name" >/dev/null 2>&1; then
        return 0
    else
        return 1
    fi
}

# Execute WP-CLI with the appropriate root option.
cl_wp() {
    if (( EUID == 0 )); then
        command wp --allow-root "$@"
    else
        command wp "$@"
    fi
}

#Check required project dependencies.
cl_check_dependencies(){
    if ! cl_check_command "wp"; then
        echo "Error: WP-CLI no está instalado."
        return 1
    fi

    if ! cl_check_command "php"; then
        echo "Error: PHP no está instalado."
        return 1
    fi

    if ! cl_check_command "tar"; then
        echo "Error: tar no está instalado."
        return 1
    fi

    if ! cl_check_command "zip"; then
        echo "Error: zip no está instalado."
        return 1
    fi

    if ! cl_check_command "unzip"; then
        echo "Error: unzip no está instalado."
        return 1
    fi
}

# Check if a directory contains a WordPress installation.
cl_is_wordpress() {
    local wordpress_path="$1"

    if [[ -f "$wordpress_path/wp-load.php" && \
          -d "$wordpress_path/wp-admin" && \
          -d "$wordpress_path/wp-includes" ]]; then
        return 0
    else
        return 1
    fi
}

# Check if two directory paths overlap.
cl_paths_overlap() {
    local first_path
    local second_path

    if ! first_path=$(realpath -m -- "$1"); then
        return 2
    fi

    if ! second_path=$(realpath -m -- "$2"); then
        return 2
    fi

    if [[ "$first_path" == "$second_path" ||
          "$first_path" == "$second_path/"* ||
          "$second_path" == "$first_path/"* ]]; then
        return 0
    fi

    return 1
}

# Detect WordPress in the current working directory.
cl_detect_current_wordpress() {
    local current_path="$PWD"

    if cl_is_wordpress "$current_path"; then
        CL_SELECTED_INSTALLATION="directorio actual"
        CL_SELECTED_PATH="$current_path"

        echo "Instalación de WordPress detectada: $current_path"
        return 0
    else
        echo "No se ha detectado WordPress en el directorio actual."
        return 1
    fi
}

# Register a new WordPress installation.
cl_register_installation() {
    local installation_name="$1"
    local installation_path="$2"
    local temp_file

    if [[ -n "${CL_INSTALLATIONS[$installation_name]+x}" ]]; then
        echo "Error: Ya existe una instalación con ese nombre."
        return 1
    fi

    if ! cl_is_wordpress "$installation_path"; then
        echo "Error: No se ha encontrado una instalación de WordPress en esa ruta."
        return 1
    fi

    if cl_paths_overlap "$CL_BACKUP_DIR" "$installation_path"; then
        echo "Error: El directorio de copias no puede coincidir con una instalación WordPress, estar dentro de ella ni contenerla."
        return 1
    else
        local path_status=$?

        if [[ "$path_status" -ne 1 ]]; then
            echo "Error: No se pudieron comparar las rutas."
            return 1
        fi
    fi

    if ! temp_file=$(mktemp "${CL_CONFIG_DIR}/.cl-maintenance.conf.XXXXXX"); then
        echo "Error: No se pudo crear el archivo temporal de configuración."
        return 1
    fi

    if ! cat -- "$CL_CONFIG_FILE" > "$temp_file"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo copiar la configuración actual."
        return 1
    fi

    if ! printf '%s=%s\n' "$installation_name" "$installation_path" >> "$temp_file"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo añadir la instalación."
        return 1
    fi

    if ! mv -- "$temp_file" "$CL_CONFIG_FILE"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo actualizar la configuración."
        return 1
    fi

    CL_INSTALLATIONS["$installation_name"]="$installation_path"
    CL_INSTALLATION_NAMES+=("$installation_name")

    echo "Instalación '$installation_name' guardada correctamente."
}

# Ask the user for a new WordPress installation.
cl_add_installation() {
    local installation_name
    local installation_path

    if ! read -r -p "Nombre para la instalación: " installation_name; then
        echo
        echo "Error: No se ha indicado ningún nombre."
        return 1
    fi

    if [[ ! "$installation_name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo "Error: El nombre solo puede contener letras, números, guiones y guiones bajos."
        return 1
    fi

    if ! read -r -p "Ruta absoluta de WordPress: " installation_path; then
        echo
        echo "Error: No se ha indicado ninguna ruta."
        return 1
    fi

    if [[ "$installation_path" != /* ]]; then
        echo "Error: La ruta debe ser absoluta."
        return 1
    fi

    if [[ ! -d "$installation_path" ]]; then
        echo "Error: El directorio indicado no existe."
        return 1
    fi

    if ! cl_register_installation "$installation_name" "$installation_path"; then
        return 1
    fi

    CL_SELECTED_INSTALLATION="$installation_name"
    CL_SELECTED_PATH="$installation_path"

    echo "Instalación seleccionada: $CL_SELECTED_INSTALLATION"
    echo "Ruta: $CL_SELECTED_PATH"
}

# Create the initial configuration file.
cl_setup_config() {
    local installation_name
    local installation_path
    local add_another
    local installation_count=0
    local -A added_names=()
    local temp_file
    local backup_dir

    if [[ -e "$CL_CONFIG_FILE" ]]; then
        echo "Error: El archivo de configuración ya existe."
        return 1
    fi

    if ! mkdir -p "$CL_CONFIG_DIR"; then
        echo "Error: No se pudo crear el directorio de configuración."
        return 1
    fi

    if ! temp_file=$(mktemp "${CL_CONFIG_DIR}/.cl-maintenance.conf.XXXXXX"); then
        echo "Error: No se pudo crear el archivo temporal de configuración."
        return 1
    fi

    echo "Configuración inicial de cl-maintenance"
    echo "Añade las instalaciones WordPress que quieras administrar."
    echo
    read -r -p "Directorio para guardar las copias de seguridad: " backup_dir

    if [[ -z "$backup_dir" ]]; then
        echo "Error: No se ha indicado ningún directorio."
        rm -f -- "$temp_file"
        return 1
    fi

    if [[ "$backup_dir" != /* ]]; then
        echo "Error: La ruta del directorio de copias debe ser absoluta."
        rm -f -- "$temp_file"
        return 1
    fi

    if [[ ! -d "$backup_dir" ]]; then
        local create_dir

        read -r -p "El directorio no existe. ¿Quieres crearlo? [s/N]: " create_dir

        if [[ ! "$create_dir" =~ ^[sS]([iI])?$ ]]; then
            echo "Creación del directorio cancelada."
            rm -f -- "$temp_file"
            return 1
        fi

        if ! mkdir -p -- "$backup_dir"; then
            echo "Error: No se pudo crear el directorio."
            rm -f -- "$temp_file"
            return 1
        fi
    fi

    if [[ ! -d "$backup_dir" ]]; then
        echo "Error: El directorio indicado no existe."
        rm -f -- "$temp_file"
        return 1
    fi

    if [[ ! -w "$backup_dir" ]]; then
        echo "Error: No tienes permisos de escritura en ese directorio."
        rm -f -- "$temp_file"
        return 1
    fi

    if ! printf 'BACKUP_DIR=%s\n' "$backup_dir" > "$temp_file"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo guardar el directorio de copias."
        return 1
    fi

    if ! printf 'BACKUP_FORMAT=zip\n' >> "$temp_file"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo guardar el formato de las copias."
        return 1
    fi

    if ! printf 'COMPRESSION_LEVEL=6\n' >> "$temp_file"; then
        rm -f -- "$temp_file"
        echo "Error: No se pudo guardar el nivel de compresión."
        return 1
    fi

    while true; do
        if ! read -r -p "Nombre de la instalación: " installation_name; then
            echo
            break
        fi

        if [[ ! "$installation_name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
            echo "Error: El nombre solo puede contener letras, números, guiones y guiones bajos."
            continue
        fi

        if [[ -n "${added_names[$installation_name]+x}" ]]; then
            echo "Error: Ya existe una instalación con ese nombre."
            continue
        fi

        if ! read -r -p "Ruta absoluta de WordPress: " installation_path; then
            echo
            break
        fi

        if [[ "$installation_path" != /* ]]; then
            echo "Error: La ruta debe ser absoluta."
            continue
        fi

        if [[ ! -d "$installation_path" ]]; then
            echo "Error: El directorio indicado no existe."
            continue
        fi

        if ! cl_is_wordpress "$installation_path"; then
            echo "Error: No se ha encontrado una instalación de WordPress en esa ruta."
            continue
        fi

        if cl_paths_overlap "$backup_dir" "$installation_path"; then
            echo "Error: El directorio de copias no puede coincidir con una instalación WordPress, estar dentro de ella ni contenerla."
            continue
        else
            local path_status=$?

            if [[ "$path_status" -ne 1 ]]; then
                echo "Error: No se pudieron comparar las rutas."
                continue
            fi
        fi

        if ! printf '%s=%s\n' "$installation_name" "$installation_path" >> "$temp_file"; then
            rm -f "$temp_file"
            echo "Error: No se pudo guardar la instalación."
            return 1
        fi

        added_names["$installation_name"]=1
        installation_count=$((installation_count + 1))

        echo "Instalación '$installation_name' guardada."

        if ! read -r -p "¿Quieres añadir otra instalación? [s/N]: " add_another; then
            echo
            break
        fi

        if [[ ! "$add_another" =~ ^[sS]([iI])?$ ]]; then
            break
        fi
    done

    if [[ "$installation_count" -eq 0 ]]; then
        rm -f "$temp_file"
        echo "Error: No se ha añadido ninguna instalación. Configuración cancelada."
        return 1
    fi

    if ! mv -- "$temp_file" "$CL_CONFIG_FILE"; then
        rm -f "$temp_file"
        echo "Error: No se pudo guardar la configuración definitiva."
        return 1
    fi

    echo "Configuración guardada correctamente."
}

# Load WordPress installations from the configuration file.
cl_load_config() {
    local line
    local installation_name
    local installation_path
    local extra
    local line_number=0
    local backup_dir=""
    local backup_format=""
    local compression_level=""
    local backup_format_found=false
    local compression_level_found=false
    local backup_dir_found=false
    local path_status

    if [[ ! -f "$CL_CONFIG_FILE" ]]; then
        echo "Error: No se encuentra el archivo de configuración."
        return 1
    fi

    declare -gA CL_INSTALLATIONS=()
    declare -ga CL_INSTALLATION_NAMES=()

    while IFS= read -r line || [[ -n "$line" ]]; do
        line_number=$((line_number + 1))

        if [[ -z "$line" || "$line" == \#* ]]; then
            continue
        fi

        if [[ "$line" == BACKUP_DIR=* ]]; then
            if [[ "$backup_dir_found" == true ]]; then
                echo "Error: BACKUP_DIR está duplicado en la configuración (línea $line_number)."
                return 1
            fi

            backup_dir="${line#BACKUP_DIR=}"
            backup_dir_found=true
            continue
        fi

        if [[ "$line" == BACKUP_FORMAT=* ]]; then
            if [[ "$backup_format_found" == true ]]; then
                echo "Error: BACKUP_FORMAT está duplicado en la configuración (línea $line_number)."
                return 1
            fi

            backup_format="${line#BACKUP_FORMAT=}"
            backup_format_found=true
            continue
        fi

        if [[ "$line" == COMPRESSION_LEVEL=* ]]; then
            if [[ "$compression_level_found" == true ]]; then
                echo "Error: COMPRESSION_LEVEL está duplicado en la configuración (línea $line_number)."
                return 1
            fi

            compression_level="${line#COMPRESSION_LEVEL=}"
            compression_level_found=true
            continue
        fi

        IFS='=' read -r installation_name installation_path extra <<< "$line"

        if [[ ! "$installation_name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
            echo "Error: Nombre de instalación no válido en la línea $line_number."
            return 1
        fi

        if [[ -z "$installation_path" || -n "$extra" ]]; then
            echo "Error: Ruta no válida en la línea $line_number."
            return 1
        fi

        if [[ "$installation_path" != /* ]]; then
            echo "Error: La ruta de la línea $line_number no es absoluta."
            return 1
        fi

        if [[ ! -d "$installation_path" ]]; then
            echo "Error: No existe el directorio de la línea $line_number: $installation_path"
            return 1
        fi

        if ! cl_is_wordpress "$installation_path"; then
            echo "Error: No se ha encontrado WordPress en la ruta de la línea $line_number."
            return 1
        fi

        if [[ -n "${CL_INSTALLATIONS[$installation_name]+x}" ]]; then
            echo "Error: Nombre de instalación duplicado: $installation_name."
            return 1
        fi

        CL_INSTALLATIONS["$installation_name"]="$installation_path"
        CL_INSTALLATION_NAMES+=("$installation_name")

    done < "$CL_CONFIG_FILE"

    if [[ "$backup_dir_found" != true || -z "$backup_dir" ]]; then
        echo "Error: BACKUP_DIR no está configurado o está vacío."
        return 1
    fi

    if [[ "$backup_dir" != /* ]]; then
        echo "Error: La ruta del directorio de copias debe ser absoluta."
        return 1
    fi

    if [[ ! -d "$backup_dir" || ! -w "$backup_dir" ]]; then
        echo "Error: El directorio de copias no existe o no tiene permisos de escritura."
        return 1
    fi

    for installation_name in "${CL_INSTALLATION_NAMES[@]}"; do
        installation_path="${CL_INSTALLATIONS[$installation_name]}"

        if cl_paths_overlap "$backup_dir" "$installation_path"; then
            echo "Error: El directorio de copias se solapa con la instalación '$installation_name'."
            return 1
        else
            path_status=$?

            if [[ "$path_status" -ne 1 ]]; then
                echo "Error: No se pudieron comparar las rutas de la instalación '$installation_name'."
                return 1
            fi
        fi
    done

    if [[ "$backup_format_found" != true || -z "$backup_format" ]]; then
        echo "Error: BACKUP_FORMAT no está configurado o está vacío."
        return 1
    fi

    if [[ "$backup_format" != "zip" ]]; then
        echo "Error: El formato de las copias no es válido: $backup_format"
        return 1
    fi

    if [[ "$compression_level_found" != true || -z "$compression_level" ]]; then
        echo "Error: COMPRESSION_LEVEL no está configurado o está vacío."
        return 1
    fi

    if [[ ! "$compression_level" =~ ^[0-9]$ ]]; then
        echo "Error: El nivel de compresión debe ser un número entre 0 y 9."
        return 1
    fi

    CL_BACKUP_DIR="$backup_dir"
    CL_BACKUP_FORMAT="$backup_format"
    CL_COMPRESSION_LEVEL="$compression_level"

    if [[ ${#CL_INSTALLATIONS[@]} -eq 0 ]]; then
        echo "Error: No hay instalaciones configuradas."
        return 1
    fi

    return 0
}

# Get the path of a configured WordPress installation.
cl_get_installation_path() {
    local installation_name="$1"

    if [[ -z "${CL_INSTALLATIONS[$installation_name]+x}" ]]; then
        return 1
    fi

    printf '%s\n' "${CL_INSTALLATIONS[$installation_name]}"
}

# Check if enough disk space is available for a backup.
cl_check_available_space() {
    local required_space="$1"
    local available_space

    available_space=$(df -B1 --output=avail "$CL_BACKUP_DIR" |
        tail -n 1 | tr -d '[:space:]') || {
        echo "Error: No se pudo consultar el espacio disponible."
        return 1
    }

    if [[ ! "$available_space" =~ ^[0-9]+$ ]]; then
        echo "Error: No se pudo interpretar el espacio disponible."
        return 1
    fi

    if (( available_space < required_space )); then
        echo "Error: No hay espacio suficiente para realizar la copia."
        echo "Espacio necesario: $required_space bytes."
        echo "Espacio disponible: $available_space bytes."
        return 1
    fi

    echo "Espacio disponible suficiente."
    return 0
}

# Create a database backup of the selected WordPress installation.
cl_backup_database() {
    local backup_file
    local temporary_file
    local timestamp
    local database_size
    local required_space

    if ! database_size=$(wp --path="$CL_SELECTED_PATH" db size --size_format=b); then
        echo "Error: No se pudo obtener el tamaño de la base de datos."
        return 1
    fi

    if [[ ! "$database_size" =~ ^[0-9]+$ ]]; then
        echo "Error: El tamaño de la base de datos no es válido."
        return 1
    fi

    # Estimate the required space: twice the database size plus 10 MiB.
    required_space=$(( database_size * 2 + 10 * 1024 * 1024 ))

    if ! cl_check_available_space "$required_space"; then
        return 1
    fi

    timestamp=$(date +"%Y-%m-%d_%H-%M-%S")
    backup_file="${CL_BACKUP_DIR}/${CL_SELECTED_INSTALLATION}_${timestamp}_database.sql"
    temporary_file="${backup_file}.tmp"

    if [[ -e "$backup_file" || -e "$temporary_file" ]]; then
        echo "Error: Ya existe un archivo con el nombre de esta copia."
        return 1
    fi

    echo "Creando copia de la base de datos..."
    echo "Instalación: $CL_SELECTED_INSTALLATION"
    echo "Destino temporal: $temporary_file"

    if ! cl_wp --path="$CL_SELECTED_PATH" db export "$temporary_file"; then
        echo "Error: No se pudo exportar la base de datos."
        rm -f -- "$temporary_file"
        return 1
    fi

    if [[ ! -s "$temporary_file" ]]; then
        echo "Error: La exportación ha generado un archivo vacío."
        rm -f -- "$temporary_file"
        return 1
    fi

    if ! grep -q '^CREATE TABLE ' "$temporary_file" ||
        ! grep -q '^INSERT INTO ' "$temporary_file"; then
        echo "Error: El archivo SQL no contiene la estructura o los datos esperados."
        rm -f -- "$temporary_file"
        return 1
    fi


    if ! mv -- "$temporary_file" "$backup_file"; then
        echo "Error: No se pudo finalizar la copia."
        rm -f -- "$temporary_file"
        return 1
    fi

    echo "Copia de la base de datos creada correctamente."
    echo "Ubicación: $backup_file"
    echo "Tamaño: $(du -h -- "$backup_file" | cut -f1)"

    return 0
}

# Create a backup of the database and wp-content directory.
cl_backup_files() {
    local backup_file
    local temporary_file
    local work_dir
    local timestamp
    local database_size
    local content_size
    local required_space
    local database_file
    local archive_contents

    if ! database_size=$(wp --path="$CL_SELECTED_PATH" db size --size_format=b); then
        echo "Error: No se pudo obtener el tamaño de la base de datos."
        return 1
    fi

    if [[ ! "$database_size" =~ ^[0-9]+$ ]]; then
        echo "Error: El tamaño de la base de datos no es válido."
        return 1
    fi

    if ! content_size=$(du -sb -- "$CL_SELECTED_PATH/wp-content" | cut -f1); then
        echo "Error: No se pudo obtener el tamaño de wp-content."
        return 1
    fi

    if [[ ! "$content_size" =~ ^[0-9]+$ ]]; then
        echo "Error: El tamaño de wp-content no es válido."
        return 1
    fi

    # Estimate the required space for the backup.
    required_space=$(( content_size + database_size * 2 + 10 * 1024 * 1024 ))

    if ! cl_check_available_space "$required_space"; then
        return 1
    fi

    timestamp=$(date +"%Y-%m-%d_%H-%M-%S")
    backup_file="${CL_BACKUP_DIR}/${CL_SELECTED_INSTALLATION}_${timestamp}_files.zip"
    temporary_file="${backup_file}.tmp"

    if [[ -e "$backup_file" || -e "$temporary_file" ]]; then
        echo "Error: Ya existe un archivo con el nombre de esta copia."
        return 1
    fi

    if ! work_dir=$(mktemp -d -- "$CL_BACKUP_DIR/.cl-maintenance-XXXXXX"); then
        echo "Error: No se pudo crear el directorio temporal."
        return 1
    fi

    database_file="${work_dir}/database.sql"

    echo "Creando copia de la base de datos..."
    echo "Instalación: $CL_SELECTED_INSTALLATION"

    if ! cl_wp --path="$CL_SELECTED_PATH" db export "$database_file"; then
        echo "Error: No se pudo exportar la base de datos."
        rm -rf -- "$work_dir"
        return 1
    fi

    if [[ ! -s "$database_file" ]]; then
        echo "Error: La exportación ha generado un archivo vacío."
        rm -rf -- "$work_dir"
        return 1
    fi

    # Check basic SQL integrity.
    if ! grep -q '^CREATE TABLE ' "$database_file" ||
        ! grep -q '^INSERT INTO ' "$database_file"; then
        echo "Error: El archivo SQL no contiene la estructura o los datos esperados."
        rm -rf -- "$work_dir"
        return 1
    fi

    echo "Comprimiendo wp-content..."

    if ! (cd -- "$CL_SELECTED_PATH" && zip -r "-$CL_COMPRESSION_LEVEL" "$temporary_file" wp-content); then
        echo "Error: No se pudo comprimir wp-content."
        rm -rf -- "$work_dir"
        rm -f -- "$temporary_file"
        return 1
    fi

    echo "Añadiendo la base de datos al archivo ZIP..."

    if ! zip "-$CL_COMPRESSION_LEVEL" -j "$temporary_file" "$database_file"; then
        echo "Error: No se pudo añadir la base de datos al archivo ZIP."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if [[ ! -s "$temporary_file" ]] || ! unzip -t "$temporary_file"; then
        echo "Error: El archivo ZIP no ha superado la comprobación de integridad."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! archive_contents=$(unzip -Z1 "$temporary_file"); then
        echo "Error: No se pudo consultar el contenido del archivo ZIP."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! grep -qx 'database.sql' <<< "$archive_contents" ||
        ! grep -q '^wp-content/' <<< "$archive_contents"; then
        echo "Error: El archivo ZIP no contiene todos los elementos esperados."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! mv -- "$temporary_file" "$backup_file"; then
        echo "Error: No se pudo finalizar la copia."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    rm -rf -- "$work_dir"

    echo "Copia de archivos y base de datos creada correctamente."
    echo "Ubicación: $backup_file"
    echo "Tamaño: $(du -h -- "$backup_file" | cut -f1)"

    return 0

}

# Create a full backup of a WordPress installation.
cl_backup_full() {
    local backup_file
    local temporary_file
    local work_dir
    local timestamp
    local database_size
    local installation_size
    local required_space
    local database_file
    local archive_contents

    if ! database_size=$(wp --path="$CL_SELECTED_PATH" db size --size_format=b); then
        echo "Error: No se pudo obtener el tamaño de la base de datos."
        return 1
    fi

    if [[ ! "$database_size" =~ ^[0-9]+$ ]]; then
        echo "Error: El tamaño de la base de datos no es válido."
        return 1
    fi

    if ! installation_size=$(du -sb -- "$CL_SELECTED_PATH" | cut -f1); then
        echo "Error: No se pudo obtener el tamaño de la instalación WordPress."
        return 1
    fi

    if [[ ! "$installation_size" =~ ^[0-9]+$ ]]; then
        echo "Error: El tamaño de la instalación no es válido."
        return 1
    fi

    # Estimate the required space for the full backup.
    required_space=$(( installation_size + database_size * 2 + 10 * 1024 * 1024 ))

    if ! cl_check_available_space "$required_space"; then
        return 1
    fi

    timestamp=$(date +"%Y-%m-%d_%H-%M-%S")
    backup_file="${CL_BACKUP_DIR}/${CL_SELECTED_INSTALLATION}_${timestamp}_full.zip"
    temporary_file="${backup_file}.tmp"

    if [[ -e "$backup_file" || -e "$temporary_file" ]]; then
        echo "Error: Ya existe un archivo con el nombre de esta copia."
        return 1
    fi

    if ! work_dir=$(mktemp -d -- "$CL_BACKUP_DIR/.cl-maintenance-XXXXXX"); then
        echo "Error: No se pudo crear el directorio temporal."
        return 1
    fi

    database_file="${work_dir}/database.sql"

    echo "Creando copia de la base de datos..."
    echo "Instalación: $CL_SELECTED_INSTALLATION"

    if ! cl_wp --path="$CL_SELECTED_PATH" db export "$database_file"; then
        echo "Error: No se pudo exportar la base de datos."
        rm -rf -- "$work_dir"
        return 1
    fi

    if [[ ! -s "$database_file" ]]; then
        echo "Error: La exportación ha generado un archivo vacío."
        rm -rf -- "$work_dir"
        return 1
    fi

    # Check basic SQL integrity.
    if ! grep -q '^CREATE TABLE ' "$database_file" ||
        ! grep -q '^INSERT INTO ' "$database_file"; then
        echo "Error: El archivo SQL no contiene la estructura o los datos esperados."
        rm -rf -- "$work_dir"
        return 1
    fi

    echo "Comprimiendo todos los archivos de WordPress..."

    if ! (cd -- "$CL_SELECTED_PATH" && zip -r "-$CL_COMPRESSION_LEVEL" "$temporary_file" .); then
        echo "Error: No se pudieron comprimir los archivos de WordPress."
        rm -rf -- "$work_dir"
        rm -f -- "$temporary_file"
        return 1
    fi

    echo "Añadiendo la base de datos al archivo ZIP..."

    if ! zip "-$CL_COMPRESSION_LEVEL" -j "$temporary_file" "$database_file"; then
        echo "Error: No se pudo añadir la base de datos al archivo ZIP."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if [[ ! -s "$temporary_file" ]] || ! unzip -t "$temporary_file"; then
        echo "Error: El archivo ZIP no ha superado la comprobación de integridad."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! archive_contents=$(unzip -Z1 "$temporary_file"); then
        echo "Error: No se pudo consultar el contenido del archivo ZIP."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! grep -Eq '^(\./)?database\.sql$' <<< "$archive_contents" ||
        ! grep -Eq '^(\./)?wp-admin/' <<< "$archive_contents" ||
        ! grep -Eq '^(\./)?wp-content/' <<< "$archive_contents" ||
        ! grep -Eq '^(\./)?wp-includes/' <<< "$archive_contents" ||
        ! grep -Eq '^(\./)?wp-config\.php$' <<< "$archive_contents"; then
        echo "Error: El archivo ZIP no contiene todos los elementos esperados."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    if ! mv -- "$temporary_file" "$backup_file"; then
        echo "Error: No se pudo finalizar la copia."
        rm -f -- "$temporary_file"
        rm -rf -- "$work_dir"
        return 1
    fi

    rm -rf -- "$work_dir"

    echo "Copia completa creada correctamente."
    echo "Ubicación: $backup_file"
    echo "Tamaño: $(du -h -- "$backup_file" | cut -f1)"

    return 0
}

# Display configured WordPress installations and let the user choose one.
cl_select_installation() {
    local installation_name
    local selected_name

    echo "Instalaciones disponibles:"

    for installation_name in "${CL_INSTALLATION_NAMES[@]}"; do
        echo "- $installation_name"
    done

    if ! read -r -p "Nombre de la instalación que quieres utilizar: " selected_name; then
        echo
        echo "Error: No se ha seleccionado ninguna instalación."
        return 1
    fi

    if [[ -z "${CL_INSTALLATIONS[$selected_name]+x}" ]]; then
        echo "Error: La instalación indicada no existe."
        return 1
    fi

    CL_SELECTED_INSTALLATION="$selected_name"
    CL_SELECTED_PATH="${CL_INSTALLATIONS[$selected_name]}"

    echo "Instalación seleccionada: $CL_SELECTED_INSTALLATION"
    echo "Ruta: $CL_SELECTED_PATH"
}

# Choose a WordPress installation.
cl_choose_installation() {
    local option

    while true; do
        echo
        echo "1. Seleccionar una instalación configurada"
        echo "2. Introducir la ruta de otra instalación"
        echo "0. Volver a salir"
        echo

        if ! read -r -p "Selecciona una opción: " option; then
            echo
            echo "Error: No se ha seleccionado ninguna opción."
            return 1
        fi

        case "$option" in
            1)
                if cl_select_installation; then
                    return 0
                fi
                ;;
            2)
                if cl_add_installation; then
                    return 0
                fi
                ;;
            0)
                echo "Selección cancelada."
                return 1
                ;;
            *)
                echo "Opción no válida. Inténtalo de nuevo."
                ;;
        esac
    done
}

# Main function.
cl_main() {
    cl_show_info

    if ! cl_check_dependencies; then
        return 1
    fi

    echo "Todas las dependencias están instaladas."

    if [[ ! -f "$CL_CONFIG_FILE" ]]; then
        echo "No existe una configuración. Vamos a crearla."

        if ! cl_setup_config; then
            echo "Error: No se pudo crear la configuración."
            return 1
        fi
    fi

    if ! cl_load_config; then
        echo "Error: No se pudo cargar la configuración."
        return 1
    fi

    echo "Configuración cargada correctamente."
    echo "Instalaciones configuradas: ${#CL_INSTALLATIONS[@]}"

    if cl_detect_current_wordpress; then
        echo "Continuando con la instalación detectada."
    else
        if ! cl_choose_installation; then
            return 1
        fi
    fi

    cl_main_menu
}

# Start the application only when executed directly.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    cl_main "$@"
fi
