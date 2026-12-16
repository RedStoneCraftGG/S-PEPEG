#!/bin/sh
# Pasang: curl -fsSL <bootstrap>/setup-linux | sudo bash
# Cabut:  curl -fsSL <bootstrap>/setup-linux | sudo bash -s -- --uninstall
set -e

BOOTSTRAP_URL="https://vpn-cctv.bgn.go.id"
ARGUS_HOST="argus-core-sipgn.bgn.go.id"
# Satu pubkey per elemen. Tambah baris untuk kunci lain.
ADMIN_PUBKEYS=(
    'ssh-rsa ... bgn-infra' # Saseko: Kuncinya jangan dipasang ya...
)

log() {
    printf '%s\n' "$*" >&2
}

die() {
    log "error: $*"
    exit 1
}

[ "$(id -u)" -eq 0 ] || die "jalankan sebagai root"

pick_http() {
    if [ -n "${HTTP:-}" ]; then
        return 0
    fi
    if command -v curl >/dev/null 2>&1; then
        HTTP=curl
        return 0
    fi
    if command -v wget >/dev/null 2>&1; then
        HTTP=wget
        return 0
    fi
    die "curl atau wget diperlukan"
}

http_get() {
    pick_http
    if [ "$HTTP" = curl ]; then
        curl -fsSL "$1"
        return
    fi
    wget -qO- "$1"
}

http_post() {
    pick_http
    url=$1
    body=$2
    if [ "$HTTP" = curl ]; then
        curl -fsS -X POST -H 'Content-Type: application/json' -d "$body" "$url"
        return
    fi
    wget -qO- --header='Content-Type: application/json' --post-data="$body" "$url"
}

json_escape() {
    # Escape minimal untuk string JSON ASCII/UTF-8 tanpa kontrol.
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

prompt_fields() {
    if [ -z "${SITE_ID:-}" ]; then
        printf 'ID SPPG: ' > /dev/tty
        IFS= read -r SITE_ID < /dev/tty || true
    fi
    if [ -z "${EMAIL:-}" ]; then
        printf 'Email Kepala SPPG: ' > /dev/tty
        IFS= read -r EMAIL < /dev/tty || true
    fi
    SITE_ID=$(printf '%s' "$SITE_ID" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    EMAIL=$(printf '%s' "$EMAIL" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ -n "$SITE_ID" ] || die "ID SPPG kosong"
    [ -n "$EMAIL" ] || die "email kosong"
}

sshd_bin() {
    if command -v sshd >/dev/null 2>&1; then
        command -v sshd
        return 0
    fi
    if [ -x /usr/sbin/sshd ]; then
        printf '%s\n' /usr/sbin/sshd
        return 0
    fi
    return 1
}

start_sshd() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now ssh >/dev/null 2>&1 && return 0
        systemctl enable --now sshd >/dev/null 2>&1 && return 0
        return 1
    fi
    if command -v rc-service >/dev/null 2>&1; then
        rc-update add sshd default >/dev/null 2>&1 || true
        rc-service sshd start >/dev/null 2>&1 && return 0
        return 1
    fi
    if command -v service >/dev/null 2>&1; then
        service ssh start >/dev/null 2>&1 && return 0
        service sshd start >/dev/null 2>&1 && return 0
        return 1
    fi
    return 1
}

restart_sshd() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl try-restart ssh >/dev/null 2>&1 && return 0
        systemctl try-restart sshd >/dev/null 2>&1 && return 0
        return 1
    fi
    if command -v rc-service >/dev/null 2>&1; then
        rc-service sshd restart >/dev/null 2>&1 && return 0
        return 1
    fi
    if command -v service >/dev/null 2>&1; then
        service ssh restart >/dev/null 2>&1 && return 0
        service sshd restart >/dev/null 2>&1 && return 0
        return 1
    fi
    return 0
}

allow_root_pubkey() {
    changed=0
    for cfg in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
        [ -f "$cfg" ] || continue
        if grep -Eq '^[[:space:]]*PermitRootLogin[[:space:]]+no([[:space:]]|$)' "$cfg"; then
            sed -i -E 's/^[[:space:]]*PermitRootLogin[[:space:]]+no([[:space:]]|$)/PermitRootLogin prohibit-password/' "$cfg" \
                || die "Pre-instalasi gagal (sshd)"
            changed=1
        fi
    done
    if [ "$changed" -eq 1 ]; then
        restart_sshd || die "Pre-instalasi gagal (sshd)"
    fi
}

install_admin_pubkey() {
    dir=/root/.ssh
    file=$dir/authorized_keys
    [ "${#ADMIN_PUBKEYS[@]}" -gt 0 ] || die "pubkey admin kosong"
    mkdir -p "$dir"
    chmod 700 "$dir"
    touch "$file"
    chmod 600 "$file"
    for key in "${ADMIN_PUBKEYS[@]}"; do
        blob=$(printf '%s\n' "$key" | awk '{print $2}')
        [ -n "$blob" ] || die "pubkey admin kosong"
        label=$(printf '%s\n' "$key" | awk 'NF > 2 { print $3 }')
        [ -n "$label" ] || label=admin
        if grep -Fq "$blob" "$file"; then
            continue
        fi
        printf '%s\n' "$key" >> "$file"
    done
    log "Pubkey $label dipasang di $file."
}

ensure_openssh() {
    if ! sshd_bin >/dev/null 2>&1; then
        log "Memasang OpenSSH server..."
        if command -v apk >/dev/null 2>&1; then
            apk add --no-cache openssh
        elif command -v apt-get >/dev/null 2>&1; then
            apt-get update
            DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server
        else
            die "Pre-instalasi gagal (openssh)"
        fi
    else
        log "Pre-instalasi gagal (openssh)"
    fi
    sshd_bin >/dev/null 2>&1 || die "Pre-instalasi gagal (openssh)"
    if command -v ssh-keygen >/dev/null 2>&1; then
        ssh-keygen -A >/dev/null 2>&1 || true
    fi
    start_sshd || die "Pre-instalasi gagal (sshd)"
    install_admin_pubkey
    allow_root_pubkey
}

tailscale_backend_state() {
    if command -v timeout >/dev/null 2>&1; then
        timeout 5 tailscale status --json 2>/dev/null \
            | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
            | head -n 1 || true
        return 0
    fi
    tailscale status --json 2>/dev/null \
        | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
        | head -n 1 || true
}

confirm_uninstall() {
    # Kode hanya ada di proses ini. Tidak dikirim ke server.
    code=$(od -An -N8 -tu1 /dev/urandom | awk 'BEGIN { chars = "1234567890" } { for (i = 1; i <= NF; i++) printf "%s", substr(chars, ($i % 32) + 1, 1) }')
    [ "${#code}" -eq 8 ] || die "gagal inisiasi penghapusan koneksi VPN (kode)"
    log "Kode uninstall: $code"
    printf 'Ketik ulang kode di atas: ' > /dev/tty
    IFS= read -r typed < /dev/tty || true
    typed=$(printf '%s' "$typed" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ "$typed" = "$code" ] || die "kode tidak sama. Penghapusan koneksi VPN dibatalkan."
}

uninstall_tailscale() {
    [ "$(id -u)" -eq 0 ] || die "Perlu akses root untuk penghapusan VPN"
    if ! command -v tailscale >/dev/null 2>&1 && [ ! -d /var/lib/tailscale ]; then
        die "Penghapusan koneksi VPN dibatalkan. VPN belum terpasang."
    fi
    confirm_uninstall
    log "Penghapusan koneksi VPN..."
    systemctl stop tailscaled >/dev/null 2>&1 || true
    systemctl disable tailscaled >/dev/null 2>&1 || true
    if command -v rc-service >/dev/null 2>&1; then
        rc-service tailscaled stop >/dev/null 2>&1 || true
        rc-update del tailscaled default >/dev/null 2>&1 || true
    fi
    rm -rf /var/lib/tailscale
    log "Koneksi VPN berhasil dihapus."
}

ensure_tailscale() {
    if command -v tailscale >/dev/null 2>&1 && [ -d /var/lib/tailscale ]; then
        case "$(tailscale_backend_state)" in
            NeedsLogin)
                ;;
            *)
                die "VPN sudah terpasang. Setup dibatalkan."
                ;;
        esac
    fi
    systemctl stop tailscaled >/dev/null 2>&1 || true
    rm -rf /var/lib/tailscale >/dev/null 2>&1 || true
    if command -v tailscale >/dev/null 2>&1; then
        if command -v systemctl >/dev/null 2>&1; then
            systemctl enable tailscaled >/dev/null 2>&1 || true
        fi
        if command -v rc-update >/dev/null 2>&1; then
            rc-update add tailscaled default >/dev/null 2>&1 || true
        fi
        log "VPN sudah terpasang."
        return 0
    fi
    log "Memasang VPN..."
    http_get https://tailscale.com/install.sh | TAILSCALE_VERSION=1.106.5 sh
    command -v tailscale >/dev/null 2>&1 || die "gagal memasang VPN"
}

enroll() {
    body=$(printf '{"site_id":"%s","email":"%s"}' \
        "$(json_escape "$SITE_ID")" \
        "$(json_escape "$EMAIL")")

    resp=$(http_post "$BOOTSTRAP_URL/enroll" "$body") || die "enroll ditolak. Pastikan sudah terdaftar piloting, serta ID dan Email KaSPPG Benar."

    LOGIN_SERVER=$(printf '%s' "$resp" | sed -n 's/.*"login_server"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    AUTH_KEY=$(printf '%s' "$resp" | sed -n 's/.*"auth_key"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    GATEWAY_IP=$(printf '%s' "$resp" | sed -n 's/.*"gateway_ip"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    [ -n "$LOGIN_SERVER" ] || die "respons enroll tanpa login_server"
    [ -n "$AUTH_KEY" ] || die "respons enroll tanpa auth_key"
    if [ -n "$ARGUS_HOST" ]; then
        [ -n "$GATEWAY_IP" ] || die "respons enroll tanpa gateway_ip"
    fi
}

is_ipv4() {
    printf '%s\n' "$1" | awk -F. '
        NF != 4 { exit 1 }
        {
            for (i = 1; i <= 4; i++) {
                if ($i !~ /^[0-9]+$/) exit 1
                if (length($i) > 1 && substr($i, 1, 1) == "0") exit 1
                if ($i + 0 > 255) exit 1
            }
        }
    '
}

inject_argus_host() {
    [ -n "$ARGUS_HOST" ] || return 0
    is_ipv4 "$GATEWAY_IP" || die "gateway_ip bukan IPv4"
    tmp=$(mktemp)
    if [ -f /etc/hosts ]; then
        awk -v name="$ARGUS_HOST" '
            {
                n = split($0, f, /[[:space:]]+/)
                skip = 0
                for (i = 2; i <= n; i++) if (f[i] == name) skip = 1
                if (!skip) print
            }
        ' /etc/hosts > "$tmp" || die "tidak bisa menulis /etc/hosts untuk $ARGUS_HOST"
    fi
    printf '%s\t%s\n' "$GATEWAY_IP" "$ARGUS_HOST" >> "$tmp" \
        || die "tidak bisa menulis /etc/hosts untuk $ARGUS_HOST"
    cat "$tmp" > /etc/hosts || die "tidak bisa menulis /etc/hosts untuk $ARGUS_HOST"
    rm -f "$tmp"
    log "$ARGUS_HOST -> $GATEWAY_IP"
}

trust_derp_cert() {
    if ! command -v update-ca-certificates >/dev/null 2>&1; then
        if command -v apk >/dev/null 2>&1; then
            apk add --no-cache ca-certificates
        elif command -v apt-get >/dev/null 2>&1; then
            apt-get update
            apt-get install -y ca-certificates
        else
            die "Pre-instalasi gagal (sertifikat)"
        fi
    fi
    tmp=/tmp/headscale-derp.crt
    http_get "$BOOTSTRAP_URL/enroll/$SITE_ID/derp.crt" > "$tmp"
    grep -q 'BEGIN CERTIFICATE' "$tmp" || die "Pre-instalasi gagal (sertifikat)"
    mkdir -p /usr/local/share/ca-certificates
    cp "$tmp" /usr/local/share/ca-certificates/headscale-derp.crt
    rm -f "$tmp"
    update-ca-certificates
    if command -v systemctl >/dev/null 2>&1 && systemctl cat tailscaled.service >/dev/null 2>&1; then
        systemctl restart tailscaled
    fi
    log "Sertifikat koordinasi dipasang."
}

before_tailscale_up() {
    :
}



bring_up() {
    before_tailscale_up
    log "Menghubungkan ke koordinasi $LOGIN_SERVER..."
    # Jangan echo AUTH_KEY.
    tailscale up \
        --login-server="$LOGIN_SERVER" \
        --auth-key="$AUTH_KEY" \
        --hostname="$SITE_ID" \
        --accept-routes=false \
        --accept-dns=false \
        --reset
}

wait_local() {
    i=0
    while [ "$i" -lt 60 ]; do
        if tailscale status >/dev/null 2>&1; then
            ip=$(tailscale ip -4 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)
            if [ -n "$ip" ]; then
                log "VPN sudah terhubung ke server."
                return 0
            fi
        fi
        i=$((i + 1))
        sleep 2
    done
    die "VPN belum terhubung ke server"
}

sync_until_enrolled() {
    pick_http
    i=0
    while [ "$i" -lt 60 ]; do
        if [ "$HTTP" = curl ]; then
            status=$(curl -fsS -X POST "$BOOTSTRAP_URL/enroll/$SITE_ID/sync" || true)
        else
            status=$(wget -qO- --post-data='' "$BOOTSTRAP_URL/enroll/$SITE_ID/sync" || true)
        fi
        case "$status" in
            *'"status":"enrolled"'*|*'"status": "enrolled"'*)
                log "Site terikat. Enrollment ditutup."
                return 0
                ;;
        esac
        i=$((i + 1))
        sleep 2
    done
    die "sync belum enrolled"
}

UNINSTALL=0
for arg in "$@"; do
    case "$arg" in
        --uninstall) UNINSTALL=1 ;;
        *) die "argumen tidak dikenal: $arg" ;;
    esac
done
if [ "$UNINSTALL" -eq 1 ]; then
    uninstall_tailscale
    exit 0
fi

exit_if_connected() {
    command -v tailscale >/dev/null 2>&1 || return 0
    state=$(tailscale status --json 2>/dev/null | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)
    if [ "$state" != "Running" ]; then
        [ -n "$state" ] && return 0
        ip=$(tailscale ip -4 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)
        [ -n "$ip" ] || return 0
    else
        ip=$(tailscale ip -4 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)
    fi
    if [ -n "${ip:-}" ]; then
        log "VPN sudah terpasang dengan benar dan berhasil terhubung ke server."
        exit 0
    fi
    log "VPN sudah terpasang dengan benar tetapi belum terhubung ke server."
}

stop_tailscaled() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl stop tailscaled >/dev/null 2>&1 || true
        return 0
    fi
    if command -v rc-service >/dev/null 2>&1; then
        rc-service tailscale stop >/dev/null 2>&1 || true
        rc-service tailscaled stop >/dev/null 2>&1 || true
        return 0
    fi
    if command -v service >/dev/null 2>&1; then
        service tailscaled stop >/dev/null 2>&1 || true
        service tailscale stop >/dev/null 2>&1 || true
    fi
}

prompt_uninstall() {
    host=$(tailscale status --json 2>/dev/null | sed -n 's/.*"HostName"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)
    host=$(printf '%s' "$host" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '[:upper:]' '[:lower:]')
    [ -n "$host" ] || die "hostname VPN tidak terbaca"
    printf 'ID SPPG: ' > /dev/tty
    IFS= read -r id < /dev/tty || true
    id=$(printf '%s' "$id" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '[:upper:]' '[:lower:]')
    [ -n "$id" ] || die "id sppg kosong"
    [ "$id" = "$host" ] || die "id sppg tidak cocok"
    code=$(od -An -N8 -tu1 /dev/urandom | awk '{
        chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        n = length(chars)
        for (i = 1; i <= NF; i++) printf "%s", substr(chars, ($i % n) + 1, 1)
    }')
    [ "${#code}" -eq 8 ] || die "gagal membuat kode konfirmasi"
    printf 'Kode: %s\n' "$code" > /dev/tty
    printf 'Ketik kode: ' > /dev/tty
    IFS= read -r typed < /dev/tty || true
    typed=$(printf '%s' "$typed" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '[:lower:]' '[:upper:]')
    [ "$typed" = "$code" ] || die "kode tidak cocok"
}

uninstall_tailscale() {
    command -v tailscale >/dev/null 2>&1 || die "VPN tidak terpasang"
    prompt_uninstall
    tailscale logout >/dev/null 2>&1 || true
    stop_tailscaled
    rm -f /var/lib/tailscale/tailscaled.state
    log "VPN berhasil dihapus."
}

if [ "${1:-}" = "--uninstall" ]; then
    uninstall_tailscale
    exit 0
fi

exit_if_connected
prompt_fields
ensure_openssh
ensure_tailscale
enroll
inject_argus_host
trust_derp_cert
bring_up
wait_local
sync_until_enrolled
log "Selesai."
