#!/usr/bin/env bash
#
# Ubuntu Server Installer
# Initial setup for Ubuntu 24.04 LTS
#
# Run:
#   sudo bash install.sh
#
# Optional direct execution:
#   bash <(curl -fsSL https://raw.githubusercontent.com/USERNAME/REPOSITORY/main/install.sh)
#
set -Eeuo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

info()    { printf '%b\n' "${CYAN}[INFO]${NC}  $*"; }
success() { printf '%b\n' "${GREEN}[ OK ]${NC}  $*"; }
warn()    { printf '%b\n' "${YELLOW}[WARN]${NC}  $*"; }
error()   { printf '%b\n' "${RED}[ERROR]${NC} $*" >&2; }

on_error() {
    local line="$1"
    error "Ошибка выполнения в строке ${line}. Текущий этап будет отмечен как неуспешный."
}
trap 'on_error "$LINENO"' ERR

# Итоги этапов собираются в основном процессе; каждый этап запускается
# в отдельном процессе, чтобы его ошибка не прерывала остальные этапы.
declare -a STAGE_NAMES=()
declare -a STAGE_STATUSES=()
declare -a STAGE_CODES=()
declare -a STAGE_DURATIONS=()

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        error "Запустите скрипт от root: sudo bash install.sh"
        exit 1
    fi
}

check_os() {
    if [[ ! -r /etc/os-release ]]; then
        error "Не удалось определить операционную систему."
        exit 1
    fi

    # shellcheck disable=SC1091
    source /etc/os-release

    if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "24.04" ]]; then
        error "Поддерживается только Ubuntu 24.04 LTS. Обнаружено: ${PRETTY_NAME:-unknown}"
        exit 1
    fi
}

confirm() {
    local prompt="$1"
    local answer
    read -r -p "${prompt} [y/N]: " answer
    [[ "${answer,,}" == "y" || "${answer,,}" == "yes" ]]
}

show_header() {
    printf '\n%b\n' "${CYAN}=================================================="
    printf '%b\n' "          UBUNTU 24.04 SERVER INSTALLER"
    printf '%b\n\n' "==================================================${NC}"
    printf '%s\n' \
        "Будут выполнены следующие этапы:" \
        "  1. Обновление Ubuntu и установка базовых пакетов" \
        "  2. Добавление SSH-ключа и настройка SSH" \
        "  3. Установка MOTD" \
        "  4. Загрузка и запуск AWG Toolza" \
        ""
}

update_system() {
    printf '\n%b\n' "${CYAN}========== 1. ОБНОВЛЕНИЕ СИСТЕМЫ ==========${NC}"
    export DEBIAN_FRONTEND=noninteractive

    info "Обновление списка пакетов..."
    apt-get update

    info "Установка обновлений..."
    apt-get upgrade -y

    info "Установка необходимых пакетов..."
    apt-get install -y curl wget ca-certificates openssh-server

    success "Обновление системы завершено."
}

setup_ssh() {
    printf '\n%b\n' "${CYAN}========== 2. НАСТРОЙКА SSH ==========${NC}"

    local default_user target_user home_dir primary_group ssh_dir auth_keys
    local pub_key temp_key dropin backup=""
    local answer

    default_user="${SUDO_USER:-root}"
    read -r -p "Пользователь для SSH [${default_user}]: " target_user
    target_user="${target_user:-${default_user}}"

    if ! id "${target_user}" >/dev/null 2>&1; then
        error "Пользователь '${target_user}' не существует."
        return 1
    fi

    home_dir="$(getent passwd "${target_user}" | cut -d: -f6)"
    primary_group="$(id -gn "${target_user}")"

    if [[ -z "${home_dir}" || ! -d "${home_dir}" ]]; then
        error "Не удалось определить существующую домашнюю директорию пользователя."
        return 1
    fi

    ssh_dir="${home_dir}/.ssh"
    auth_keys="${ssh_dir}/authorized_keys"
    dropin="/etc/ssh/sshd_config.d/00-ssh-hardening.conf"

    info "Целевой пользователь: ${target_user}"
    printf '\nВставьте публичный SSH-ключ (например, ssh-ed25519 AAAA... user@host).\n'
    read -r -p "SSH KEY: " pub_key
    pub_key="$(printf '%s' "${pub_key}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"

    if [[ -z "${pub_key}" ]]; then
        error "Публичный ключ не может быть пустым."
        return 1
    fi

    temp_key="$(mktemp)"
    printf '%s\n' "${pub_key}" > "${temp_key}"
    if ! ssh-keygen -lf "${temp_key}" >/dev/null 2>&1; then
        rm -f "${temp_key}"
        error "Не удалось распознать публичный SSH-ключ."
        return 1
    fi
    rm -f "${temp_key}"

    install -d -m 700 -o "${target_user}" -g "${primary_group}" "${ssh_dir}"
    touch "${auth_keys}"
    chown "${target_user}:${primary_group}" "${auth_keys}"
    chmod 600 "${auth_keys}"

    if grep -Fxq -- "${pub_key}" "${auth_keys}"; then
        warn "Этот ключ уже присутствует в authorized_keys."
    else
        printf '%s\n' "${pub_key}" >> "${auth_keys}"
        success "Публичный ключ добавлен."
    fi

    chown "${target_user}:${primary_group}" "${auth_keys}"
    chmod 600 "${auth_keys}"

    printf '\n'
    warn "Следующий шаг отключит SSH-аутентификацию по паролю."
    warn "Не продолжайте, если не уверены, что публичный ключ соответствует вашему приватному ключу."
    printf '\n'
    if ! confirm "Отключить парольную и keyboard-interactive аутентификацию?"; then
        info "Ключ добавлен. Существующие настройки SSH не изменены."
        return 0
    fi

    install -d -m 755 /etc/ssh/sshd_config.d
    if [[ -e "${dropin}" ]]; then
        backup="${dropin}.bak.$(date +%Y%m%d%H%M%S)"
        cp -a "${dropin}" "${backup}"
        success "Резервная копия создана: ${backup}"
    fi

    cat > "${dropin}" <<'EOF'
# Managed by ubuntu-server-installer
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM yes
PermitRootLogin prohibit-password
EOF
    chmod 644 "${dropin}"

    if ! sshd -t; then
        error "Проверка конфигурации sshd завершилась ошибкой. Откатываем изменения."
        if [[ -n "${backup}" ]]; then
            cp -a "${backup}" "${dropin}"
        else
            rm -f "${dropin}"
        fi
        return 1
    fi

    # Проверяем именно эффективные значения конфигурации, а не только синтаксис.
    local effective
    effective="$(sshd -T)"
    if ! grep -qx 'pubkeyauthentication yes' <<< "${effective}" ||
       ! grep -qx 'passwordauthentication no' <<< "${effective}" ||
       ! grep -qx 'kbdinteractiveauthentication no' <<< "${effective}"; then
        error "Эффективные настройки sshd не совпадают с ожидаемыми. Откатываем изменения."
        if [[ -n "${backup}" ]]; then
            cp -a "${backup}" "${dropin}"
        else
            rm -f "${dropin}"
        fi
        return 1
    fi

    if ! systemctl reload ssh; then
        error "Не удалось перезагрузить SSH. Откатываем изменения."
        if [[ -n "${backup}" ]]; then
            cp -a "${backup}" "${dropin}"
        else
            rm -f "${dropin}"
        fi
        sshd -t && systemctl reload ssh || true
        return 1
    fi

    success "SSH-конфигурация проверена и применена."
    printf '\nПользователь: %s\n' "${target_user}"
    printf 'Конфигурация: %s\n' "${dropin}"
    if [[ -n "${backup}" ]]; then
        printf 'Бэкап: %s\n' "${backup}"
    fi
    printf '\n'
    warn "НЕ закрывайте текущую SSH-сессию."
    warn "Откройте второй терминал и проверьте вход по ключу."
}

install_motd() {
    printf '\n%b\n' "${CYAN}========== 3. УСТАНОВКА MOTD ==========${NC}"

    local url temp_file
    url="https://raw.githubusercontent.com/distillium/motd/main/install-motd.sh"
    temp_file="$(mktemp)"

    info "Загрузка установщика MOTD..."
    curl --fail --show-error --silent --location "${url}" --output "${temp_file}"

    info "Запуск установщика MOTD..."
    if bash "${temp_file}"; then
        rm -f "${temp_file}"
        success "Установщик MOTD завершился успешно."
    else
        local status=$?
        rm -f "${temp_file}"
        error "Установщик MOTD завершился с кодом ${status}."
        return "${status}"
    fi
}

install_awg_toolza() {
    printf '\n%b\n' "${CYAN}========== 4. УСТАНОВКА AWG TOOLZA ==========${NC}"

    local url path temp_path
    url="https://raw.githubusercontent.com/genaRijoff/awg-multi-script/main/awg2.sh"
    path="/usr/local/bin/awg2"
    temp_path="$(mktemp)"

    info "Загрузка AWG Toolza..."
    if ! curl --fail --show-error --silent --location "${url}" --output "${temp_path}"; then
        rm -f "${temp_path}"
        error "Не удалось загрузить AWG Toolza."
        return 1
    fi
    install -m 755 "${temp_path}" "${path}"
    rm -f "${temp_path}"

    success "AWG Toolza сохранён в ${path}."
    warn "Сейчас будет запущено интерактивное меню AWG Toolza."
    printf '\n'

    if "${path}"; then
        success "AWG Toolza завершил работу."
    else
        local status=$?
        error "AWG Toolza завершился с кодом ${status}. Сам скрипт сохранён: ${path}"
        return "${status}"
    fi
}

run_stage() {
    local name="$1"
    local function_name="$2"
    local started finished elapsed status

    STAGE_NAMES+=("${name}")
    info "Начинается этап: ${name}"
    started="$(date +%s)"

    # Асинхронный запуск сохраняет независимый errexit внутри этапа,
    # а wait позволяет перехватить код возврата и продолжить сценарий.
    # Этап выполняется в отдельном процессе, чтобы его ошибка не завершала
    # основной установщик. Явно подключаем управляющий терминал: фоновые
    # команды Bash иначе могут получить /dev/null на stdin, и интерактивный
    # ввод имени пользователя и SSH-ключа не сработает.
    "${function_name}" < /dev/tty &
    local pid=$!
    if wait "${pid}"; then
        status=0
        STAGE_STATUSES+=("SUCCESS")
        STAGE_CODES+=("0")
        success "Этап «${name}» завершён успешно."
    else
        status=$?
        STAGE_STATUSES+=("FAILED")
        STAGE_CODES+=("${status}")
        error "Этап «${name}» завершился с ошибкой (код ${status}). Переходим к следующему этапу."
    fi

    finished="$(date +%s)"
    elapsed=$((finished - started))
    STAGE_DURATIONS+=("${elapsed} сек.")
}

print_report() {
    local i ok=0 failed=0 overall=0

    printf '\n%b\n' "${CYAN}=================================================="
    printf '%b\n' "                 ИТОГОВЫЙ ОТЧЁТ"
    printf '%b\n\n' "==================================================${NC}"

    for i in "${!STAGE_NAMES[@]}"; do
        if [[ "${STAGE_STATUSES[$i]}" == "SUCCESS" ]]; then
            printf '%b\n' "${GREEN}[ УСПЕШНО ]${NC} ${STAGE_NAMES[$i]} — ${STAGE_DURATIONS[$i]}"
            ((ok += 1))
        else
            printf '%b\n' "${RED}[ ОШИБКА  ]${NC} ${STAGE_NAMES[$i]} — код ${STAGE_CODES[$i]}, ${STAGE_DURATIONS[$i]}"
            ((failed += 1))
            overall=1
        fi
    done

    printf '\nУспешно: %s | С ошибками: %s\n' "${ok}" "${failed}"
    if (( overall == 0 )); then
        success "Все этапы завершились успешно."
    else
        warn "Установка завершилась частично. Посмотрите ошибки выше и повторите проблемные этапы вручную."
    fi
    printf '%s\n' \
        "Проверьте вход по SSH-ключу во втором терминале, не закрывая текущую сессию." \
        "Для повторного запуска AWG Toolza выполните: awg2" \
        ""
    return "${overall}"
}

main() {
    require_root
    check_os
    show_header

    if ! confirm "Начать установку?"; then
        info "Установка отменена."
        exit 0
    fi

    run_stage "Обновление Ubuntu и базовые пакеты" update_system
    run_stage "SSH: публичный ключ и защита входа" setup_ssh
    run_stage "Кастомный MOTD" install_motd
    run_stage "AWG Toolza" install_awg_toolza

    if print_report; then
        return 0
    else
        # Это ожидаемый итоговый статус, а не необработанная ошибка команды.
        exit 1
    fi
}

main "$@"
