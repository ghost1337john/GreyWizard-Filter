#!/usr/bin/env bash
# ============================================================
# GreyWizard-Filter – Génération interactive du fichier .env
#
# Usage : ./scripts/generate-env.sh
#
# Crée (ou recrée) le fichier .env à la racine du projet.
# Un .env existant est sauvegardé en .env.bak avant d'être remplacé.
# ============================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ROOT_DIR}/.env"

# Ports déjà utilisés par la stack : interdits pour l'interface AdGuard
RESERVED_PORTS=(53 80 443 3000 3128 8080)

is_valid_ip() {
  [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

is_reserved_port() {
  local p
  for p in "${RESERVED_PORTS[@]}"; do
    [[ "$1" == "$p" ]] && return 0
  done
  return 1
}

echo -e "${BLUE}Génération interactive du fichier .env${NC}"
echo "Les valeurs entre crochets sont proposées par défaut (Entrée pour les garder)."
echo ""

read -rp "Fuseau horaire [Europe/Paris] : " TZ_VALUE
TZ_VALUE=${TZ_VALUE:-Europe/Paris}

read -rp "Domaine utilisé par les URL de la stack (ex: lab.example.com, home.arpa) [home.arpa] : " DOMAIN
DOMAIN=${DOMAIN:-home.arpa}

while true; do
  read -rp "IP LAN du serveur qui héberge la stack [192.168.10.10] : " SERVER_IP
  SERVER_IP=${SERVER_IP:-192.168.10.10}
  is_valid_ip "${SERVER_IP}" && break
  echo -e "${RED}Adresse IP invalide.${NC}"
done

DEFAULT_CIDR="$(awk -F. '{print $1"."$2"."$3".0/24"}' <<<"${SERVER_IP}")"
read -rp "Réseau LAN autorisé à utiliser le proxy Squid [${DEFAULT_CIDR}] : " LAN_CIDR
LAN_CIDR=${LAN_CIDR:-${DEFAULT_CIDR}}

while true; do
  read -rp "Port de l'interface web AdGuard Home après installation [8081] : " ADGUARD_PORT
  ADGUARD_PORT=${ADGUARD_PORT:-8081}
  if [[ ! "${ADGUARD_PORT}" =~ ^[0-9]+$ ]] || (( ADGUARD_PORT < 1 || ADGUARD_PORT > 65535 )); then
    echo -e "${RED}Port invalide.${NC}"
  elif is_reserved_port "${ADGUARD_PORT}"; then
    echo -e "${RED}Le port ${ADGUARD_PORT} est déjà utilisé par la stack (${RESERVED_PORTS[*]}).${NC}"
  else
    break
  fi
done

read -rp "Port du proxy Squid sur l'hôte [3128] : " SQUID_PORT
SQUID_PORT=${SQUID_PORT:-3128}

if [[ -f "${ENV_FILE}" ]]; then
  cp "${ENV_FILE}" "${ENV_FILE}.bak"
  echo -e "${YELLOW}.env existant sauvegardé dans .env.bak${NC}"
fi

cat > "${ENV_FILE}" <<EOF
# ============================================================
# GreyWizard-Filter – Variables d'environnement
# Généré par scripts/generate-env.sh le $(date '+%Y-%m-%d %H:%M')
# ============================================================

# ── Général ──────────────────────────────────────────────────
TZ=${TZ_VALUE}
DOMAIN=${DOMAIN}
SERVER_IP=${SERVER_IP}
LAN_CIDR=${LAN_CIDR}

# ── AdGuard Home ─────────────────────────────────────────────
ADGUARD_PORT=${ADGUARD_PORT}

# ── Squid ────────────────────────────────────────────────────
SQUID_PORT=${SQUID_PORT}

# ── Traefik / Let's Encrypt (DNS-01 Cloudflare, optionnel) ───
# Nécessite un domaine public. Ne jamais commiter un vrai token.
# L'adresse email ACME se règle dans config/traefik/traefik.yml.
CF_DNS_API_TOKEN=replace_with_your_cloudflare_api_token
EOF
chmod 600 "${ENV_FILE}"
# Lancé via sudo (par install.sh) : rendre le .env à l'utilisateur, pour que
# deploy.sh et test-stack.sh puissent le lire sans sudo
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  chown "${SUDO_USER}:" "${ENV_FILE}"
fi

echo ""
echo -e "${GREEN}Fichier .env généré :${NC}"
grep -v '^#' "${ENV_FILE}" | grep -v '^$'
echo ""
echo -e "${YELLOW}Prochaines étapes :${NC}"
echo "  1. (Traefik) htpasswd -nB admin  → coller la ligne dans config/traefik/dynamic/middlewares.yml"
echo "  2. sudo ./install.sh"
echo "  3. Terminez l'assistant AdGuard Home sur http://${SERVER_IP}:3000 (identifiant et mot de passe"
echo "     administrateur choisis à cette étape), puis relancez sudo ./install.sh"
