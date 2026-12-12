# Résolution DNS via Quad9 à travers un VPS

Ce guide fait sortir les requêtes DNS d'AdGuard Home par un VPS situé hors de France, pour continuer à utiliser Quad9 depuis une connexion française.

> Toutes les adresses, noms d'hôtes et clés de ce guide sont des **exemples**. Remplacez-les par vos propres valeurs.

## Contexte

Depuis le 24 novembre 2026, Quad9 (`9.9.9.9`) ne répond plus aux adresses IP françaises. La fondation suisse a préféré quitter la France plutôt que d'appliquer des blocages DNS ordonnés par le tribunal judiciaire de Paris.

Quad9 repère les utilisateurs français par la géolocalisation de leur IP. La solution consiste donc à faire partir les requêtes depuis l'IP d'un VPS situé hors de France (par exemple en Suisse). Pour vérifier le pays de sortie du VPS : `curl -s ipinfo.io/country`.

Le principe :

- AdGuard Home continue de filtrer le réseau local.
- Il transmet les requêtes qu'il ne bloque pas au VPS, via un tunnel WireGuard chiffré.
- Sur le VPS, Unbound les transmet à Quad9 en DNS-over-TLS (port 853).
- Quad9 voit l'IP du VPS et répond normalement, avec son blocage des domaines malveillants.

Aucun réglage ne change sur les appareils, le routeur ou le DHCP : ils utilisent toujours AdGuard Home (`SERVER_IP` du `.env`) comme DNS.

## Architecture

```
 Réseau local (France)                    VPS (hors de France)
┌───────────────────────────────────┐    ┌───────────────────────┐    ┌──────────┐
│ Appareils ──► AdGuard Home (host1) │═══►│ Unbound               │───►│ Quad9    │
│ DNS = SERVER_IP  filtre, transmet  │ WG │ écoute 10.200.0.1:53  │DoT │ 9.9.9.9  │
└───────────────────┬───────────────┘    └───────────────────────┘853 └──────────┘
                    │
                    └ ─ ─ seulement si le tunnel tombe ─ ─ ─►  DNS4EU (serveur de repli)
```

Une requête non bloquée par AdGuard traverse le tunnel WireGuard jusqu'au VPS, puis part chiffrée vers Quad9. Si le tunnel tombe, AdGuard bascule seul sur le serveur de repli.

| Machine | Rôle | Adresses d'exemple |
|---|---|---|
| `host1` (hôte de la stack) | AdGuard Home (Docker), client WireGuard `wg-quad9` | `192.168.10.10` (LAN), `10.200.0.2` (tunnel) |
| VPS | Serveur WireGuard `wg0`, Unbound | `203.0.113.10` (public), `10.200.0.1` (tunnel) |

Le VPS peut déjà servir à d'autres tunnels (par exemple pour exposer un serveur multimédia). Une même interface WireGuard accepte plusieurs peers : il suffit d'ajouter `host1` comme peer supplémentaire, avec sa propre IP dans le tunnel.

Les modèles de configuration se trouvent dans :

| Fichier du dépôt | Destination |
|---|---|
| [config/vps/unbound/quad9.conf.example](../config/vps/unbound/quad9.conf.example) | VPS : `/etc/unbound/unbound.conf.d/quad9.conf` |
| [config/vps/wireguard/wg0-peer.conf.example](../config/vps/wireguard/wg0-peer.conf.example) | VPS : bloc à ajouter à `/etc/wireguard/wg0.conf` |
| [config/wireguard/wg-quad9.conf.example](../config/wireguard/wg-quad9.conf.example) | `host1` : `/etc/wireguard/wg-quad9.conf` |

## Étape 1 : Unbound sur le VPS

Unbound est le relais DNS installé sur le VPS. Il reçoit les requêtes arrivées par le tunnel et les transmet à Quad9, chiffrées. Il n'écoute que sur l'IP du tunnel (`10.200.0.1`) : il est invisible depuis Internet.

Ce guide suppose que le VPS a déjà une interface WireGuard `wg0` avec l'adresse `10.200.0.1/24`. Sinon, créez-la d'abord (voir la [documentation WireGuard](https://www.wireguard.com/quickstart/)).

Avant d'installer, vérifier que le port 53 est libre :

```bash
sudo ss -tulpn | grep ':53 '
```

Seul `systemd-resolved` doit apparaître, sur `127.0.0.53` et `127.0.0.54`. Il ne gêne pas : Unbound se place sur une autre adresse.

Installation et configuration :

```bash
sudo apt update && sudo apt install -y unbound dnsutils

sudo tee /etc/unbound/unbound.conf.d/quad9.conf > /dev/null <<'EOF'
server:
  interface: 10.200.0.1
  ip-freebind: yes
  access-control: 0.0.0.0/0 refuse
  access-control: 10.200.0.0/24 allow
  tls-cert-bundle: /etc/ssl/certs/ca-certificates.crt
  hide-identity: yes
  hide-version: yes
  prefetch: yes

forward-zone:
  name: "."
  forward-tls-upstream: yes
  forward-addr: 9.9.9.9@853#dns.quad9.net
  forward-addr: 149.112.112.112@853#dns.quad9.net
EOF

sudo unbound-checkconf
sudo systemctl enable unbound
sudo systemctl restart unbound
sudo ufw allow in on wg0 to any port 53 proto udp
sudo ufw allow in on wg0 to any port 53 proto tcp
```

Ce que fait chaque ligne de la configuration :

| Directive | Rôle |
|---|---|
| `interface: 10.200.0.1` | Écoute uniquement sur l'IP du VPS dans le tunnel, jamais sur l'IP publique |
| `ip-freebind: yes` | Permet à Unbound de démarrer même si le tunnel n'est pas encore monté au boot |
| `access-control` | Refuse tout le monde, sauf les machines du tunnel (`10.200.0.0/24`) |
| `tls-cert-bundle` | Certificats utilisés pour vérifier l'identité de Quad9 |
| `hide-identity`, `hide-version` | Ne révèle ni le nom ni la version du serveur |
| `prefetch: yes` | Rafraîchit les entrées populaires du cache avant qu'elles expirent |
| `forward-zone "."` | Envoie toutes les requêtes à Quad9 au lieu de les résoudre soi-même |
| `forward-tls-upstream: yes` | Chiffre les échanges avec Quad9 en DNS-over-TLS (port 853) |
| `@853#dns.quad9.net` | Port DoT et nom attendu dans le certificat de Quad9 |

> ⚠️ Les règles UFW n'ouvrent le port 53 que sur l'interface `wg0`. N'ouvrez jamais ce port sur l'interface publique : un résolveur ouvert se fait vite exploiter pour des attaques par amplification.

Tests :

```bash
sudo ss -tulpn | grep ':53 '              # unbound sur 10.200.0.1:53
dig @10.200.0.1 on.quad9.net TXT +short   # "yes.quad9.net"
dig debian.org +short                     # le DNS du VPS lui-même fonctionne
```

Si le dernier test échoue, l'installation a modifié le DNS du VPS. Le service en cause se désactive avec `sudo systemctl disable --now unbound-resolvconf`.

## Étape 2 : WireGuard sur l'hôte AdGuard

`host1` devient un client WireGuard du VPS, avec l'IP `10.200.0.2` dans le tunnel. L'interface s'appelle `wg-quad9`, un nom qui dit à quoi elle sert et qui ne peut pas entrer en conflit avec une autre configuration.

Vérifier d'abord qu'aucune configuration WireGuard n'existe déjà :

```bash
sudo ls -l /etc/wireguard/
ip -br link show type wireguard
```

Installation, création des clés et de la configuration :

```bash
VPS_IP="203.0.113.10"   # IP publique de votre VPS
VPS_PUB="<clé publique du VPS>"

sudo apt update && sudo apt install -y wireguard bind9-dnsutils

sudo sh -c 'umask 077; wg genkey > /etc/wireguard/host1.key'
sudo sh -c 'wg pubkey < /etc/wireguard/host1.key > /etc/wireguard/host1.pub'

sudo tee /etc/wireguard/wg-quad9.conf > /dev/null <<EOF
[Interface]
PrivateKey = $(sudo cat /etc/wireguard/host1.key)
Address = 10.200.0.2/32

[Peer]
PublicKey = ${VPS_PUB}
Endpoint = ${VPS_IP}:51820
AllowedIPs = 10.200.0.1/32
PersistentKeepalive = 25
EOF
sudo chmod 600 /etc/wireguard/wg-quad9.conf

sudo grep Endpoint /etc/wireguard/wg-quad9.conf
sudo cat /etc/wireguard/host1.pub
```

La clé publique du VPS s'obtient sur le VPS avec `sudo wg show wg0 public-key`.

Les choix importants :

- `AllowedIPs = 10.200.0.1/32` : seul le trafic vers Unbound passe par le tunnel. Le reste du trafic de l'hôte (Docker, Squid, supervision…) sort normalement.
- Pas de ligne `DNS =` : WireGuard ne doit pas modifier le DNS système de l'hôte.
- `PersistentKeepalive = 25` : garde le tunnel ouvert à travers le NAT de la box.
- La clé privée ne quitte jamais l'hôte. Seule la clé publique (`host1.pub`) se partage.

> Astuce : quand on colle un bloc de plusieurs lignes, la dernière commande reste souvent en attente. Appuyez sur Entrée après chaque collage.

## Étape 3 : ajout du peer sur le VPS

`host1` s'ajoute comme peer sur l'interface `wg0` du VPS. Si `wg0` sert déjà à d'autres tunnels, ils ne sont pas coupés.

```bash
HOST1_PUB="<contenu de /etc/wireguard/host1.pub>"

sudo cp /etc/wireguard/wg0.conf /etc/wireguard/wg0.conf.bak

sudo tee -a /etc/wireguard/wg0.conf > /dev/null <<EOF

[Peer]
# host1 – AdGuard Home (GreyWizard-Filter)
PublicKey = ${HOST1_PUB}
AllowedIPs = 10.200.0.2/32
EOF

sudo bash -c 'wg syncconf wg0 <(wg-quick strip wg0)'
sudo wg show
```

Pourquoi c'est sans risque pour les autres peers :

- `tee -a` ajoute le bloc à la fin du fichier, sans toucher aux peers existants.
- `wg syncconf` recharge la configuration à chaud, sans redémarrer l'interface : les autres tunnels ne coupent pas.
- Chaque peer a son propre `/32` dans `AllowedIPs`. Deux peers ne doivent jamais partager la même IP.

Après la commande, `sudo wg show` liste le nouveau peer (`10.200.0.2`) à côté des éventuels peers existants.

Le port UDP `51820` doit être ouvert dans UFW et dans le pare-feu de l'hébergeur du VPS.

## Étape 4 : démarrage et tests du tunnel

Sur `host1`, le tunnel démarre et s'active au boot :

```bash
sudo systemctl enable --now wg-quick@wg-quad9
sudo wg show wg-quad9
ping -c3 10.200.0.1
dig @10.200.0.1 on.quad9.net TXT +short
```

| Test | Résultat attendu | Ce qu'il prouve |
|---|---|---|
| `wg show wg-quad9` | `latest handshake` de quelques secondes | Les clés et l'endpoint sont bons |
| `ping 10.200.0.1` | Des réponses | Le tunnel transporte du trafic |
| `dig @10.200.0.1 on.quad9.net TXT` | `"yes.quad9.net"` | Unbound répond et passe par Quad9 |

## Étape 5 : configuration d'AdGuard Home

Seul le serveur amont d'AdGuard change : il envoie désormais ses requêtes à Unbound sur le VPS. Les listes de blocage, les règles et les clients restent tels quels.

Dans l'interface d'AdGuard Home, menu **Paramètres → Paramètres DNS** :

| Champ | Valeur | Rôle |
|---|---|---|
| Serveurs DNS upstream | `10.200.0.1` (seule ligne) | Unbound sur le VPS, via le tunnel |
| Mode | Équilibrage de charge | Sans effet avec un seul serveur |
| Serveurs DNS de repli | `tls://protective.joindns4.eu` | DNS4EU, utilisé seulement si le tunnel tombe |
| Serveurs DNS d'amorçage | `185.228.168.9`, `185.228.169.9` | Trouvent l'adresse du serveur de repli |
| Serveurs DNS privés inverses | vide | Facultatif (voir plus bas) |

Cliquez sur **Tester les serveurs amont**, puis sur **Appliquer**.

AdGuard Home tourne dans Docker. Le conteneur sort par les routes de l'hôte, donc par `wg-quad9` : aucun réglage Docker n'est nécessaire.

Facultatif : en mettant l'IP de votre routeur dans « Serveurs DNS privés inverses » et en cochant la case, le journal d'AdGuard affiche le nom des appareils au lieu de leur IP. Le message `Serveur : UnKnown` de `nslookup` sous Windows disparaît aussi.

## Vérifications

| Méthode | Où | Résultat attendu |
|---|---|---|
| `nslookup -type=TXT on.quad9.net` | PC du réseau | `yes.quad9.net` |
| Page https://on.quad9.net | Navigateur, DNS sécurisé désactivé | Confirme l'utilisation de Quad9 |
| Extended test sur dnsleaktest.com | Navigateur | Serveurs Quad9 (souvent WoodyNet ou Packet Clearing House), ni votre FAI ni DNS4EU |
| Journal des requêtes AdGuard | Interface AdGuard | Serveur amont `10.200.0.1` |
| `sudo tcpdump -ni wg-quad9 port 53` | `host1` | Requêtes qui partent dans le tunnel |
| `sudo tcpdump -ni any 'port 853 and (host 9.9.9.9 or host 149.112.112.112)'` | VPS | Échanges chiffrés avec Quad9 |

Si le journal d'AdGuard affiche `protective.joindns4.eu` comme serveur amont, le tunnel est tombé et AdGuard est passé sur le serveur de repli.

Ce qui passe par Quad9, et ce qui n'y passe pas :

- **Passent par Quad9** : les requêtes qu'AdGuard ne bloque pas et qui ne sont pas en cache.
- **Ne partent pas** : les domaines bloqués par AdGuard et les réponses déjà en cache (AdGuard ou Unbound).
- **Contournent AdGuard** : les navigateurs avec le DNS sécurisé activé, Android avec un « DNS privé », les appareils avec un DNS fixé à la main. Voir [WIFI-DMZ-OPNSENSE.md](WIFI-DMZ-OPNSENSE.md) pour forcer leur passage par AdGuard.

Côté confidentialité, votre FAI ne voit qu'un flux WireGuard chiffré vers le VPS, et Quad9 voit l'IP du VPS, pas celle de la maison. L'hébergeur du VPS pourrait en revanche techniquement voir passer les requêtes.

## Rotation de la clé privée du VPS

À faire si la clé privée du VPS a été exposée (affichée, copiée dans un ticket, commitée…). La coupure des tunnels dure environ une minute ; pendant ce temps, le DNS de la maison continue de fonctionner car AdGuard bascule sur le serveur de repli.

1. Sur le VPS, générer la nouvelle clé (rien n'est coupé) :

   ```bash
   sudo sh -c 'umask 077; wg genkey > /etc/wireguard/vps.key'
   sudo sh -c 'wg pubkey < /etc/wireguard/vps.key'
   ```

2. Sur le VPS, appliquer la clé (la coupure commence) :

   ```bash
   NEWKEY=$(sudo cat /etc/wireguard/vps.key)
   sudo sed -i "s|^PrivateKey = .*|PrivateKey = ${NEWKEY}|" /etc/wireguard/wg0.conf
   unset NEWKEY
   sudo bash -c 'wg syncconf wg0 <(wg-quick strip wg0)'
   sudo rm -f /etc/wireguard/wg0.conf.bak
   ```

3. Sur chaque peer (dont `host1`), remplacer l'ancienne clé publique du VPS par la nouvelle :

   ```bash
   sudo sed -i 's|ANCIENNE_CLE_PUB|NOUVELLE_CLE_PUB|' /etc/wireguard/wg-quad9.conf
   sudo systemctl restart wg-quick@wg-quad9
   ```

4. Sur le VPS, `sudo wg show` doit afficher un handshake récent pour tous les peers.

Pour afficher l'état sans révéler la clé privée, utilisez `sudo wg show` plutôt que `cat` sur le fichier de configuration.

## Dépannage et maintenance

| Symptôme | Cause probable | Vérification ou correction |
|---|---|---|
| Pas de `latest handshake` | Clés inversées, mauvais endpoint, port fermé | `sudo grep PublicKey /etc/wireguard/*.conf` ; UDP 51820 ouvert dans UFW et le pare-feu de l'hébergeur |
| Le ping passe, `dig` échoue | Unbound arrêté ou règle UFW manquante | Sur le VPS : `sudo ss -tulpn \| grep ':53 '` et `sudo ufw status` |
| `dig` répond `"no"` | La requête ne passe pas par le VPS | Serveur amont d'AdGuard = `10.200.0.1` |
| AdGuard utilise DNS4EU | Tunnel tombé | `sudo systemctl status wg-quick@wg-quad9` sur `host1` |
| Le VPS ne résout plus rien | `unbound-resolvconf` a modifié son DNS | `sudo systemctl disable --now unbound-resolvconf` |
| Une commande collée ne s'exécute pas | Dernière ligne sans retour à la ligne | Appuyer sur Entrée après le collage |

Commandes utiles :

```bash
# VPS
sudo systemctl status unbound --no-pager
sudo journalctl -u unbound -n 50 --no-pager
sudo wg show

# host1
sudo systemctl restart wg-quick@wg-quad9
sudo wg show wg-quad9
dig @10.200.0.1 on.quad9.net TXT +short
```

Fichiers concernés :

| Machine | Fichier | Contenu |
|---|---|---|
| VPS | `/etc/unbound/unbound.conf.d/quad9.conf` | Configuration Unbound |
| VPS | `/etc/wireguard/wg0.conf` | Interface du VPS et ses peers |
| VPS | `/etc/wireguard/vps.key` | Clé privée du VPS |
| `host1` | `/etc/wireguard/wg-quad9.conf` | Tunnel vers le VPS |
| `host1` | `/etc/wireguard/host1.key`, `host1.pub` | Clés de l'hôte |

> Ne commitez jamais une clé privée WireGuard ni une configuration réelle dans le dépôt. Les fichiers `*.key` et `wg*.conf` sont ignorés par le `.gitignore`.
