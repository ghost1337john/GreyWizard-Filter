#!/usr/bin/env bash
# ============================================================
# GreyWizard-Filter – Script d'installation de la stack
#
# Usage : sudo ./install.sh
#
# Ce script :
#   1. Vérifie les prérequis (Docker, Docker Compose, curl)
#   2. Prépare l'environnement (.env, squid.conf, dossiers)
#   3. Libère le port 53 si systemd-resolved l'occupe
#   4. Démarre la stack
#   5. Au premier lancement : laisse faire l'assistant web AdGuard Home
#      (port 3000) ; à la relance, applique ADGUARD_PORT
#   6. Affiche un résumé des services disponibles
# ============================================================

set -euo pipefail

# ── Couleurs ─────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADGUARD_YAML="config/adguardhome/conf/AdGuardHome.yaml"

log_info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# ── Bannière ─────────────────────────────────────────────────
print_banner() {
  echo ""
  echo -e "${CYAN}${BOLD}  GreyWizard-Filter – AdGuard Home + Squid + Traefik${NC}"
  echo "  ─────────────────────────────────────────────────────────────────"
  echo ""
}

# ── Vérification des prérequis ───────────────────────────────
check_prerequisites() {
  log_info "Vérification des prérequis..."

  if [[ "${EUID}" -ne 0 ]]; then
    log_error "Ce script doit être exécuté en root : sudo ./install.sh"
    exit 1
  fi

  if ! command -v docker &>/dev/null; then
    log_error "Docker n'est pas installé. Lancez d'abord : sudo ./scripts/bootstrap-prereqs.sh"
    exit 1
  fi
  log_success "Docker $(docker --version | grep -oE '[0-9]+\.[0-9]+' | head -1) détecté"

  if docker compose version &>/dev/null; then
    COMPOSE_CMD="docker compose"
    log_success "Docker Compose (plugin) détecté"
  elif command -v docker-compose &>/dev/null; then
    COMPOSE_CMD="docker-compose"
    log_success "Docker Compose (standalone) détecté"
  else
    log_error "Docker Compose n'est pas installé."
    exit 1
  fi

  if ! command -v curl &>/dev/null; then
    log_warn "curl n'est pas installé (recommandé pour les tests)."
  fi
}

# ── Libération du port 53 ────────────────────────────────────
# Sur Ubuntu/Debian, systemd-resolved écoute sur 127.0.0.53:53 et
# empêche AdGuard Home de publier le port 53. On désactive seulement
# son « stub listener » : le DNS de l'hôte continue de fonctionner.
free_port_53() {
  if ! ss -lnup 2>/dev/null | grep -qE '127\.0\.0\.5[34]%?[a-z0-9]*:53[[:space:]]'; then
    return
  fi
  if ! systemctl is-active --quiet systemd-resolved; then
    return
  fi

  log_info "systemd-resolved occupe le port 53 : désactivation de son stub listener..."
  mkdir -p /etc/systemd/resolved.conf.d
  cat > /etc/systemd/resolved.conf.d/greywizard.conf <<'EOF'
# GreyWizard-Filter : libère le port 53 pour AdGuard Home
[Resolve]
DNSStubListener=no
EOF
  # /etc/resolv.conf doit pointer vers les vrais serveurs, plus vers 127.0.0.53
  if [[ -f /run/systemd/resolve/resolv.conf ]]; then
    ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
  fi
  systemctl restart systemd-resolved
  log_success "Port 53 libéré (le DNS de l'hôte reste géré par systemd-resolved)."
}

# ── Vérification des ports ───────────────────────────────────
check_ports() {
  log_info "Vérification des ports..."
  free_port_53

  # Si la stack tourne déjà, ses propres ports sont occupés : pas de conflit
  local stack_running=false
  if docker ps --format '{{.Names}}' 2>/dev/null | grep -qE '^(adguardhome|traefik|squid)$'; then
    stack_running=true
  fi

  local port
  for port in 53 80 443 3000 "${SQUID_PORT:-3128}" 8080 "${ADGUARD_PORT}"; do
    if ss -lntup 2>/dev/null | grep -qE "[:.]${port}[[:space:]]"; then
      if [[ "${stack_running}" == true ]]; then
        log_info "Port ${port} déjà utilisé (probablement par la stack en cours)."
      else
        log_warn "Port ${port} déjà utilisé — vérifiez qu'aucun autre service ne l'occupe."
      fi
    else
      log_success "Port ${port} disponible"
    fi
  done
}

# ── Squid : génération de squid.conf depuis le modèle ────────
generate_squid_conf() {
  local template="config/squid/squid.conf.example"
  local target="config/squid/squid.conf"
  if [[ -f "${target}" ]]; then
    log_success "${target} existant conservé"
    return
  fi
  local lan_cidr="${LAN_CIDR:-}"
  if [[ -z "${lan_cidr}" ]]; then
    lan_cidr="$(awk -F. '{print $1"."$2"."$3".0/24"}' <<<"${SERVER_IP}")"
  fi
  sed -e "s|YOUR_LAN_CIDR|${lan_cidr}|g" \
      -e "s|YOUR_SERVER_IP|${SERVER_IP}|g" \
      -e "s|YOUR_DNS_IP|${SERVER_IP}|g" \
      -e "s|^http_port .*|http_port 3128|" \
      "${template}" > "${target}"
  log_success "${target} généré (LAN ${lan_cidr}, DNS ${SERVER_IP})"
}

# ── Préparation de l'environnement ───────────────────────────
prepare_environment() {
  log_info "Préparation de l'environnement..."
  cd "${SCRIPT_DIR}"

  if [[ ! -f ".env" ]]; then
    log_info "Aucun fichier .env trouvé : lancement de la génération interactive."
    bash scripts/generate-env.sh
  else
    log_success "Fichier .env existant trouvé"
  fi

  # Charger les variables du .env
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a

  local var
  for var in SERVER_IP DOMAIN ADGUARD_PORT; do
    if [[ -z "${!var:-}" || "${!var}" == replace_with_* ]]; then
      log_error "La variable ${var} n'est pas renseignée dans .env (relancez scripts/generate-env.sh)."
      exit 1
    fi
  done

  mkdir -p config/adguardhome/work config/adguardhome/conf traefik_certs
  chmod 700 config/adguardhome/work config/adguardhome/conf

  generate_squid_conf

  if grep -q 'replace_with_bcrypt_hash' config/traefik/dynamic/middlewares.yml; then
    log_warn "Le hash basicAuth Traefik est encore un placeholder."
    log_warn "Générez-le avec : htpasswd -nB admin"
    log_warn "puis collez la ligne obtenue dans config/traefik/dynamic/middlewares.yml."
    log_warn "Tant qu'il n'est pas remplacé, le dashboard Traefik reste inaccessible."
  fi

  if [[ ! -f "traefik_certs/local.crt" || ! -f "traefik_certs/local.key" ]]; then
    log_warn "Pas de certificat local dans traefik_certs/ : Traefik utilisera Let's Encrypt"
    log_warn "(domaine public + token Cloudflare) ou, à défaut, son certificat auto-signé."
    log_warn "Pour un certificat local : ./scripts/generate-traefik-cert.sh (ou mkcert)."
  fi
}

# ── Démarrage de la stack ────────────────────────────────────
start_stack() {
  log_info "Démarrage de la stack..."
  cd "${SCRIPT_DIR}"
  ${COMPOSE_CMD} pull
  ${COMPOSE_CMD} up -d --remove-orphans
  log_success "Stack démarrée."

  if [[ ! -f "${ADGUARD_YAML}" ]]; then
    echo ""
    echo -e "${YELLOW}───────────────────────────────────────────────────────────────${NC}"
    echo -e "${YELLOW}${BOLD}Première initialisation d'AdGuard Home${NC}"
    echo -e "${YELLOW}1. Ouvrez http://${SERVER_IP}:3000 dans votre navigateur.${NC}"
    echo -e "${YELLOW}2. Dans l'assistant, gardez :${NC}"
    echo -e "${YELLOW}     - Interface web d'administration : toutes les interfaces, port 3000${NC}"
    echo -e "${YELLOW}     - Serveur DNS                    : toutes les interfaces, port 53${NC}"
    echo -e "${YELLOW}   puis choisissez l'identifiant et le mot de passe administrateur.${NC}"
    echo -e "${YELLOW}3. Relancez : sudo ./install.sh${NC}"
    echo -e "${YELLOW}   L'interface passera alors sur le port ${ADGUARD_PORT} (ADGUARD_PORT).${NC}"
    echo -e "${YELLOW}───────────────────────────────────────────────────────────────${NC}"
    echo ""
    exit 0
  fi
}

# ── Adaptation de la configuration AdGuard Home ──────────────
adapt_adguardhome_config() {
  log_info "Application du port d'administration AdGuard Home (${ADGUARD_PORT})..."

  if grep -qE "^[[:space:]]+address: 0\.0\.0\.0:${ADGUARD_PORT}\$" "${ADGUARD_YAML}"; then
    log_success "AdGuard Home écoute déjà sur le port ${ADGUARD_PORT}."
    return
  fi

  if command -v yq >/dev/null 2>&1; then
    yq -i '.http.address = "0.0.0.0:" + strenv(ADGUARD_PORT)' "${ADGUARD_YAML}"
  else
    # Remplace la ligne « address: » de la section http:
    sed -i "/^http:/,/^[^ ]/ s|^\( *address:\).*|\1 0.0.0.0:${ADGUARD_PORT}|" "${ADGUARD_YAML}"
  fi

  ${COMPOSE_CMD} restart adguardhome
  log_success "AdGuard Home redémarré sur le port ${ADGUARD_PORT}."
}

# ── Résumé ───────────────────────────────────────────────────
print_summary() {
  echo ""
  echo -e "${CYAN}${BOLD}  ── Services disponibles ──────────────────────────────────${NC}"
  echo -e "  ${GREEN}AdGuard Home${NC}       →  http://${SERVER_IP}:${ADGUARD_PORT}  (ou https://adguard.${DOMAIN})"
  echo -e "  ${GREEN}Traefik dashboard${NC}  →  https://traefik.${DOMAIN}/dashboard/"
  echo -e "  ${GREEN}Proxy Squid${NC}        →  ${SERVER_IP}:${SQUID_PORT:-3128}"
  echo ""
  echo -e "  ${YELLOW}Configurez le DNS de vos clients (ou le DHCP) vers ${SERVER_IP}.${NC}"
  echo -e "  ${YELLOW}Optionnel : Quad9 en amont via un VPS → docs/QUAD9-VIA-VPS.md${NC}"
  echo ""
}

# ── Main ─────────────────────────────────────────────────────
main() {
  print_banner
  check_prerequisites
  prepare_environment
  check_ports
  start_stack
  adapt_adguardhome_config
  print_summary
}

main "$@"
