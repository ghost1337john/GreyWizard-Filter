# FAQ – Stack DNS/Proxy/Reverse Proxy

## Questions fréquentes

### 1. Je n’ai pas d’accès à l’interface web AdGuard Home
- Vérifiez que le conteneur AdGuard Home est bien démarré (`docker compose ps`).
- Vérifiez que le firewall local ou distant n’empêche pas l’accès au port publié pour votre interface web.
- Vérifiez que le reverse proxy Traefik est bien démarré.
- Essayez d’accéder à l’interface directement : `http://SERVER_IP:3000` avant l’assistant, puis `http://SERVER_IP:ADGUARD_PORT` après la relance de `install.sh`.

### 1 bis. Les clients ne passent pas par AdGuard Home
- Assurez-vous que le DNS des clients pointe bien vers l’IP du serveur (variable `SERVER_IP` du `.env`).
- Vérifiez la redirection DNS sur le firewall/routeur (voir README, section redirection DNS).
- Vérifiez que le service AdGuard Home est bien en état healthy.

### 2. Pourquoi Traefik ou les certificats TLS ne fonctionnent-ils pas comme prévu ?
- Sans Let's Encrypt (domaine interne, ou token Cloudflare non renseigné), Traefik présente un certificat auto-signé. Utilisez `scripts/generate-traefik-cert.sh` ou mkcert et activez `config/traefik/dynamic/tls.yml`.
- Pour un certificat local de confiance, utilisez mkcert (voir README).
- Le domaine utilisé pour les URL (ex : `traefik.${DOMAIN}`) est défini dans le `.env`.
- Si vous activez l'auth basic Traefik, elle s'ajoute à l'authentification propre de l'application derrière Traefik. AdGuard Home demande donc son propre mot de passe après le passage dans Traefik.

### 3. Le proxy Squid ne fonctionne pas
- Vérifiez que le port 3128 est ouvert et accessible sur le serveur.
- Vérifiez que `config/squid/squid.conf` existe (il est généré par `install.sh` depuis `squid.conf.example`) et que `LAN_CIDR` dans `.env` correspond bien à votre réseau.
- Vérifiez la syntaxe : `docker compose exec squid squid -k parse`.
- Consultez les logs du conteneur Squid (`docker compose logs squid`).

### 4. Faut-il acheter un nom de domaine pour cette infrastructure ?
- Pas pour faire fonctionner la stack en local.
- Oui si vous voulez des certificats Let's Encrypt valides via Traefik en DNS-01 ou une exposition avec un vrai nom public.
- Non si vous restez sur un domaine interne de type `home.arpa`, mais dans ce cas il faut utiliser un certificat auto-signé ou `mkcert` au lieu de Let's Encrypt.
- Dans ce cas, il faut aussi retirer `tls.certresolver=letsencrypt` des routeurs Traefik concernés et déclarer un certificat local dans `config/traefik/dynamic/tls.yml`.

### 5. Les scripts ne sont pas exécutables
- Rendez-les exécutables : `chmod +x install.sh uninstall.sh scripts/*.sh`.
- Si bash affiche `$'': command not found`, les fichiers ont des fins de ligne Windows : clonez le dépôt directement sur le serveur Linux (le `.gitattributes` force les fins de ligne LF).

### 6. Je veux changer le port de l’interface AdGuard Home
- Modifiez `ADGUARD_PORT` dans `.env` (évitez 53, 80, 443, 3000, 3128 et 8080, déjà utilisés par la stack).
- Relancez `sudo ./install.sh` : il met à jour `AdGuardHome.yaml`, recrée le conteneur avec le nouveau port et redémarre AdGuard Home.

### 7. Pourquoi mes entrées DNS locales (rewrites) ne sont-elles plus injectées automatiquement dans AdGuard Home ?
- Suite à un bug, l'injection automatique des entrées DNS locales (bloc rewrites) dans la configuration AdGuard Home a été désactivée temporairement.
- Ajoutez vos entrées dans l’interface (**Filtres → Réécritures DNS**) ou dans la section `filtering.rewrites` du fichier `AdGuardHome.yaml`.
- Consultez le README (section « Entrées DNS locales ») pour un exemple de syntaxe.

### 8. Pourquoi dois-je passer par l’assistant web AdGuard Home lors de l’installation ?
- Par sécurité, le compte administrateur est choisi par l’utilisateur lors du premier lancement, dans l’assistant web (`http://SERVER_IP:3000`).
- Dans l’assistant, gardez le port 3000 pour l’interface et le port 53 pour le DNS.
- Le script d’installation applique ensuite le port `ADGUARD_PORT` du `.env`, sans toucher au mot de passe.
- Il suffit de relancer `sudo ./install.sh` après avoir terminé l’assistant web.

### 9. Quad9 ne répond plus depuis la France, que faire ?
- Depuis le 24 novembre 2026, Quad9 ne répond plus aux adresses IP françaises.
- Solution proposée : faire sortir les requêtes d'AdGuard Home par un VPS hors de France, via WireGuard et Unbound. Voir [docs/QUAD9-VIA-VPS.md](docs/QUAD9-VIA-VPS.md).
- Pour vérifier : `nslookup -type=TXT on.quad9.net` depuis un PC du réseau doit répondre `yes.quad9.net`.

### 10. AdGuard Home affiche DNS4EU comme serveur amont dans son journal
- Le tunnel WireGuard vers le VPS est tombé et AdGuard est passé sur le serveur de repli.
- Vérifiez sur l'hôte : `sudo systemctl status wg-quick@wg-quad9` puis `sudo wg show wg-quad9` (un `latest handshake` récent est attendu).

### 11. Un appareil contourne AdGuard Home
- Les navigateurs avec le DNS sécurisé activé, Android avec un « DNS privé » et les appareils au DNS codé en dur ne passent pas par AdGuard.
- Désactivez ces réglages, ou forcez le DNS au niveau du pare-feu : voir [docs/WIFI-DMZ-OPNSENSE.md](docs/WIFI-DMZ-OPNSENSE.md) et la section « Redirection DNS via le firewall/routeur » du README.

---

# Dépannage & Debug

## Vérifications de base
- `docker compose ps` : état des conteneurs
- `docker compose logs <service>` : logs détaillés
- `docker compose restart <service>` : redémarrer un service
- `docker compose down && docker compose up -d` : redémarrage complet

## Problèmes courants
- **Port 53 déjà utilisé** : `install.sh` désactive automatiquement le « stub listener » de systemd-resolved (fichier `/etc/systemd/resolved.conf.d/greywizard.conf`). Si un autre service occupe le port : `sudo ss -tulpn | grep ':53 '`
- **Erreur de permissions sur les volumes** : Vérifiez les droits sur les dossiers config/ et volumes Docker
- **Erreur de variable d’environnement** : vérifiez le contenu de `.env` et relancez `scripts/generate-env.sh` si besoin (l’ancien fichier est sauvegardé en `.env.bak`)
- **Problème de résolution DNS** : Testez avec `dig @127.0.0.1 -p 53 google.com` depuis le serveur

## Outils utiles
- `./scripts/test-stack.sh` : tests automatiques (YAML, conteneurs, DNS, Quad9)
- `curl`, `dig`, `htpasswd`, `jq`, `yamllint`
- `docker compose logs`, `docker compose exec`, `docker compose ps`

---

Pour toute question ou bug non résolu, ouvrez une issue sur le dépôt GitHub.
