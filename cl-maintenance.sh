#!/usr/bin/env bash

# cl-maintenance
# WordPress maintenance and update script.

set -Eeuo pipefail

# Project information
CL_SCRIPT_NAME="cl-maintenance"
CL_SCRIPT_VERSION="0.1.0"

# Display application information.
cl_show_info() {
    echo "======================================"
    echo "  ${CL_SCRIPT_NAME} v${CL_SCRIPT_VERSION}"
    echo "  WordPress maintenance tool"
    echo "======================================"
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

# Detect WordPress in the current working directory.
cl_detect_current_wordpress() {
    local current_path="$PWD"

    if cl_is_wordpress "$current_path"; then
        echo "Instalación de WordPress detectada: $current_path"
        return 0
    else
        echo "No se ha detectado WordPress en el directorio actual."
        return 1
    fi
}

# Main function.
cl_main() {
    cl_show_info

    if ! cl_check_dependencies; then
        exit 1
    fi

    echo "Todas las dependencias están instaladas."

    if cl_detect_current_wordpress; then
        echo "Continuando con la instalación detectada."
    else
        echo "Será necesario seleccionar una instalación de WordPress."
    fi
}

# Start the application only when executed directly.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    cl_main "$@"
fi
