# Changelog – Stack DNS/Proxy/Reverse Proxy

## [1.2.0] – 2026-12-12
Audit complet de cohérence des scripts, configurations et documentation.

### Corrigé
- `install.sh` : le fichier commençait par des commandes placées avant le shebang (shebang invalide) ; elles sont déplacées dans la préparation de l'environnement.
- `install.sh` : l'assistant AdGuard Home était annoncé sur `ADGUARD_PORT` au lieu du port 3000 ; le message détaille maintenant les réglages à garder.
- `install.sh` : la libération du port 53 masquait `systemd-resolved` et redémarrait `networking` (absent sur Ubuntu, ce qui arrêtait le script) ; seul le « stub listener » est désormais désactivé, le DNS de l'hôte continue de fonctionner.
- `install.sh` / `deploy.sh` : la détection du hash basicAuth Traefik cherchait un placeholder qui n'existe pas ; la commande `htpasswd` conseillée doublait les `$`, ce qui est faux pour un fichier de configuration dynamique.
- `scripts/deploy.sh` : erreur de syntaxe (un `fi` en trop) qui empêchait le script de s'exécuter ; le ping Traefik visait le port 80 au lieu de 8080 ; le test DNS cherchait une IP codée en dur.
- `scripts/generate-env.sh` : ajoutait des lignes à un `.env` existant sans écrire `SERVER_IP` ni `TZ`, écrasait `squid.conf` par une configuration sans règles d'accès ni DNS, et affirmait à tort que le mot de passe AdGuard par défaut était `admin`.
- Conflit de ports : `ADGUARD_PORT` valait 8080 par défaut, déjà publié par Traefik ; le défaut est maintenant 8081 et les ports de la stack sont refusés.
- `scripts/test-stack.sh` : testait un conteneur `pihole` inexistant au lieu d'`adguardhome` ; `config/**/*.yml` ne parcourait pas les sous-dossiers.
- `docker-compose.yml` : ports publiés au format `":53:53"` remplacés par `"53:53"` ; `SQUID_PORT` est réellement utilisé ; les certificats sont montés depuis `traefik_certs/`, ce qui rend `generate-traefik-cert.sh` et `tls.yml` utilisables (l'ancien volume nommé ne voyait jamais ces fichiers).
- `scripts/install-ssh-server.sh` : le groupe `sudo` n'existe pas sur Fedora/RHEL/Arch (groupe `wheel`) ; fail2ban ne démarrait pas sur Debian 12+ faute de `/var/log/auth.log` (passage au backend systemd et prise en compte du port SSH personnalisé).

### Modifié
- `config/squid/squid.conf` devient le modèle `squid.conf.example` ; `install.sh` génère `squid.conf` (non versionné) à partir de `LAN_CIDR` et `SERVER_IP`.
- `.env.example` complété (`ADGUARD_PORT`, `LAN_CIDR`) ; variables inutilisées retirées (`DNS_ENGINE`, `ACME_EMAIL`, `TRAEFIK_LOG_LEVEL`).
- `AdGuardHome.yaml.example` réécrit au format actuel d'AdGuard Home (serveur amont via le tunnel, repli DNS4EU, rewrites).
- `config/traefik/dynamic/tls.yml` : bloc de certificat local prêt à décommenter.
- README réécrit : démarrage rapide exact (deux passages d'`install.sh`), structure réelle du projet, table des scripts, services et ports, TLS en lab privé, entrées DNS locales.
- `network/topology.md` réécrit (suppression des restes Pi-hole, ajout du tunnel vers le VPS) ; FAQ et guides de configuration mis à jour.
- `test-stack.sh` vérifie aussi que Quad9 répond quand le tunnel `wg-quad9` existe.

### Ajouté
- `.gitattributes` : fins de ligne LF forcées (les scripts restent exécutables même extraits sous Windows).
- Workflow GitHub Actions `lint` : shellcheck, yamllint, `docker compose config`.

### Supprimé
- `save.sh` (fragment de code isolé, inutilisable) et `config/adguardhome/conf/lab.conf` (non utilisé).

## [1.1.0] – 2026-12-12
### Ajouté
- Guide `docs/QUAD9-VIA-VPS.md` : résolution DNS via Quad9 à travers un VPS hors de France (tunnel WireGuard + Unbound en DNS-over-TLS), avec repli automatique sur DNS4EU, vérifications, rotation de clé et dépannage. Quad9 ne répond plus aux IP françaises depuis le 24 novembre 2026.
- Guide `docs/WIFI-DMZ-OPNSENSE.md` : forcer le DNS d'un Wi-Fi en DMZ derrière OPNsense vers AdGuard Home (alias, règles, redirection NAT, chaîne Docker `DOCKER-USER`, réglages des appareils).
- Modèles de configuration : `config/vps/unbound/quad9.conf.example`, `config/vps/wireguard/wg0-peer.conf.example`, `config/wireguard/wg-quad9.conf.example`, `config/ufw/after.rules.docker-user.example`.
- Section « Serveur DNS amont : Quad9 via un VPS » dans le README et entrées FAQ associées.

### Modifié
- Projet rendu neutre : suppression des derniers noms d'hôtes et adresses de l'infrastructure du mainteneur ; tous les exemples utilisent désormais le plan `192.168.10.0/24` (`host1`, `gw`, `media`).
- `.gitignore` : les clés (`*.key`, `*.pub`) et configurations WireGuard réelles (`wg*.conf`) ne sont jamais commitées.

## [1.0.1] – 2026-04-01
- Nettoyage des exemples et de la documentation pour supprimer les valeurs sensibles, hashes, emails et tokens réels.
- Clarification de la différence entre domaine interne et domaine public pour l'utilisation de Let's Encrypt.
- Ajout d'instructions explicites indiquant qu'un domaine public enregistré est requis pour DNS-01 avec Traefik.
- Harmonisation du README, de la FAQ et des guides de configuration autour des placeholders `${DOMAIN}` et des valeurs à renseigner.

## [Unreleased]
- Améliorations continues de la documentation et des scripts
- Harmonisation de la documentation avec la variable DOMAIN du .env (remplace TRAEFIK_DOMAIN)
- Ajout d’exemples de configuration pour AdGuard Home
- Ajout d’une FAQ et d’une section debug
- Désactivation temporaire de l'injection automatique des entrées DNS (rewrites) dans AdGuard Home lors de l'installation (ajout manuel requis)
- Mise à jour du README pour refléter ce changement et informer sur l'état de Traefik (toujours en test)

## [1.0.0] – 2026-03-30
- Stack générique AdGuard Home + Squid + Traefik
- Génération interactive du .env et des configs
- AdGuard Home comme moteur DNS unique
- Scripts d’installation, déploiement, update, test, SSH
- Documentation complète (README, exemples, schéma réseau)
- Gestion automatique des volumes et profils Docker Compose
- Prise en charge Ubuntu/Debian, Fedora/RHEL, Arch Linux
