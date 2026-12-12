#!/usr/bin/env bash
# ============================================================
# GreyWizard-Filter – Tests de la stack
#
# Usage : ./scripts/test-stack.sh
#
# Vérifie :
#   1. La syntaxe des fichiers YAML (si yamllint est installé)
#   2. L'état de santé des conteneurs
#   3. La résolution DNS via AdGuard Home
#   4. Optionnel : le tunnel wg-quad9 et Quad9 en amont
#      (voir docs/QUAD9-VIA-VPS.md)
# ============================================================

set -euo pipefail
shopt -s globstar nullglob

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

set -a
# shellcheck disable=SC1091
[[ -f .env ]] && . ./.env
set +a

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

FAILED=0

log_info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; FAILED=1; }

# ── 1. Syntaxe YAML ──────────────────────────────────────────
log_info "Vérification de la syntaxe YAML..."
if command -v yamllint &>/dev/null; then
  if yamllint -d relaxed docker-compose.yml config/**/*.yml; then
    log_success "Fichiers YAML valides."
  else
    log_error "Erreur de syntaxe YAML."
  fi
else
  log_warn "yamllint non installé, vérification ignorée (apt install yamllint)."
fi

# ── 2. Santé des conteneurs ──────────────────────────────────
log_info "Vérification de la santé des conteneurs..."
if ! command -v docker &>/dev/null; then
  log_error "Docker n'est pas installé."
  exit 1
fi
for svc in traefik adguardhome squid; do
  STATUS=$(docker inspect -f '{{.State.Health.Status}}' "${svc}" 2>/dev/null || echo "absent")
  if [[ "${STATUS}" == "healthy" ]]; then
    log_success "Conteneur ${svc} : healthy"
  else
    log_warn "Conteneur ${svc} : ${STATUS}"
  fi
done

# ── 3. DNS via AdGuard Home ──────────────────────────────────
log_info "Vérification de la résolution DNS..."
if command -v dig &>/dev/null; then
  if [[ -n "$(dig +short +time=3 +tries=1 example.com @127.0.0.1 2>/dev/null)" ]]; then
    log_success "AdGuard Home résout example.com."
  else
    log_error "AdGuard Home ne répond pas sur 127.0.0.1:53."
  fi
else
  log_warn "dig non installé, test DNS ignoré (apt install dnsutils)."
fi

# ── 4. Optionnel : Quad9 via le VPS ──────────────────────────
if ip link show wg-quad9 &>/dev/null; then
  log_info "Tunnel wg-quad9 détecté : vérification de Quad9 en amont..."
  QUAD9=$(dig +short +time=3 +tries=1 on.quad9.net TXT @127.0.0.1 2>/dev/null | tr -d '"')
  if [[ "${QUAD9}" == "yes.quad9.net" ]]; then
    log_success "AdGuard Home passe bien par Quad9 (on.quad9.net → yes)."
  else
    log_warn "on.quad9.net ne répond pas « yes » : le tunnel est peut-être tombé et AdGuard utilise son serveur de repli."
    log_warn "Voir docs/QUAD9-VIA-VPS.md, section Dépannage."
  fi
fi

echo ""
if [[ "${FAILED}" -eq 0 ]]; then
  log_success "Tests terminés."
else
  echo -e "${RED}[ERROR]${NC} Au moins un test a échoué." >&2
  exit 1
fi
