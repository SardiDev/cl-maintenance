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

# Main function.
cl_main() {
    cl_show_info

    if ! cl_check_dependencies; then
        exit 1
    fi

    echo "Todas las dependencias están instaladas."
}

# Start the application only when executed directly.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    cl_main "$@"
fi
