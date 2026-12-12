
> ⚠️ **DISCLAIMER :** ce projet a été testé et déployé dans un lab domestique réel, mais il peut encore contenir des bugs ou nécessiter des ajustements selon votre environnement.

<img width="1024" height="1536" alt="image" src="https://github.com/user-attachments/assets/17ede7a4-e488-4688-b7e5-bf7795e5d151" />


# GreyWizard-Filter : la stack de filtrage et reverse proxy adaptable à tout lab ou réseau local

---

## Il était une fois... (prologue façon Seigneur des Anneaux)

Dans les terres numériques du LAN, là où les publicités et les trackers rôdent dans l’ombre, un magicien se dressa pour protéger les royaumes des utilisateurs. Son nom : **GreyWizard-Filter**.

Guidé par la sagesse de Gandalf, la force d'Aragorn et la lumière d'Eärendil, ce projet réunit trois artefacts légendaires :

- **AdGuard Home** (le Gardien du DNS) : repousse les armées de publicités et de malwares, filtrant les requêtes indésirables comme un bouclier elfique.
- **Squid** (le Proxy Caméléon) : dissimule les traces des voyageurs du réseau, met en cache les savoirs, et détourne les regards indiscrets.
- **Traefik** (le Passeur de Portails) : ouvre les portes sécurisées du royaume, distribue les certificats magiques et veille sur les accès aux tours de contrôle.

Ensemble, ils forment la **Communauté du Filtre**, protégeant votre lab des forces obscures du web. Mais n’ayez crainte, jeune hobbit : l’installation est plus simple que de traverser la Moria, et la configuration s’adapte à tous les royaumes, du plus modeste des villages au plus vaste des citadelles.

---

| Service      | Rôle              | Fonction |
|--------------|-------------------|----------|
| AdGuard Home | DNS               | Résolution locale + blocage des publicités et trackers |
| Squid        | Proxy HTTP/HTTPS  | Cache + anonymisation, résolution via AdGuard Home |
| Traefik      | Reverse proxy     | Routage HTTPS, dashboard, middlewares *(en test)* |

---

> **ℹ️ Statut :** le projet a été testé et mis en place dans le lab personnel du mainteneur. AdGuard Home, Squid et Traefik ont été validés ensemble dans cet environnement, mais des adaptations peuvent rester nécessaires selon votre réseau, votre DNS et votre distribution Linux.

> **ℹ️ Domaine et certificats TLS :** si vous voulez des certificats Let's Encrypt via DNS-01, vous devez disposer d'un nom de domaine public que vous contrôlez réellement, en pratique un domaine enregistré chez un registrar et géré par un fournisseur DNS compatible comme Cloudflare. Un domaine purement interne (par exemple `home.arpa`) ou un sous-domaine non délégué publiquement ne permet pas d'obtenir ces certificats. Dans ce cas, utilisez un certificat auto-signé ou `mkcert` (voir [TLS en lab privé](#tls-en-lab-privé)).

## Fonctionnement global des outils

- **AdGuard Home** : fournit la résolution DNS pour tout le réseau et bloque la publicité et les trackers.
    - Interface web sur `http://SERVER_IP:ADGUARD_PORT` ou https://adguard.${DOMAIN}
    - Les entrées DNS locales (machines du lab) s'ajoutent dans **Filtres → Réécritures DNS** (voir [Entrées DNS locales](#entrées-dns-locales)).
    - Le serveur DNS amont se règle dans **Paramètres → Paramètres DNS** (voir [Quad9 via un VPS](#serveur-dns-amont--quad9-via-un-vps-optionnel)).
- **Squid** : proxy HTTP/HTTPS pour les clients du réseau qui le configurent. Il met en cache, anonymise les en-têtes et résout les noms via AdGuard Home.
- **Traefik** : reverse proxy qui gère le routage HTTPS, la terminaison TLS (Let's Encrypt, certificat auto-signé ou mkcert), l’accès sécurisé aux interfaces web (dashboard Traefik, AdGuard Home) et les middlewares (authentification, en-têtes de sécurité, etc.).

**Flux typique :**
- Un client utilise AdGuard Home comme DNS (`SERVER_IP` du `.env`) et, s’il le souhaite, Squid comme proxy HTTP (`SERVER_IP:SQUID_PORT`).
- Les requêtes DNS passent par AdGuard Home, qui filtre puis répond depuis son cache ou interroge son serveur amont.
- Les requêtes web passent par Squid, qui peut les filtrer, les cacher et les anonymiser.
- Les accès aux interfaces web passent par Traefik, qui applique HTTPS et l’authentification.

Schéma détaillé : [network/topology.md](network/topology.md).

---

## Serveur DNS amont : Quad9 via un VPS (optionnel)

Depuis le 24 novembre 2026, Quad9 (`9.9.9.9`) ne répond plus aux adresses IP françaises. Pour continuer à l'utiliser comme serveur amont d'AdGuard Home, la stack peut faire sortir ses requêtes DNS par un VPS situé hors de France :

```
Appareils ──► AdGuard Home ══ WireGuard ══► Unbound (VPS) ── DNS-over-TLS ──► Quad9
                   └ ─ ─ si le tunnel tombe ─ ─► DNS4EU (repli)
```

- AdGuard Home continue de filtrer le réseau local ; seules les requêtes non bloquées partent vers le VPS.
- Seul le trafic vers Unbound passe par le tunnel : le reste du trafic de l'hôte sort normalement.
- Aucun réglage ne change sur les clients, le routeur ou le DHCP.
- `./scripts/test-stack.sh` vérifie automatiquement que Quad9 répond quand le tunnel `wg-quad9` existe.

Guide complet : [docs/QUAD9-VIA-VPS.md](docs/QUAD9-VIA-VPS.md). Modèles de configuration : [config/vps/](config/vps/) et [config/wireguard/](config/wireguard/).

Pour forcer aussi un réseau Wi-Fi placé en DMZ derrière OPNsense à passer par AdGuard Home : [docs/WIFI-DMZ-OPNSENSE.md](docs/WIFI-DMZ-OPNSENSE.md).

---

## Exemple d'infrastructure (personnalisable)

| Nom               | IP            | Rôle                        |
|-------------------|---------------|-----------------------------|
| `gw.${DOMAIN}`    | 192.168.10.1  | Passerelle / routeur        |
| `host1.${DOMAIN}` | 192.168.10.10 | Hôte Docker — stack filtre (`SERVER_IP`) |
| `media.${DOMAIN}` | 192.168.10.20 | Hub multimédia              |

Toutes les adresses et noms du dépôt sont des exemples. Le domaine (`DOMAIN`), l'IP de l'hôte (`SERVER_IP`) et le réseau (`LAN_CIDR`) sont définis dans le fichier `.env`, généré par `scripts/generate-env.sh`.

---

## Démarrage rapide

```bash
# 1. Cloner le dépôt
git clone https://github.com/ghost1337john/GreyWizard-Filter.git
cd GreyWizard-Filter

# 2. Installer les prérequis système (Docker, Compose, dig, htpasswd, jq…)
sudo bash ./scripts/bootstrap-prereqs.sh

# 3. Générer le fichier .env (domaine, IP du serveur, ports)
bash ./scripts/generate-env.sh

# 4. (Traefik) Générer le hash de l'authentification du dashboard
htpasswd -nB admin
#    et coller la ligne complète obtenue dans config/traefik/dynamic/middlewares.yml
#    à la place de "replace_with_user:replace_with_bcrypt_hash".

# 5. Premier lancement de la stack
sudo bash ./install.sh

# 6. Ouvrir http://<SERVER_IP>:3000 et terminer l'assistant AdGuard Home :
#    - interface web d'administration : toutes les interfaces, port 3000
#    - serveur DNS                    : toutes les interfaces, port 53
#    - identifiant et mot de passe administrateur de votre choix

# 7. Relancer l'installation : l'interface AdGuard passe sur ADGUARD_PORT
sudo bash ./install.sh

# 8. Vérifier
./scripts/test-stack.sh
```

> ⚠️ Lancez toujours `install.sh` avant tout `docker compose up` : il génère `config/squid/squid.conf`, crée les dossiers nécessaires et libère le port 53 si `systemd-resolved` l'occupe (seul son « stub listener » est désactivé, le DNS de l'hôte continue de fonctionner).

> ℹ️ Si les scripts ne sont pas exécutables : `chmod +x install.sh uninstall.sh scripts/*.sh`.

Le script de prérequis gère Ubuntu/Debian, Fedora/RHEL-like et Arch Linux. Si votre utilisateur est ajouté au groupe `docker`, reconnectez-vous pour que le groupe soit appliqué.

---

## Accès Traefik (dashboard, certificats, sécurité)

- **Dashboard Traefik** : https://traefik.${DOMAIN}/dashboard/
- **Authentification** : basic auth (hash à générer avec `htpasswd -nB admin`, voir étape 4)
- **Certificat TLS** : Let's Encrypt (domaine public + Cloudflare) ou certificat local

Pour Let's Encrypt, il vous faut :
- un domaine public enregistré et contrôlé par vous ;
- la possibilité de créer des enregistrements DNS sur cette zone ;
- un token API Cloudflare limité à cette zone (`CF_DNS_API_TOKEN` dans `.env`) ;
- une adresse email de contact dans `config/traefik/traefik.yml` (`certificatesResolvers.letsencrypt.acme.email`).

Ne commitez jamais un hash réel, un mot de passe, un token Cloudflare ou une adresse email personnelle dans le dépôt.

Documentation : [Traefik v3](https://doc.traefik.io/traefik/).

---

## TLS en lab privé

Avec un domaine interne non public (par exemple `home.arpa`), Let's Encrypt ne peut pas émettre de certificat. Traefik doit alors utiliser un certificat **auto-signé** ou généré avec **mkcert** :

1. Dans `.env`, définissez `DOMAIN` avec votre domaine interne.
2. Dans `docker-compose.yml`, supprimez les deux lignes `traefik.http.routers.*.tls.certresolver=letsencrypt`.
3. Générez un certificat dans `traefik_certs/` (monté sur `/certs` dans le conteneur) :
     - `./scripts/generate-traefik-cert.sh` (crée `local.crt` et `local.key` pour `traefik.${DOMAIN}` et `adguard.${DOMAIN}`) ;
     - ou `mkcert` (voir ci-dessous).
4. Décommentez le bloc de `config/traefik/dynamic/tls.yml` (adaptez les noms de fichiers avec mkcert).
5. Redémarrez Traefik : `docker compose up -d --force-recreate traefik`.

Pour un certificat de confiance locale (sans avertissement navigateur) :

```bash
# Installer mkcert : https://github.com/FiloSottile/mkcert#installation
mkcert -install
cd traefik_certs
mkcert -cert-file local.crt -key-file local.key "*.<votre-domaine-interne>" <votre-domaine-interne>
```

---

## Entrées DNS locales

L'injection automatique des machines du lab dans AdGuard Home est désactivée (voir FAQ). Ajoutez-les dans l'interface : **Filtres → Réécritures DNS**, ou dans la section `filtering.rewrites` de `config/adguardhome/conf/AdGuardHome.yaml` :

```yaml
filtering:
  rewrites:
    - domain: host1.home.arpa
      answer: 192.168.10.10
    - domain: gw.home.arpa
      answer: 192.168.10.1
```

Un extrait de configuration plus complet (serveurs amont, repli, rewrites) est fourni dans [config/adguardhome/conf/AdGuardHome.yaml.example](config/adguardhome/conf/AdGuardHome.yaml.example).

---

## Services accessibles

| Accès                                  | Service                 | Authentification |
|----------------------------------------|-------------------------|------------------|
| `http://<SERVER_IP>:<ADGUARD_PORT>`    | Interface AdGuard Home  | Login AdGuard    |
| https://adguard.${DOMAIN}              | Interface AdGuard Home (via Traefik) | Login AdGuard |
| https://traefik.${DOMAIN}/dashboard/   | Tableau de bord Traefik | Oui (basic auth) |
| `<SERVER_IP>:53`                       | DNS AdGuard Home        | Non              |
| `<SERVER_IP>:<SQUID_PORT>`             | Proxy Squid             | Non (LAN_CIDR uniquement) |
| `http://<SERVER_IP>:8080/metrics`      | Métriques Prometheus Traefik | Non (LAN uniquement) |

---

## Structure du projet

```
GreyWizard-Filter/
├── .env.example             ← Modèle de variables (préférez scripts/generate-env.sh)
├── docker-compose.yml       ← Stack complète
├── install.sh               ← Installation (2 passages : avant et après l'assistant AdGuard)
├── uninstall.sh             ← Désinstallation (--purge pour les volumes)
├── config/
│   ├── adguardhome/
│   │   ├── conf/            ← AdGuardHome.yaml (créé par AdGuard) + extrait .example
│   │   └── work/            ← Données d'AdGuard Home
│   ├── squid/
│   │   └── squid.conf.example ← Modèle ; install.sh génère squid.conf
│   ├── traefik/
│   │   ├── traefik.yml      ← Config statique Traefik
│   │   └── dynamic/
│   │       ├── middlewares.yml  ← Auth, en-têtes, rate-limit, options TLS
│   │       ├── routers.yml      ← Routes vers des services hors Docker (media, gw)
│   │       └── tls.yml          ← Certificat local (domaine interne)
│   ├── vps/                 ← Modèles côté VPS (Unbound, peer WireGuard)
│   ├── wireguard/           ← Modèle du tunnel wg-quad9 de l'hôte
│   └── ufw/                 ← Modèle de chaîne DOCKER-USER (DMZ)
├── docs/
│   ├── GUIDES-CONF.md       ← Guides de configuration des services
│   ├── QUAD9-VIA-VPS.md     ← Quad9 en amont via un VPS hors de France
│   └── WIFI-DMZ-OPNSENSE.md ← Forcer le DNS d'un Wi-Fi en DMZ vers AdGuard
├── network/
│   └── topology.md          ← Schéma réseau et flux de trafic
├── traefik_certs/           ← Certificats locaux et acme.json (non versionnés)
└── scripts/
    ├── bootstrap-prereqs.sh ← Installation des prérequis système
    ├── generate-env.sh      ← Génération interactive du .env
    ├── generate-traefik-cert.sh ← Certificat auto-signé pour Traefik
    ├── deploy.sh            ← Redéploiement avec vérifications
    ├── test-stack.sh        ← Tests (YAML, conteneurs, DNS, Quad9)
    ├── update.sh            ← Mise à jour des images Docker
    └── install-ssh-server.sh ← Installation et sécurisation d'OpenSSH (voir son README)
```

---

## Scripts d'administration

| Script | Rôle | Usage |
|---|---|---|
| `scripts/bootstrap-prereqs.sh` | Installe Docker, Compose et les outils (curl, htpasswd, dig, jq) ; ajoute l'utilisateur au groupe docker | `sudo ./scripts/bootstrap-prereqs.sh` |
| `scripts/generate-env.sh` | Crée le `.env` (l'ancien est sauvegardé en `.env.bak`) | `./scripts/generate-env.sh` |
| `install.sh` | Installe et démarre la stack, applique le port AdGuard | `sudo ./install.sh` |
| `scripts/deploy.sh` | Valide la config, redéploie, teste Traefik et le DNS ; `--check` pour un dry-run | `./scripts/deploy.sh [--check]` |
| `scripts/test-stack.sh` | Vérifie YAML, santé des conteneurs, DNS et, si `wg-quad9` existe, Quad9 | `./scripts/test-stack.sh` |
| `scripts/update.sh` | Télécharge les nouvelles images, redémarre, nettoie | `./scripts/update.sh` |
| `uninstall.sh` | Supprime les conteneurs (`--purge` : aussi les volumes) | `sudo ./uninstall.sh [--purge]` |

---

## Configuration DNS des clients

### Option A — DHCP de la passerelle (recommandé)

Configurez le DHCP de votre passerelle (ex : `192.168.10.1`) pour distribuer `SERVER_IP` (ex : `192.168.10.10`) comme seul serveur DNS.

### Option B — DNS manuel par machine

Linux (`/etc/resolv.conf` ou paramètres réseau) :

```
nameserver 192.168.10.10
```

Évitez d'ajouter un DNS secondaire public : les clients l'utiliseraient parfois et contourneraient le filtrage.

---

## 🔥 Important : redirection DNS via le firewall/routeur

Pour garantir que tout le trafic DNS du réseau soit filtré par AdGuard Home, configurez votre firewall/routeur pour :

- rediriger toutes les requêtes DNS sortantes (port 53, TCP/UDP) vers `SERVER_IP` ;
- bloquer le DNS-over-TLS externe (port 853) depuis le LAN (optionnel mais conseillé).

**Exemple de règles iptables sur le routeur (à adapter : interface LAN `eth1`, IP du serveur) :**

```bash
# Redirige le DNS du LAN vers AdGuard Home, sauf celui qui vient déjà d'AdGuard
iptables -t nat -A PREROUTING -i eth1 ! -s 192.168.10.10 -p udp --dport 53 -j DNAT --to-destination 192.168.10.10:53
iptables -t nat -A PREROUTING -i eth1 ! -s 192.168.10.10 -p tcp --dport 53 -j DNAT --to-destination 192.168.10.10:53
```

Avec OPNsense, un exemple complet (alias, règles, redirection NAT) est détaillé dans [docs/WIFI-DMZ-OPNSENSE.md](docs/WIFI-DMZ-OPNSENSE.md).

---

## Proxy Squid – configuration des clients

| OS / Navigateur | Paramètre |
|-----------------|-----------|
| Linux (env)     | `export http_proxy=http://192.168.10.10:3128` |
| Firefox         | Paramètres → Réseau → Proxy manuel : 192.168.10.10:3128 |
| Windows         | Paramètres → Réseau → Proxy : 192.168.10.10:3128 |
| APT (Debian)    | `/etc/apt/apt.conf.d/99proxy` : `Acquire::http::Proxy "http://192.168.10.10:3128";` |

---

## Maintenance

```bash
./scripts/update.sh              # Mettre à jour les images
./scripts/deploy.sh              # Redéployer avec vérifications
./scripts/deploy.sh --check      # Vérifier sans déployer
./scripts/test-stack.sh          # Tester la stack
docker compose logs -f           # Voir les logs
docker compose restart adguardhome
sudo ./uninstall.sh              # Désinstaller (données conservées)
sudo ./uninstall.sh --purge      # Désinstaller et supprimer les volumes
```

---

## Support

Si vous avez besoin d'aide pour adapter ou déployer la stack :

- ouvrez une issue sur le dépôt GitHub ;
- consultez la [FAQ](FAQ.md) et les [guides de configuration](docs/GUIDES-CONF.md).

---

## Références

- [AdGuard Home documentation](https://github.com/AdguardTeam/AdGuardHome/wiki)
- [Squid configuration reference](https://www.squid-cache.org/Doc/config/)
- [Traefik v3 documentation](https://doc.traefik.io/traefik/)
- [mkcert](https://github.com/FiloSottile/mkcert)
- [WireGuard quick start](https://www.wireguard.com/quickstart/)
- [Unbound documentation](https://unbound.docs.nlnetlabs.nl/)
- [Quad9](https://quad9.net/)

## Sources officielles des conteneurs

- **AdGuard Home** — image [`adguard/adguardhome`](https://hub.docker.com/r/adguard/adguardhome), [wiki](https://github.com/AdguardTeam/AdGuardHome/wiki)
- **Squid** — image [`ubuntu/squid`](https://hub.docker.com/r/ubuntu/squid), [référence](https://www.squid-cache.org/Doc/config/)
- **Traefik** — image [`traefik`](https://hub.docker.com/_/traefik), [documentation v3](https://doc.traefik.io/traefik/)
