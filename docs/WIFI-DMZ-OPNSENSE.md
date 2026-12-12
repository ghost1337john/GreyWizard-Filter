# Faire passer un Wi-Fi en DMZ par AdGuard Home (OPNsense)

Ce guide force tout le DNS d'un réseau Wi-Fi placé en DMZ derrière OPNsense à passer par AdGuard Home, y compris les appareils qui ont un DNS codé en dur (par exemple `8.8.8.8`).

> Toutes les adresses, noms d'interfaces et équipements de ce guide sont des **exemples**. Remplacez-les par vos propres valeurs.

Trois couches doivent laisser passer la DMZ : OPNsense, AdGuard Home et la chaîne Docker `DOCKER-USER` de l'hôte de la stack.

## Topologie d'exemple

- Une borne Wi-Fi en mode routeur (par exemple Google Nest Wifi) est branchée sur le port DMZ d'OPNsense : réseau `192.168.20.0/24`, la borne a l'IP `192.168.20.2`.
- La borne crée son propre réseau Wi-Fi et fait du NAT : AdGuard ne voit qu'une seule IP, `192.168.20.2`, pour tous les appareils Wi-Fi.
- AdGuard Home est sur le LAN (`192.168.10.10`, la valeur `SERVER_IP` du `.env`), dans Docker, port 53 publié.

## OPNsense

### Alias (Firewall → Aliases)

| Nom | Type | Contenu |
|---|---|---|
| `AdGuardDNS` | Host(s) | `192.168.10.10` |
| `Port_853` | Port(s) | `853` |
| `Reseaux_prives` | Network(s) | `10.0.0.0/8,172.16.0.0/12,192.168.0.0/16` (sans espace) |

### Règles (Firewall → Rules → DMZ)

L'ordre compte : OPNsense applique la première règle qui correspond.

| # | Action | Protocole | Source | Destination | Port | Rôle |
|---|---|---|---|---|---|---|
| 1 | Pass | TCP/UDP | DMZ net | `AdGuardDNS` | 53 | DNS vers AdGuard |
| 2 | Block | TCP/UDP | DMZ net | any | `Port_853` | Bloque le DNS-over-TLS externe |
| 3 | Block | any | DMZ net | This Firewall | * | Pas d'accès à OPNsense |
| 4 | Pass | any | DMZ net | `! Reseaux_prives` | * | Internet uniquement |

> ⚠️ La règle 4 doit afficher `! Reseaux_prives` (case **Invert** cochée). Sans le point d'exclamation, tout Internet est bloqué pour le Wi-Fi.

### Redirection (Firewall → NAT → Destination NAT)

| Champ | Valeur |
|---|---|
| Interface | DMZ |
| Protocole | TCP/UDP |
| Source | DMZ net |
| Destination | `! AdGuardDNS` (Invert coché) |
| Port | DNS (53) |
| Redirection | `AdGuardDNS`, port 53 |
| Filter rule association | None (la règle 1 autorise déjà le trafic) |

Toute requête DNS de la DMZ, même envoyée à `8.8.8.8`, est ainsi redirigée vers AdGuard.

## AdGuard Home

- **Paramètres DNS → Paramètres d'accès → Clients autorisés : vide.** Une liste qui oublie une source fait ignorer ses requêtes sans aucune trace dans le journal.
- **Limite de requêtes** : à relever (`0` ou `200`), car tous les appareils Wi-Fi arrivent sous l'IP de la borne.

## Docker sur l'hôte de la stack (`/etc/ufw/after.rules`)

Les règles UFW classiques (`ufw allow ... port 53`) n'ont aucun effet sur AdGuard : Docker les contourne, c'est la chaîne `DOCKER-USER` qui décide.

Si votre chaîne `DOCKER-USER` ne laisse entrer vers les conteneurs que le LAN puis jette tout le reste, ajoutez deux lignes qui autorisent uniquement le DNS depuis la DMZ, juste avant le `DROP` final (remplacez `eth0` par l'interface LAN de l'hôte) :

```
-A DOCKER-USER -i eth0 -s 192.168.10.0/24 -j RETURN
-A DOCKER-USER -i eth0 -s 192.168.20.0/24 -p udp -m conntrack --ctorigdstport 53 -j RETURN
-A DOCKER-USER -i eth0 -s 192.168.20.0/24 -p tcp -m conntrack --ctorigdstport 53 -j RETURN
-A DOCKER-USER -j DROP
```

Un bloc complet est fourni dans [config/ufw/after.rules.docker-user.example](../config/ufw/after.rules.docker-user.example). Il ajoute une règle qui laisse passer les réponses des connexions déjà établies, et limite le `DROP` final à l'interface LAN pour ne pas gêner le trafic sortant des conteneurs. Comparez-le avec votre `after.rules` actuel avant de l'appliquer.

Appliquez avec `sudo ufw reload`.

## Réglages des appareils

| Appareil | Réglage |
|---|---|
| Borne Wi-Fi (ex. Google Home) | DNS automatique ou personnalisé `192.168.10.10` sans serveur secondaire ; IPv6 désactivé |
| Android | DNS privé sur Automatique ou Désactivé (pas `dns.google`, bloqué par la règle 853) |
| Chrome, Edge, Brave | « DNS sécurisé » désactivé ou sur le fournisseur actuel |
| Firefox | « DNS over HTTPS » désactivé |

Les Chromecast et enceintes Google ont `8.8.8.8` codé en dur : la redirection NAT les fait quand même passer par AdGuard.

## Diagnostic

| Symptôme | Cause | Vérification |
|---|---|---|
| Plus d'Internet en Wi-Fi | Règle 4 non inversée | `! Reseaux_prives` dans Rules → DMZ |
| Un téléphone n'a plus Internet, les autres oui | DNS privé fixé sur un fournisseur | Paramètres → DNS privé → Automatique |
| La borne est « hors connexion » dans son application | Ses requêtes DNS n'obtiennent pas de réponse | `sudo tcpdump -ni any port 53 and host 192.168.20.2` sur l'hôte |
| Requêtes `In` sans réponse `Out` | Blocage sur l'hôte | `sudo iptables -L DOCKER-USER -n -v --line-numbers`, puis Clients autorisés dans AdGuard |
| on.quad9.net affiche « no » | DNS sécurisé du navigateur ou cache | Journal AdGuard : la requête apparaît-elle ? Sinon, réglage du navigateur ; sinon, vider le cache |
