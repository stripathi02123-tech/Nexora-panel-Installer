#!/usr/bin/env bash
# ==============================================================================
# ███╗   ██╗ ███████╗ ██╗  ██╗  ██████╗  ██████╗   █████╗
# ████╗  ██║ ██╔════╝ ╚██╗██╔╝ ██╔═══██╗ ██╔══██╗ ██╔══██╗
# ██╔██╗ ██║ █████╗    ╚███╔╝  ██║   ██║ ██████╔╝ ███████║
# ██║╚██╗██║ ██╔══╝    ██╔██╗  ██║   ██║ ██╔══██╗ ██╔══██║
# ██║ ╚████║ ███████╗ ██╔╝ ██╗ ╚██████╔╝ ██║  ██║ ██║  ██║
# ╚═╝  ╚═══╝ ╚══════╝ ╚═╝  ╚═╝  ╚═════╝  ╚═╝  ╚═╝ ╚═╝  ╚═╝
#
# Product Name : Nexora Panel
# Panel Banner : Nexora Panel
# Version      : v1.0
# Creator      : Nishant
# ==============================================================================
#
# Nexora Panel + Wings — unified installer
# ------------------------------------------------------------------
# A menu-driven installer covering Panel + Wings + update/repair/uninstall,
# plus a plugin installer, multi-language prompts, silent mode, and config
# export/import, all in one script. Nexora is distributed as source, so
# the panel path also installs Node/Yarn and runs the production webpack
# build.
#
# Supported OS: Ubuntu 22.04 / 24.04, Debian 11 / 12
# Must be run as root.
#
# Usage:
#   sudo bash install.sh                    interactive menu
#   sudo bash install.sh --lang=bn           force a language (en/hi/bn)
#   sudo bash install.sh --choice=1          skip the menu, jump to an option
#   sudo bash install.sh --silent --choice=1 unattended install (needs env vars set)
#   sudo bash install.sh --config=file.env   pre-fill prompts from an exported config
#   sudo bash install.sh --help              show all flags
#
# Silent/unattended installs need these set (as env vars, or in a file
# passed to --config): NEXORA_FQDN, NEXORA_EMAIL, NEXORA_DB_PASSWORD,
# NEXORA_ADMIN_EMAIL, NEXORA_ADMIN_USERNAME, NEXORA_ADMIN_PASSWORD,
# PANEL_REPO (or PANEL_ARCHIVE), USE_SSL. Anything left unset falls
# back to a sensible default or an auto-generated password — see
# panel_gather_config() below for the full list.
#
# Made by Nishant with ❤️
# ------------------------------------------------------------------

set -o pipefail

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
SCRIPT_VERSION="1.0.0"
PANEL_DIR="/var/www/nexora"
PHP_VERSION="8.3"
NODE_MAJOR="20"
LOG_PATH="/var/log/nexora-installer.log"
STATE_DIR="/etc/nexora"
STATE_FILE="${STATE_DIR}/installer.conf"

WINGS_CONFIG_DIR="/etc/pterodactyl"
WINGS_BINARY_PATH="/usr/local/bin/wings"
# Wings is the Go daemon that runs on each node — Nexora (a panel-only fork)
# reuses it unmodified from upstream by default. Override WINGS_BINARY_URL
# if you've forked Wings too.
WINGS_BINARY_URL_DEFAULT_AMD64="https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_amd64"
WINGS_BINARY_URL_DEFAULT_ARM64="https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_arm64"

# Plugins/themes — lightweight convention, not a formal plugin SDK: Nexora's
# panel code has no built-in hook/extension API, so a "plugin" here is just a
# git repo or archive that gets checked into $PANEL_DIR/plugins/<name> and
# runs its own install.sh (receives PANEL_DIR as an env var). Good enough for
# themes (drop CSS/assets + an install.sh that copies them into place) and
# simple extensions; not a sandboxed or dependency-resolved plugin system.
PLUGINS_DIR="${PANEL_DIR}/plugins"
PLUGINS_STATE_FILE="${STATE_DIR}/plugins.list"

CONFIG_EXPORT_DEFAULT="/root/nexora-config-export.env"

# ---------------------------------------------------------------------------
# i18n — English, Hindi, Bengali
# ---------------------------------------------------------------------------
# Scope note: this covers the interactive surface a sysadmin actually reads —
# menu, prompts, step headers, confirmations, and the final summaries. It
# does not translate every line written to the log file, since that's for
# debugging and grepping, not reading in-language.
declare -A MSG_EN MSG_HI MSG_BN

MSG_EN=(
    [lang_prompt]="Select language"
    [banner_title]="Nexora Panel Installer"
    [menu_1]="Install Panel"
    [menu_2]="Install Wings"
    [menu_3]="Install Both"
    [menu_4]="Update Panel"
    [menu_5]="Repair Installation"
    [menu_6]="Uninstall"
    [menu_7]="Plugin Manager (themes / extensions)"
    [menu_8]="Export Configuration"
    [menu_9]="Import Configuration"
    [menu_0]="Exit"
    [select_option]="Select an option"
    [invalid_option]="Invalid option"
    [exiting]="Exiting."
    [panel_config_header]="Panel configuration"
    [domain_prompt]="Panel domain (FQDN, e.g. panel.example.com)"
    [domain_required]="A domain is required."
    [email_prompt]="Email for Let's Encrypt / system notices"
    [timezone_prompt]="Server timezone"
    [db_name_prompt]="Database name"
    [db_user_prompt]="Database user"
    [db_pass_prompt]="Database password (leave blank to auto-generate)"
    [db_pass_generated]="Generated a database password."
    [admin_email_prompt]="Admin account email"
    [admin_user_prompt]="Admin account username"
    [admin_pass_prompt]="Admin account password (leave blank to auto-generate)"
    [admin_pass_generated]="Generated an admin password."
    [ssl_confirm]="Issue a free SSL certificate via Let's Encrypt for %s?"
    [repo_prompt]="Git URL to clone Nexora from (leave blank to copy files in manually)"
    [branch_prompt]="Branch to install"
    [save_creds_warning]="Save the credentials above — this is the only time the password is shown in full."
    [continue_confirm]="Continue anyway?"
    [not_root]="This script must be run as root. Try: sudo bash %s"
    [made_by]="Made by Nishant with ❤️"
)

MSG_HI=(
    [lang_prompt]="भाषा चुनें"
    [banner_title]="Nexora पैनल इंस्टॉलर"
    [menu_1]="पैनल इंस्टॉल करें"
    [menu_2]="Wings इंस्टॉल करें"
    [menu_3]="दोनों इंस्टॉल करें"
    [menu_4]="पैनल अपडेट करें"
    [menu_5]="इंस्टॉलेशन रिपेयर करें"
    [menu_6]="अनइंस्टॉल करें"
    [menu_7]="प्लगइन मैनेजर (थीम / एक्सटेंशन)"
    [menu_8]="कॉन्फ़िगरेशन एक्सपोर्ट करें"
    [menu_9]="कॉन्फ़िगरेशन इम्पोर्ट करें"
    [menu_0]="बाहर निकलें"
    [select_option]="एक विकल्प चुनें"
    [invalid_option]="अमान्य विकल्प"
    [exiting]="बाहर निकल रहे हैं।"
    [panel_config_header]="पैनल कॉन्फ़िगरेशन"
    [domain_prompt]="पैनल डोमेन (FQDN, जैसे panel.example.com)"
    [domain_required]="डोमेन आवश्यक है।"
    [email_prompt]="Let's Encrypt / सिस्टम सूचनाओं के लिए ईमेल"
    [timezone_prompt]="सर्वर टाइमज़ोन"
    [db_name_prompt]="डेटाबेस का नाम"
    [db_user_prompt]="डेटाबेस उपयोगकर्ता"
    [db_pass_prompt]="डेटाबेस पासवर्ड (खाली छोड़ने पर अपने आप बन जाएगा)"
    [db_pass_generated]="डेटाबेस पासवर्ड अपने आप बनाया गया।"
    [admin_email_prompt]="एडमिन खाते का ईमेल"
    [admin_user_prompt]="एडमिन खाते का यूज़रनेम"
    [admin_pass_prompt]="एडमिन खाते का पासवर्ड (खाली छोड़ने पर अपने आप बन जाएगा)"
    [admin_pass_generated]="एडमिन पासवर्ड अपने आप बनाया गया।"
    [ssl_confirm]="%s के लिए Let's Encrypt से मुफ़्त SSL सर्टिफिकेट जारी करें?"
    [repo_prompt]="Nexora क्लोन करने के लिए Git URL (खाली छोड़ने पर फ़ाइलें खुद कॉपी करें)"
    [branch_prompt]="इंस्टॉल करने के लिए ब्रांच"
    [save_creds_warning]="ऊपर दिए गए क्रेडेंशियल सेव कर लें — पासवर्ड पूरा सिर्फ़ अभी दिखेगा।"
    [continue_confirm]="फिर भी जारी रखें?"
    [not_root]="यह स्क्रिप्ट root के रूप में चलानी होगी। कोशिश करें: sudo bash %s"
    [made_by]="Nishant द्वारा ❤️ से बनाया गया"
)

MSG_BN=(
    [lang_prompt]="ভাষা নির্বাচন করুন"
    [banner_title]="Nexora প্যানেল ইনস্টলার"
    [menu_1]="প্যানেল ইনস্টল করুন"
    [menu_2]="Wings ইনস্টল করুন"
    [menu_3]="দুটোই ইনস্টল করুন"
    [menu_4]="প্যানেল আপডেট করুন"
    [menu_5]="ইনস্টলেশন মেরামত করুন"
    [menu_6]="আনইনস্টল করুন"
    [menu_7]="প্লাগইন ম্যানেজার (থিম / এক্সটেনশন)"
    [menu_8]="কনফিগারেশন এক্সপোর্ট করুন"
    [menu_9]="কনফিগারেশন ইম্পোর্ট করুন"
    [menu_0]="প্রস্থান করুন"
    [select_option]="একটি অপশন নির্বাচন করুন"
    [invalid_option]="অবৈধ অপশন"
    [exiting]="প্রস্থান করা হচ্ছে।"
    [panel_config_header]="প্যানেল কনফিগারেশন"
    [domain_prompt]="প্যানেল ডোমেইন (FQDN, যেমন panel.example.com)"
    [domain_required]="একটি ডোমেইন প্রয়োজন।"
    [email_prompt]="Let's Encrypt / সিস্টেম বিজ্ঞপ্তির জন্য ইমেইল"
    [timezone_prompt]="সার্ভার টাইমজোন"
    [db_name_prompt]="ডেটাবেসের নাম"
    [db_user_prompt]="ডেটাবেস ইউজার"
    [db_pass_prompt]="ডেটাবেস পাসওয়ার্ড (খালি রাখলে নিজে থেকে তৈরি হবে)"
    [db_pass_generated]="ডেটাবেস পাসওয়ার্ড নিজে থেকে তৈরি হয়েছে।"
    [admin_email_prompt]="অ্যাডমিন অ্যাকাউন্টের ইমেইল"
    [admin_user_prompt]="অ্যাডমিন অ্যাকাউন্টের ইউজারনেম"
    [admin_pass_prompt]="অ্যাডমিন অ্যাকাউন্টের পাসওয়ার্ড (খালি রাখলে নিজে থেকে তৈরি হবে)"
    [admin_pass_generated]="অ্যাডমিন পাসওয়ার্ড নিজে থেকে তৈরি হয়েছে।"
    [ssl_confirm]="%s এর জন্য Let's Encrypt থেকে ফ্রি SSL সার্টিফিকেট ইস্যু করবেন?"
    [repo_prompt]="Nexora ক্লোন করার জন্য Git URL (খালি রাখলে ফাইল নিজে কপি করুন)"
    [branch_prompt]="ইনস্টল করার জন্য ব্রাঞ্চ"
    [save_creds_warning]="উপরের তথ্যগুলো সংরক্ষণ করুন — পাসওয়ার্ড সম্পূর্ণভাবে এখনই একবার দেখানো হচ্ছে।"
    [continue_confirm]="তবুও চালিয়ে যাবেন?"
    [not_root]="এই স্ক্রিপ্টটি root হিসেবে চালাতে হবে। চেষ্টা করুন: sudo bash %s"
    [made_by]="Nishant দ্বারা ❤️ সহকারে তৈরি"
)

NEXORA_LANG="${NEXORA_LANG:-en}"

t() {
    # t <key> [sprintf-args...] — looks up the active language's string for
    # <key>, falling back to English (and then the raw key) if missing.
    local key="$1"; shift || true
    local template=""
    case "$NEXORA_LANG" in
        hi) template="${MSG_HI[$key]:-${MSG_EN[$key]:-$key}}" ;;
        bn) template="${MSG_BN[$key]:-${MSG_EN[$key]:-$key}}" ;;
        *)  template="${MSG_EN[$key]:-$key}" ;;
    esac
    if [ "$#" -gt 0 ]; then
        # shellcheck disable=SC2059
        printf "$template" "$@"
    else
        printf '%s' "$template"
    fi
}

select_language() {
    if [ -n "${NEXORA_LANG_SET:-}" ]; then
        return
    fi
    if [ "${SILENT_MODE:-false}" = true ] || [ "${NEXORA_ASSUME_YES:-}" = "true" ]; then
        return
    fi

    echo ""
    echo "1) English   2) हिन्दी (Hindi)   3) বাংলা (Bengali)"
    read -r -p "$(t lang_prompt) [1]: " __lang_choice
    case "$__lang_choice" in
        2) NEXORA_LANG="hi" ;;
        3) NEXORA_LANG="bn" ;;
        *) NEXORA_LANG="en" ;;
    esac
}

# ---------------------------------------------------------------------------
# Colors / output helpers
# ---------------------------------------------------------------------------
COLOR_RED='\033[0;31m'
COLOR_GREEN='\033[0;32m'
COLOR_YELLOW='\033[1;33m'
COLOR_BLUE='\033[0;34m'
COLOR_CYAN='\033[0;36m'
COLOR_MAGENTA='\033[0;35m'
COLOR_BOLD='\033[1m'
COLOR_DIM='\033[2m'
COLOR_NC='\033[0m'

COLOR_GRAY='\033[0;90m'

# box-drawing width for step banners
_line() { printf '%.0s─' $(seq 1 "${1:-60}"); }

output()  { echo -e "  ${COLOR_DIM}•${COLOR_NC} ${1}"; }
success() { echo -e "  ${COLOR_GREEN}✓${COLOR_NC} ${1}"; }
warning() { echo -e "  ${COLOR_YELLOW}⚠${COLOR_NC} ${COLOR_YELLOW}${1}${COLOR_NC}"; }
error()   { echo -e "  ${COLOR_RED}✗${COLOR_NC} ${COLOR_RED}${1}${COLOR_NC}" 1>&2; }
fatal()   { error "${1}"; exit 1; }
step()    {
    echo ""
    echo -e "${COLOR_CYAN}$(_line 64)${COLOR_NC}"
    echo -e "${COLOR_CYAN}▶${COLOR_NC} ${COLOR_BOLD}${1}${COLOR_NC}"
    echo -e "${COLOR_CYAN}$(_line 64)${COLOR_NC}"
}
banner() {
    echo -e "${COLOR_MAGENTA}${COLOR_BOLD}"
    cat <<'ASCII'
   ███╗   ██╗ ███████╗ ██╗  ██╗  ██████╗  ██████╗   █████╗
   ████╗  ██║ ██╔════╝ ╚██╗██╔╝ ██╔═══██╗ ██╔══██╗ ██╔══██╗
   ██╔██╗ ██║ █████╗    ╚███╔╝  ██║   ██║ ██████╔╝ ███████║
   ██║╚██╗██║ ██╔══╝    ██╔██╗  ██║   ██║ ██╔══██╗ ██╔══██║
   ██║ ╚████║ ███████╗ ██╔╝ ██╗ ╚██████╔╝ ██║  ██║ ██║  ██║
   ╚═╝  ╚═══╝ ╚══════╝ ╚═╝  ╚═╝  ╚═════╝  ╚═╝  ╚═╝ ╚═╝  ╚═╝
ASCII
    echo -e "${COLOR_NC}"
    echo -e "        ${COLOR_BOLD}${COLOR_CYAN}Nexora Panel${COLOR_NC}  ${COLOR_DIM}Installer ${SCRIPT_VERSION}${COLOR_NC}"
    echo -e "        ${COLOR_DIM}by Nishant${COLOR_NC}"
    echo -e "${COLOR_GRAY}$(_line 64)${COLOR_NC}"
}
spinner_run() {
    # spinner_run <label> <cmd...>  — same log/failure semantics as run(),
    # but shows a spinner instead of a silent hang for long steps.
    local label="$1"; shift
    echo "+ $*" >>"$LOG_PATH"
    ( "$@" >>"$LOG_PATH" 2>&1 ) &
    local pid=$! frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' i=0
    printf "  "
    while kill -0 "$pid" 2>/dev/null; do
        i=$(( (i+1) % ${#frames} ))
        printf "\r  ${COLOR_CYAN}%s${COLOR_NC} %s" "${frames:$i:1}" "$label"
        sleep 0.1
    done
    wait "$pid"; local rc=$?
    if [ $rc -ne 0 ]; then
        printf "\r  ${COLOR_RED}✗${COLOR_NC} %s\n" "$label"
        error "Command failed: $*"
        error "See ${LOG_PATH} for details. Last 20 lines:"
        tail -n 20 "$LOG_PATH"
        exit 1
    fi
    printf "\r  ${COLOR_GREEN}✓${COLOR_NC} %s\n" "$label"
}

run() {
    echo "+ $*" >>"$LOG_PATH"
    if ! "$@" >>"$LOG_PATH" 2>&1; then
        error "Command failed: $*"
        error "See ${LOG_PATH} for details. Last 20 lines:"
        tail -n 20 "$LOG_PATH"
        exit 1
    fi
}

ask() {
    # ask <var_name> <prompt> [default]
    local __var="$1" __prompt="$2" __default="${3:-}"
    local __env_val="${!__var:-}"

    if [ -n "$__env_val" ]; then
        printf -v "$__var" '%s' "$__env_val"
        return
    fi
    if { [ "${NEXORA_ASSUME_YES:-}" = "true" ] || [ "${SILENT_MODE:-false}" = true ]; } && [ -n "$__default" ]; then
        printf -v "$__var" '%s' "$__default"
        return
    fi
    if [ "${SILENT_MODE:-false}" = true ]; then
        fatal "Silent mode: required value '${__var}' has no default and no env var was set (${__prompt})."
    fi

    local __suffix=""
    [ -n "$__default" ] && __suffix=" [${__default}]"
    read -r -p "* ${__prompt}${__suffix}: " __input
    [ -z "$__input" ] && [ -n "$__default" ] && __input="$__default"
    printf -v "$__var" '%s' "$__input"
}

ask_secret() {
    local __var="$1" __prompt="$2"
    local __env_val="${!__var:-}"
    if [ -n "$__env_val" ]; then
        printf -v "$__var" '%s' "$__env_val"
        return
    fi
    if [ "${SILENT_MODE:-false}" = true ]; then
        # Secrets have no safe default — leave blank so the caller's
        # auto-generate-a-password fallback kicks in, same as interactive mode.
        printf -v "$__var" '%s' ""
        return
    fi
    read -r -s -p "* ${__prompt}: " __input
    echo ""
    printf -v "$__var" '%s' "$__input"
}

confirm() {
    # confirm <prompt> [silent_default: yes|no, default "yes"]
    local __prompt="$1" __silent_default="${2:-yes}"

    if [ "${NEXORA_ASSUME_YES:-}" = "true" ]; then
        return 0
    fi
    if [ "${SILENT_MODE:-false}" = true ]; then
        [ "$__silent_default" = "yes" ] && return 0 || return 1
    fi

    read -r -p "* ${__prompt} [y/N]: " __ans
    [[ "$__ans" =~ ^[Yy]$ ]]
}

require_root() {
    if [ "$(id -u)" -ne 0 ]; then
        fatal "$(t not_root "$0")"
    fi
}

detect_os() {
    [ -e /etc/os-release ] || fatal "Unsupported OS: cannot find /etc/os-release."
    # shellcheck disable=SC1091
    source /etc/os-release
    OS_ID="$ID"
    OS_VERSION="$VERSION_ID"
    case "${OS_ID}_${OS_VERSION}" in
        ubuntu_22.04|ubuntu_24.04|debian_11|debian_12) ;;
        *)
            warning "Detected ${OS_ID} ${OS_VERSION}, which hasn't been tested with this script."
            confirm "$(t continue_confirm)" "no" || fatal "Aborting on unsupported OS. Set NEXORA_ASSUME_YES=true to force past this in silent/unattended runs."
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Persisted state — so update/repair/uninstall don't need everything re-asked
# ---------------------------------------------------------------------------
load_state() {
    mkdir -p "$STATE_DIR"
    # shellcheck disable=SC1090
    [ -f "$STATE_FILE" ] && source "$STATE_FILE"
}

save_state() {
    mkdir -p "$STATE_DIR"
    cat >"$STATE_FILE" <<STATE
# Written by install.sh — do not edit by hand.
PANEL_INSTALLED="${PANEL_INSTALLED:-false}"
WINGS_INSTALLED="${WINGS_INSTALLED:-false}"
NEXORA_FQDN="${NEXORA_FQDN:-}"
NEXORA_DB_NAME="${NEXORA_DB_NAME:-}"
NEXORA_DB_USER="${NEXORA_DB_USER:-}"
NEXORA_DB_PASSWORD="${NEXORA_DB_PASSWORD:-}"
PANEL_DIR="${PANEL_DIR:-}"
USE_SSL="${USE_SSL:-false}"
STATE
    chmod 600 "$STATE_FILE"
}

# =============================================================================
# PANEL: dependencies, database, source, application, webserver, cron/queue
# =============================================================================

panel_gather_config() {
    step "$(t panel_config_header)"

    ask NEXORA_FQDN "$(t domain_prompt)"
    [ -n "$NEXORA_FQDN" ] || fatal "$(t domain_required)"

    ask NEXORA_TIMEZONE "$(t timezone_prompt)" "$(cat /etc/timezone 2>/dev/null || echo UTC)"

    ask NEXORA_DB_NAME "$(t db_name_prompt)" "nexora"
    ask NEXORA_DB_USER "$(t db_user_prompt)" "nexora"
    ask_secret NEXORA_DB_PASSWORD "$(t db_pass_prompt)"
    if [ -z "$NEXORA_DB_PASSWORD" ]; then
        NEXORA_DB_PASSWORD="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32)"
        output "$(t db_pass_generated)"
    fi

    ask NEXORA_ADMIN_EMAIL "$(t admin_email_prompt)"
    ask NEXORA_ADMIN_USERNAME "$(t admin_user_prompt)" "admin"
    ask_secret NEXORA_ADMIN_PASSWORD "$(t admin_pass_prompt)"
    if [ -z "$NEXORA_ADMIN_PASSWORD" ]; then
        NEXORA_ADMIN_PASSWORD="$(tr -dc 'A-Za-z0-9!@#%^&*' </dev/urandom | head -c 20)"
        output "$(t admin_pass_generated)"
    fi

    # USE_SSL can be set directly via env var (true/false) to skip this prompt
    # entirely — the natural way to control it from a silent/unattended run.
    if [ -z "${USE_SSL:-}" ]; then
        if confirm "$(t ssl_confirm "$NEXORA_FQDN")" "no"; then
            USE_SSL=true
        else
            USE_SSL=false
        fi
    fi
    if [ "$USE_SSL" = true ]; then
        ask NEXORA_EMAIL "$(t email_prompt)"
    fi

    if [ -z "${PANEL_REPO:-}" ] && [ -z "${PANEL_ARCHIVE:-}" ]; then
        ask PANEL_REPO "$(t repo_prompt)"
    fi
    ask PANEL_BRANCH "$(t branch_prompt)" "${PANEL_BRANCH:-main}"
}

panel_install_dependencies() {
    step "Installing Panel system dependencies (this takes a few minutes)"
    export DEBIAN_FRONTEND=noninteractive

    run apt-get update -y
    run apt-get install -y software-properties-common curl apt-transport-https ca-certificates \
        gnupg lsb-release unzip git cron tar

    if [ "$OS_ID" = "ubuntu" ]; then
        run add-apt-repository -y ppa:ondrej/php
    else
        run bash -c "curl -sSLo /usr/share/keyrings/deb.sury.org-php.gpg https://packages.sury.org/php/apt.gpg"
        echo "deb [signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" \
            >/etc/apt/sources.list.d/php.list
    fi
    run apt-get update -y

    output "Installing PHP ${PHP_VERSION} and required extensions..."
    run apt-get install -y \
        "php${PHP_VERSION}" "php${PHP_VERSION}-cli" "php${PHP_VERSION}-common" \
        "php${PHP_VERSION}-gd" "php${PHP_VERSION}-mysql" "php${PHP_VERSION}-mbstring" \
        "php${PHP_VERSION}-bcmath" "php${PHP_VERSION}-xml" "php${PHP_VERSION}-fpm" \
        "php${PHP_VERSION}-curl" "php${PHP_VERSION}-zip" "php${PHP_VERSION}-intl" \
        "php${PHP_VERSION}-redis"

    output "Installing Composer..."
    if ! command -v composer >/dev/null 2>&1; then
        run bash -c "curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer"
    fi

    output "Installing MariaDB..."
    run apt-get install -y mariadb-server mariadb-client
    run systemctl enable --now mariadb

    output "Installing Redis..."
    run apt-get install -y redis-server
    run systemctl enable --now redis-server

    output "Installing Nginx..."
    run apt-get install -y nginx

    output "Installing Node.js ${NODE_MAJOR}.x and Yarn (needed to build Nexora's frontend)..."
    if ! command -v node >/dev/null 2>&1; then
        run bash -c "curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash -"
        run apt-get install -y nodejs
    fi
    if ! command -v yarn >/dev/null 2>&1; then
        run npm install -g yarn
    fi

    if [ "$USE_SSL" = true ]; then
        output "Installing Certbot..."
        run apt-get install -y certbot python3-certbot-nginx
    fi

    success "Panel dependencies installed."
}

panel_setup_database() {
    step "Configuring database"

    if ! mysql -u root <<SQL
CREATE DATABASE IF NOT EXISTS \`${NEXORA_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${NEXORA_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${NEXORA_DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${NEXORA_DB_NAME}\`.* TO '${NEXORA_DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
    then
        fatal "Failed to configure the database. If MariaDB root auth is locked down, run 'mysql_secure_installation' first, or create the DB/user manually."
    fi

    success "Database '${NEXORA_DB_NAME}' and user '${NEXORA_DB_USER}' are ready."
}

panel_fetch_source() {
    step "Fetching Nexora source"
    run mkdir -p "$PANEL_DIR"

    if [ -d "${PANEL_DIR}/.git" ] || [ -f "${PANEL_DIR}/composer.json" ]; then
        output "Existing source found at ${PANEL_DIR} — leaving it in place."
        return
    fi

    if [ -n "${PANEL_REPO:-}" ]; then
        output "Cloning ${PANEL_REPO} (branch: ${PANEL_BRANCH:-main})..."
        run git clone --branch "${PANEL_BRANCH:-main}" --depth 1 "$PANEL_REPO" "$PANEL_DIR"
    elif [ -n "${PANEL_ARCHIVE:-}" ]; then
        output "Extracting ${PANEL_ARCHIVE}..."
        local archive="$PANEL_ARCHIVE"
        if [[ "$archive" =~ ^https?:// ]]; then
            run curl -sSL -o "/tmp/nexora-src.tar.gz" "$archive"
            archive="/tmp/nexora-src.tar.gz"
        fi
        case "$archive" in
            *.zip) run unzip -q "$archive" -d "$PANEL_DIR" ;;
            *.tar.gz|*.tgz) run tar -xzf "$archive" -C "$PANEL_DIR" --strip-components=1 ;;
            *) fatal "Unrecognized archive format: ${archive} (expected .zip or .tar.gz)" ;;
        esac
    else
        warning "No repo or archive configured."
        output "Copy your Nexora source into ${PANEL_DIR} now, in another terminal."
        read -r -p "Press Enter once the files are in place to continue..." _
        [ -f "${PANEL_DIR}/composer.json" ] || fatal "${PANEL_DIR}/composer.json not found — nothing was copied in."
    fi

    success "Source is in place at ${PANEL_DIR}."
}

panel_setup_application() {
    step "Installing PHP dependencies"
    cd "$PANEL_DIR" || fatal "Could not cd into ${PANEL_DIR}"

    export COMPOSER_ALLOW_SUPERUSER=1
    run composer install --no-dev --optimize-autoloader --no-interaction

    step "Configuring environment"
    [ -f .env ] || run cp .env.example .env
    run php artisan key:generate --force

    run php artisan p:environment:setup \
        --author="$NEXORA_ADMIN_EMAIL" \
        --url="https://${NEXORA_FQDN}" \
        --timezone="$NEXORA_TIMEZONE" \
        --cache=redis --session=redis --queue=redis \
        --redis-host=localhost --redis-pass="null" --redis-port=6379 \
        --settings-ui=true --telemetry=true

    run php artisan p:environment:database \
        --host=127.0.0.1 --port=3306 \
        --database="$NEXORA_DB_NAME" \
        --username="$NEXORA_DB_USER" \
        --password="$NEXORA_DB_PASSWORD"

    step "Running database migrations"
    run php artisan migrate --seed --force

    step "Creating admin account"
    run php artisan p:user:make \
        --email="$NEXORA_ADMIN_EMAIL" \
        --username="$NEXORA_ADMIN_USERNAME" \
        --name-first="Admin" --name-last="User" \
        --password="$NEXORA_ADMIN_PASSWORD" --admin=1

    step "Building frontend assets"
    run yarn install --frozen-lockfile
    run yarn build:production

    step "Setting permissions"
    run chown -R www-data:www-data "$PANEL_DIR"
    run chmod -R 755 "$PANEL_DIR/storage" "$PANEL_DIR/bootstrap/cache"

    success "Application configured."
}

panel_setup_webserver() {
    step "Configuring Nginx"
    local php_socket="/run/php/php${PHP_VERSION}-fpm.sock"
    local vhost_path="/etc/nginx/sites-available/nexora.conf"

    cat >"$vhost_path" <<NGINX
server {
    listen 80;
    server_name ${NEXORA_FQDN};

    root ${PANEL_DIR}/public;
    index index.php;

    access_log /var/log/nginx/nexora.access.log;
    error_log  /var/log/nginx/nexora.error.log error;

    client_max_body_size 100m;
    client_body_timeout 120s;
    sendfile off;

    location ~ \.php\$ {
        fastcgi_split_path_info ^(.+\.php)(/.+)\$;
        fastcgi_pass unix:${php_socket};
        fastcgi_index index.php;
        include fastcgi_params;
        fastcgi_param PHP_VALUE "upload_max_filesize = 100M \n post_max_size=100M";
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        fastcgi_param HTTP_PROXY "";
        fastcgi_intercept_errors off;
        fastcgi_buffer_size 16k;
        fastcgi_buffers 4 16k;
        fastcgi_connect_timeout 300;
        fastcgi_send_timeout 300;
        fastcgi_read_timeout 300;
    }

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ /\.ht {
        deny all;
    }
}
NGINX

    run ln -sf "$vhost_path" /etc/nginx/sites-enabled/nexora.conf
    [ -f /etc/nginx/sites-enabled/default ] && run rm -f /etc/nginx/sites-enabled/default

    run nginx -t
    run systemctl restart nginx
    run systemctl enable nginx
    success "Nginx is serving ${NEXORA_FQDN} on port 80."

    if [ "$USE_SSL" = true ]; then
        step "Requesting Let's Encrypt certificate"
        if run certbot --nginx --non-interactive --agree-tos -m "$NEXORA_EMAIL" -d "$NEXORA_FQDN" --redirect; then
            success "SSL certificate installed; Nginx redirects to HTTPS."
        else
            warning "Certbot failed — make sure ${NEXORA_FQDN} points at this server's IP, then re-run: certbot --nginx -d ${NEXORA_FQDN}"
        fi
    fi
}

panel_setup_cron_and_queue() {
    step "Setting up scheduler cronjob"
    local cron_line="* * * * * php ${PANEL_DIR}/artisan schedule:run >> /dev/null 2>&1"
    ( crontab -l -u www-data 2>/dev/null | grep -vF "$PANEL_DIR/artisan schedule:run" ; echo "$cron_line" ) \
        | crontab -u www-data -
    success "Cronjob installed for www-data."

    step "Setting up the queue worker as a systemd service"
    cat >/etc/systemd/system/nexora-queue.service <<SERVICE
[Unit]
Description=Nexora Queue Worker
After=redis-server.service mariadb.service

[Service]
User=www-data
Group=www-data
Restart=always
ExecStart=/usr/bin/php ${PANEL_DIR}/artisan queue:work --sleep=3 --tries=3
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE

    run systemctl daemon-reload
    run systemctl enable --now nexora-queue.service
    success "Queue worker running as a systemd service (nexora-queue)."
}

install_panel() {
    step "=== Installing Nexora Panel ==="
    detect_os
    panel_gather_config
    panel_install_dependencies
    panel_setup_database
    panel_fetch_source
    panel_setup_application
    panel_setup_webserver
    panel_setup_cron_and_queue

    PANEL_INSTALLED=true
    save_state

    local proto="http"
    [ "$USE_SSL" = true ] && proto="https"

    echo ""
    echo "======================================================================"
    success "Panel installation complete."
    echo "======================================================================"
    echo "  Panel URL:       ${proto}://${NEXORA_FQDN}"
    echo "  Admin username:  ${NEXORA_ADMIN_USERNAME}"
    echo "  Admin email:     ${NEXORA_ADMIN_EMAIL}"
    echo "  Admin password:  ${NEXORA_ADMIN_PASSWORD}"
    echo "  Database:        ${NEXORA_DB_NAME} / ${NEXORA_DB_USER} / ${NEXORA_DB_PASSWORD}"
    echo "  Panel path:      ${PANEL_DIR}"
    echo "======================================================================"
    warning "Save the credentials above — this is the only time the password is shown in full."
}

# =============================================================================
# WINGS: Docker, binary, config, systemd service
# =============================================================================

wings_install_dependencies() {
    step "Installing Wings dependencies"
    export DEBIAN_FRONTEND=noninteractive
    run apt-get update -y
    run apt-get install -y curl apt-transport-https ca-certificates gnupg lsb-release

    if ! command -v docker >/dev/null 2>&1; then
        output "Installing Docker..."
        run bash -c "curl -fsSL https://get.docker.com | sh"
        run systemctl enable --now docker
    else
        output "Docker already installed."
    fi

    success "Wings dependencies installed."
    docker -v
}

wings_gather_config() {
    step "Wings configuration"

    # If the caller already set these (env vars, or a --config import), skip
    # the question entirely — this is the path a silent/unattended run takes.
    if [ -n "${WINGS_PANEL_URL:-}" ] && [ -n "${WINGS_TOKEN:-}" ] && [ -n "${WINGS_NODE_ID:-}" ]; then
        WINGS_AUTODEPLOY=true
        return
    fi

    if [ "${SILENT_MODE:-false}" = true ]; then
        WINGS_AUTODEPLOY=false
        warning "Silent mode: WINGS_PANEL_URL/WINGS_TOKEN/WINGS_NODE_ID not set — skipping auto-config."
        warning "Place a valid ${WINGS_CONFIG_DIR}/config.yml on this node before starting the wings service."
        return
    fi

    output "Wings needs a config.yml, normally generated by the panel's 'Configuration' tab"
    output "on a node you've already created (Admin > Nodes > [node] > Configuration)."
    echo ""
    output "That page gives you a one-line auto-deploy command like:"
    output "  wings configure --panel-url https://panel.example.com --token (token) --node 1"
    echo ""

    if confirm "Do you have that auto-deploy command ready to paste in now?" "no"; then
        WINGS_AUTODEPLOY=true
        ask WINGS_PANEL_URL "Panel URL (--panel-url)"
        ask_secret WINGS_TOKEN "Node token (--token)"
        ask WINGS_NODE_ID "Node ID (--node)"
    else
        WINGS_AUTODEPLOY=false
        warning "Skipping auto-config — you'll need to place a valid ${WINGS_CONFIG_DIR}/config.yml"
        warning "on this node yourself (copy it from the panel's node Configuration tab) before"
        warning "starting the wings service."
    fi
}

wings_install_binary() {
    step "Installing Wings binary"
    run mkdir -p "$WINGS_CONFIG_DIR"

    local arch binary_url
    arch="$(uname -m)"
    case "$arch" in
        x86_64) binary_url="${WINGS_BINARY_URL:-$WINGS_BINARY_URL_DEFAULT_AMD64}" ;;
        aarch64|arm64) binary_url="${WINGS_BINARY_URL:-$WINGS_BINARY_URL_DEFAULT_ARM64}" ;;
        *) fatal "Unsupported architecture for Wings: ${arch}" ;;
    esac

    output "Downloading Wings from ${binary_url}..."
    run curl -sSL -o "$WINGS_BINARY_PATH" "$binary_url"
    run chmod u+x "$WINGS_BINARY_PATH"

    success "Wings binary installed at ${WINGS_BINARY_PATH}."
    "$WINGS_BINARY_PATH" version || true
}

wings_setup_config() {
    if [ "$WINGS_AUTODEPLOY" = true ]; then
        step "Running Wings auto-configure"
        run "$WINGS_BINARY_PATH" configure \
            --panel-url "$WINGS_PANEL_URL" \
            --token "$WINGS_TOKEN" \
            --node "$WINGS_NODE_ID"
        success "Wings configured from the panel."
    fi
}

wings_setup_service() {
    step "Setting up the Wings systemd service"
    cat >/etc/systemd/system/wings.service <<SERVICE
[Unit]
Description=Nexora Wings Daemon
After=docker.service
Requires=docker.service
PartOf=docker.service

[Service]
User=root
WorkingDirectory=${WINGS_CONFIG_DIR}
LimitNOFILE=4096
PIDFile=/var/run/wings/daemon.pid
ExecStart=${WINGS_BINARY_PATH}
Restart=on-failure
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE

    run systemctl daemon-reload
    run systemctl enable wings

    if [ -f "${WINGS_CONFIG_DIR}/config.yml" ]; then
        run systemctl restart wings
        success "Wings service started."
    else
        warning "No config.yml found at ${WINGS_CONFIG_DIR} — service is enabled but not started."
        warning "Add a config.yml, then run: systemctl start wings"
    fi
}

install_wings() {
    step "=== Installing Wings ==="
    detect_os
    wings_install_dependencies
    wings_gather_config
    wings_install_binary
    wings_setup_config
    wings_setup_service

    WINGS_INSTALLED=true
    save_state

    echo ""
    echo "======================================================================"
    success "Wings installation complete."
    echo "======================================================================"
    echo "  Binary:      ${WINGS_BINARY_PATH}"
    echo "  Config dir:  ${WINGS_CONFIG_DIR}"
    echo "  Service:     systemctl status wings"
    echo "======================================================================"
}

# =============================================================================
# PLUGIN / THEME MANAGER
# =============================================================================
# A "plugin" here is a git repo or archive dropped into
# $PANEL_DIR/plugins/<name>/, which may optionally contain an install.sh at
# its root. If present, install.sh is run with PANEL_DIR exported so it can
# copy theme assets, register a service provider, patch a config file, etc.
# There's no dependency resolution, no sandboxing, and no uninstall hook
# beyond what the plugin's own files allow removing — this is a distribution
# convention, not a package manager. Installed plugins are tracked in
# $PLUGINS_STATE_FILE (one "name|source|installed_at" line per plugin) so the
# menu can list/remove them later.

plugin_record_add() {
    local name="$1" source="$2"
    mkdir -p "$STATE_DIR"
    plugin_record_remove "$name" 2>/dev/null || true
    echo "${name}|${source}|$(date -u +%FT%TZ)" >>"$PLUGINS_STATE_FILE"
}

plugin_record_remove() {
    local name="$1"
    [ -f "$PLUGINS_STATE_FILE" ] || return 0
    grep -v "^${name}|" "$PLUGINS_STATE_FILE" >"${PLUGINS_STATE_FILE}.tmp" 2>/dev/null || true
    mv -f "${PLUGINS_STATE_FILE}.tmp" "$PLUGINS_STATE_FILE" 2>/dev/null || true
}

plugin_list() {
    step "Installed plugins/themes"
    if [ ! -f "$PLUGINS_STATE_FILE" ] || [ ! -s "$PLUGINS_STATE_FILE" ]; then
        output "None installed yet."
        return
    fi
    printf "%-24s %-45s %s\n" "NAME" "SOURCE" "INSTALLED"
    while IFS='|' read -r name source installed_at; do
        [ -n "$name" ] && printf "%-24s %-45s %s\n" "$name" "$source" "$installed_at"
    done <"$PLUGINS_STATE_FILE"
}

plugin_install() {
    step "Install a plugin/theme"

    local name source
    ask name "Plugin name (used as its folder name, letters/numbers/dashes only)"
    [ -n "$name" ] || fatal "A plugin name is required."
    if [[ ! "$name" =~ ^[A-Za-z0-9_-]+$ ]]; then
        fatal "Plugin name can only contain letters, numbers, dashes, and underscores."
    fi

    local dest="${PLUGINS_DIR}/${name}"
    if [ -e "$dest" ]; then
        fatal "A plugin named '${name}' already exists at ${dest}. Remove it first (menu option 7 > remove) if you want to reinstall."
    fi

    ask source "Plugin source — a git URL, or a .zip/.tar.gz path/URL"
    [ -n "$source" ] || fatal "A plugin source is required."

    run mkdir -p "$PLUGINS_DIR"

    case "$source" in
        *.git|git@*|*github.com*|*gitlab.com*)
            output "Cloning ${source}..."
            run git clone --depth 1 "$source" "$dest"
            ;;
        *.zip)
            output "Downloading and extracting ${source}..."
            run mkdir -p "$dest"
            local tmp="/tmp/nexora-plugin-${name}.zip"
            if [[ "$source" =~ ^https?:// ]]; then
                run curl -sSL -o "$tmp" "$source"
            else
                run cp "$source" "$tmp"
            fi
            run unzip -q "$tmp" -d "$dest"
            rm -f "$tmp"
            ;;
        *.tar.gz|*.tgz)
            output "Downloading and extracting ${source}..."
            run mkdir -p "$dest"
            local tmp="/tmp/nexora-plugin-${name}.tar.gz"
            if [[ "$source" =~ ^https?:// ]]; then
                run curl -sSL -o "$tmp" "$source"
            else
                run cp "$source" "$tmp"
            fi
            run tar -xzf "$tmp" -C "$dest" --strip-components=1
            rm -f "$tmp"
            ;;
        *)
            fatal "Unrecognized plugin source: ${source} (expected a git URL, .zip, or .tar.gz)"
            ;;
    esac

    if [ -f "${dest}/install.sh" ]; then
        output "Running plugin's install.sh..."
        run chmod u+x "${dest}/install.sh"
        if ! PANEL_DIR="$PANEL_DIR" bash "${dest}/install.sh" >>"$LOG_PATH" 2>&1; then
            warning "Plugin's install.sh exited non-zero — check ${LOG_PATH}. Files are in place at ${dest} regardless."
        fi
    else
        output "No install.sh in this plugin — files are in place at ${dest}, nothing further to run."
    fi

    plugin_record_add "$name" "$source"
    run chown -R www-data:www-data "$dest"
    success "Plugin '${name}' installed."
}

plugin_remove() {
    step "Remove a plugin/theme"
    plugin_list
    echo ""
    local name
    ask name "Plugin name to remove"
    [ -n "$name" ] || fatal "A plugin name is required."

    local dest="${PLUGINS_DIR}/${name}"
    if [ ! -e "$dest" ]; then
        warning "No plugin directory found at ${dest} — removing it from the tracked list anyway."
    else
        confirm "Delete ${dest}?" "no" && rm -rf "${dest:?}"
    fi
    plugin_record_remove "$name"
    success "Plugin '${name}' removed from tracking."
}

plugin_manager() {
    step "$(t menu_7)"
    echo ""
    echo "[1] List installed plugins"
    echo "[2] Install a plugin"
    echo "[3] Remove a plugin"
    echo "[0] Back"
    echo ""
    local sub
    read -r -p "$(t select_option): " sub
    case "$sub" in
        1) plugin_list ;;
        2) plugin_install ;;
        3) plugin_remove ;;
        0) return ;;
        *) warning "$(t invalid_option): ${sub}" ;;
    esac
}

# =============================================================================
# CONFIG EXPORT / IMPORT
# =============================================================================
# Exports everything in $STATE_FILE (paths, DB name/user/password, FQDN, SSL
# choice) plus the admin/db credentials used during install, to a single .env
# style file. Importing it on another server pre-fills every prompt in
# panel_gather_config/wings_gather_config via the same "ask() prefers an
# already-set env var" mechanism everything else in this script already uses
# — so import doesn't need its own parsing logic, it just sources the file
# before the menu runs.
#
# What this does NOT do: copy the actual database contents, uploaded files,
# or Wings' SSL certs — it's the *configuration* (how to reach/build things),
# not the data. Use a real DB dump + rsync for that.

config_export() {
    load_state
    step "Export configuration"

    local dest
    ask dest "Path to write the exported config to" "$CONFIG_EXPORT_DEFAULT"
    local dest_basename
    dest_basename="$(basename "$dest")"

    cat >"$dest" <<EXPORT
# Nexora installer config export — generated $(date -u +%FT%TZ)
# Import on another server with: sudo bash install.sh --config=${dest_basename} --choice=<menu option>
# Made by Nishant with ❤️

NEXORA_FQDN="${NEXORA_FQDN:-}"
NEXORA_EMAIL="${NEXORA_EMAIL:-}"
NEXORA_TIMEZONE="${NEXORA_TIMEZONE:-}"
USE_SSL="${USE_SSL:-false}"

NEXORA_DB_NAME="${NEXORA_DB_NAME:-}"
NEXORA_DB_USER="${NEXORA_DB_USER:-}"
NEXORA_DB_PASSWORD="${NEXORA_DB_PASSWORD:-}"

NEXORA_ADMIN_EMAIL="${NEXORA_ADMIN_EMAIL:-}"
NEXORA_ADMIN_USERNAME="${NEXORA_ADMIN_USERNAME:-}"
NEXORA_ADMIN_PASSWORD="${NEXORA_ADMIN_PASSWORD:-}"

PANEL_DIR="${PANEL_DIR:-}"
PANEL_REPO="${PANEL_REPO:-https://github.com/stripathi02123-tech/Nexora-panel.git}"
PANEL_BRANCH="${PANEL_BRANCH:-main}"

WINGS_PANEL_URL="${WINGS_PANEL_URL:-}"
WINGS_TOKEN="${WINGS_TOKEN:-}"
WINGS_NODE_ID="${WINGS_NODE_ID:-}"

NEXORA_LANG="${NEXORA_LANG:-en}"
EXPORT

    chmod 600 "$dest"
    success "Configuration exported to ${dest}."
    warning "This file contains database and admin passwords in plain text — keep it somewhere safe and delete it once you've imported it."
}

config_import() {
    local src="$1"

    if [ -z "$src" ]; then
        ask src "Path to the exported config file"
    fi
    [ -f "$src" ] || fatal "Config file not found: ${src}"

    step "Importing configuration from ${src}"
    set -a
    # shellcheck disable=SC1090
    source "$src"
    set +a
    success "Configuration loaded — prompts below will default to these values where applicable."
}

# =============================================================================
# UPDATE
# =============================================================================

update_panel() {
    load_state
    [ "${PANEL_INSTALLED:-false}" = true ] || { warning "No recorded Panel install — skipping."; return; }

    step "=== Updating Panel ==="
    cd "$PANEL_DIR" || fatal "Could not cd into ${PANEL_DIR}"

    run php artisan down || true

    if [ -d .git ]; then
        run git pull
    else
        warning "Panel wasn't installed from git (archive or manual copy) — pull your new source into ${PANEL_DIR} now."
        read -r -p "Press Enter once updated files are in place to continue..." _
    fi

    export COMPOSER_ALLOW_SUPERUSER=1
    run composer install --no-dev --optimize-autoloader --no-interaction
    run php artisan view:clear
    run php artisan config:clear
    run php artisan migrate --seed --force
    run yarn install --frozen-lockfile
    run yarn build:production
    run chown -R www-data:www-data "$PANEL_DIR"
    run chmod -R 755 "$PANEL_DIR/storage" "$PANEL_DIR/bootstrap/cache"

    run systemctl restart nexora-queue
    run php artisan up

    success "Panel updated."
}

update_wings() {
    load_state
    [ "${WINGS_INSTALLED:-false}" = true ] || { warning "No recorded Wings install — skipping."; return; }

    step "=== Updating Wings ==="
    run systemctl stop wings
    wings_install_binary
    run systemctl start wings
    success "Wings updated."
}

# =============================================================================
# REPAIR
# =============================================================================

repair_installation() {
    load_state
    step "=== Repairing installation ==="

    if [ "${PANEL_INSTALLED:-false}" = true ]; then
        output "Repairing Panel..."
        cd "$PANEL_DIR" || fatal "Could not cd into ${PANEL_DIR}"

        run chown -R www-data:www-data "$PANEL_DIR"
        run chmod -R 755 "$PANEL_DIR/storage" "$PANEL_DIR/bootstrap/cache"
        run php artisan config:clear
        run php artisan cache:clear
        run php artisan view:clear
        run php artisan migrate --force
        run nginx -t
        run systemctl restart nginx php${PHP_VERSION}-fpm nexora-queue mariadb redis-server
        success "Panel services restarted and caches cleared."
    fi

    if [ "${WINGS_INSTALLED:-false}" = true ]; then
        output "Repairing Wings..."
        run systemctl restart docker
        if [ -f "${WINGS_CONFIG_DIR}/config.yml" ]; then
            run systemctl restart wings
            success "Wings restarted."
        else
            warning "No ${WINGS_CONFIG_DIR}/config.yml found — Wings not restarted."
        fi
    fi

    if [ "${PANEL_INSTALLED:-false}" != true ] && [ "${WINGS_INSTALLED:-false}" != true ]; then
        warning "No recorded install found (${STATE_FILE} missing or empty) — nothing to repair."
    fi
}

# =============================================================================
# UNINSTALL
# =============================================================================

uninstall_all() {
    load_state
    step "=== Uninstall ==="
    warning "This removes the Panel and/or Wings install tracked by this script."
    warning "It does NOT touch other sites on this server, but it DOES stop/remove"
    warning "nexora-queue, wings, the Nginx vhost, and (if you confirm) the database."
    confirm "Continue with uninstall?" "no" || { output "Cancelled."; return; }

    if [ "${PANEL_INSTALLED:-false}" = true ]; then
        output "Removing Panel..."
        run systemctl stop nexora-queue || true
        run systemctl disable nexora-queue || true
        rm -f /etc/systemd/system/nexora-queue.service
        run systemctl daemon-reload

        rm -f /etc/nginx/sites-enabled/nexora.conf /etc/nginx/sites-available/nexora.conf
        run systemctl reload nginx || true

        crontab -l -u www-data 2>/dev/null | grep -vF "${PANEL_DIR}/artisan schedule:run" | crontab -u www-data - || true

        if confirm "Drop the database '${NEXORA_DB_NAME}' and delete its user?" "no"; then
            mysql -u root <<SQL || warning "Could not drop database — remove it manually if needed."
DROP DATABASE IF EXISTS \`${NEXORA_DB_NAME}\`;
DROP USER IF EXISTS '${NEXORA_DB_USER}'@'127.0.0.1';
SQL
        fi

        if confirm "Delete Panel files at ${PANEL_DIR}?" "no"; then
            rm -rf "${PANEL_DIR:?}"
        fi

        PANEL_INSTALLED=false
        success "Panel removed."
    fi

    if [ "${WINGS_INSTALLED:-false}" = true ]; then
        output "Removing Wings..."
        run systemctl stop wings || true
        run systemctl disable wings || true
        rm -f /etc/systemd/system/wings.service
        run systemctl daemon-reload
        rm -f "$WINGS_BINARY_PATH"

        if confirm "Delete Wings config at ${WINGS_CONFIG_DIR} (includes node SSL certs)?" "no"; then
            rm -rf "${WINGS_CONFIG_DIR:?}"
        fi

        WINGS_INSTALLED=false
        success "Wings removed."
    fi

    save_state
    output "Docker, PHP, MariaDB, Redis, and Nginx themselves were left installed (other things may use them)."
    output "Remove those manually with apt if you're decommissioning this server entirely."
}

# =============================================================================
# MENU
# =============================================================================

print_banner() {
    clear 2>/dev/null || true
    banner
    echo ""
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "1)" "$(t menu_1)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "2)" "$(t menu_2)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "3)" "$(t menu_3)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "4)" "$(t menu_4)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "5)" "$(t menu_5)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "6)" "$(t menu_6)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "7)" "$(t menu_7)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "8)" "$(t menu_8)"
    printf "  ${COLOR_BOLD}%-3s${COLOR_NC} %s\n" "9)" "$(t menu_9)"
    printf "  ${COLOR_DIM}%-3s${COLOR_NC} %s\n" "0)" "$(t menu_0)"
    echo -e "${COLOR_GRAY}$(_line 64)${COLOR_NC}"
}

print_help() {
    cat <<HELP
Nexora Panel + Wings Installer v${SCRIPT_VERSION}

Usage:
  sudo bash install.sh [options]

Options:
  --lang=<en|hi|bn>   Force a language (English, Hindi, Bengali). Default: en.
  --choice=<0-9>      Skip the menu and go straight to an option.
  --silent            Unattended mode: never prompts, uses env vars / config
                       defaults for everything, and fails loudly (not
                       hangs) if a required value with no safe default is
                       missing. Destructive actions (uninstall's file/DB
                       deletion) still default to "no" unless you also set
                       NEXORA_ASSUME_YES=true.
  --config=<file>     Import a config previously written by option [8]
                       (Export Configuration) before running. Values in the
                       file act as defaults/env-vars for every prompt.
  --help              Show this message and exit.

Menu options:
  1  Install Panel          6  Uninstall
  2  Install Wings          7  Plugin Manager (themes / extensions)
  3  Install Both           8  Export Configuration
  4  Update Panel           9  Import Configuration
  5  Repair Installation    0  Exit

Examples:
  sudo bash install.sh
  sudo bash install.sh --lang=bn
  sudo bash install.sh --silent --choice=1
  sudo bash install.sh --config=/root/nexora-config-export.env --choice=1

$(t made_by)
HELP
}

parse_args() {
    for arg in "$@"; do
        case "$arg" in
            --silent) SILENT_MODE=true ;;
            --lang=*) NEXORA_LANG="${arg#*=}"; NEXORA_LANG_SET=true ;;
            --choice=*) NEXORA_MENU_CHOICE="${arg#*=}" ;;
            --config=*) NEXORA_CONFIG_FILE="${arg#*=}" ;;
            --yes|--assume-yes) NEXORA_ASSUME_YES=true ;;
            -h|--help) print_help; exit 0 ;;
            *) warning "Unrecognized argument: ${arg} (see --help)" ;;
        esac
    done
    SILENT_MODE="${SILENT_MODE:-false}"
}

main() {
    parse_args "$@"
    require_root
    mkdir -p "$STATE_DIR"
    : >"$LOG_PATH"
    load_state

    if [ -n "${NEXORA_CONFIG_FILE:-}" ]; then
        config_import "$NEXORA_CONFIG_FILE"
    fi

    select_language

    local choice="${NEXORA_MENU_CHOICE:-}"

    if [ -z "$choice" ]; then
        print_banner
        read -r -p "$(t select_option): " choice
    fi

    case "$choice" in
        1) install_panel ;;
        2) install_wings ;;
        3) install_panel; install_wings ;;
        4)
            update_panel
            if [ "${WINGS_INSTALLED:-false}" = true ] && confirm "Also update Wings?" "yes"; then
                update_wings
            fi
            ;;
        5) repair_installation ;;
        6) uninstall_all ;;
        7) plugin_manager ;;
        8) config_export ;;
        9) config_import "" ;;
        0) output "$(t exiting)"; exit 0 ;;
        *) fatal "$(t invalid_option): ${choice}" ;;
    esac

    echo ""
    output "Full log: ${LOG_PATH}"
    output "Install state: ${STATE_FILE}"
    echo ""
    t made_by
    echo ""
}

main "$@"
