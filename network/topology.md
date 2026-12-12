# Topologie réseau d'exemple

> Toutes les adresses et noms de cette page sont des **exemples**. Remplacez-les par les valeurs de votre `.env` (`SERVER_IP`, `DOMAIN`, `LAN_CIDR`).

## Vue d'ensemble

```
                    Internet
                       │
          ┌────────────┴─────────────┐
          │ gw – 192.168.10.1        │
          │ Passerelle / routeur     │
          └────────────┬─────────────┘
                       │ LAN 192.168.10.0/24
        ┌──────────────┴───────────────────────┐
        │                                      │
┌───────┴─────────┐   ┌────────────────────────┴─────────────┐
│ media           │   │ host1 – 192.168.10.10                │
│ 192.168.10.20   │   │ Stack Docker GreyWizard-Filter       │
│ Hub multimédia  │   │                                      │
└─────────────────┘   │ ┌─────────┐ ┌──────────┐ ┌─────────┐ │
                      │ │ Traefik │ │ AdGuard  │ │ Squid   │ │
                      │ │ 80/443  │ │ Home :53 │ │ :3128   │ │
                      │ └─────────┘ └────┬─────┘ └─────────┘ │
                      │                  │ wg-quad9 (option) │
                      └──────────────────┼───────────────────┘
                                         ║ tunnel WireGuard
                      ┌──────────────────╨───────────────────┐
                      │ VPS hors de France (optionnel)       │
                      │ Unbound 10.200.0.1:53 ──DoT──► Quad9 │
                      └──────────────────────────────────────┘
```

## Machines

| Nom | IP | Rôle |
|---|---|---|
| `gw.${DOMAIN}` | 192.168.10.1 | Passerelle / routeur, DHCP |
| `host1.${DOMAIN}` | 192.168.10.10 | Hôte Docker de la stack (`SERVER_IP`) |
| `media.${DOMAIN}` | 192.168.10.20 | Hub multimédia (exemple de service routé par Traefik) |
| VPS | IP publique, `10.200.0.1` dans le tunnel | Relais DNS vers Quad9 (optionnel, voir [docs/QUAD9-VIA-VPS.md](../docs/QUAD9-VIA-VPS.md)) |

## Services de la stack (sur host1)

| Service | Accès | Ports publiés | Rôle |
|---|---|---|---|
| AdGuard Home | `http://SERVER_IP:ADGUARD_PORT` ou `https://adguard.${DOMAIN}` | 53 (TCP/UDP), 3000 (assistant), `ADGUARD_PORT` | DNS, blocage pub et trackers |
| Squid | `SERVER_IP:SQUID_PORT` | `SQUID_PORT` (3128) | Proxy HTTP/HTTPS, cache |
| Traefik | `https://traefik.${DOMAIN}/dashboard/` | 80, 443, 8080 (métriques, LAN uniquement) | Reverse proxy, TLS |

## Réseaux

| Réseau | CIDR | Utilisation |
|---|---|---|
| LAN | 192.168.10.0/24 (`LAN_CIDR`) | Réseau physique du lab |
| Docker `proxy` | bridge automatique | Communication entre conteneurs et Traefik |
| Tunnel WireGuard | 10.200.0.0/24 | host1 (`10.200.0.2`) ↔ VPS (`10.200.0.1`), optionnel |
| DMZ Wi-Fi | 192.168.20.0/24 | Optionnel, voir [docs/WIFI-DMZ-OPNSENSE.md](../docs/WIFI-DMZ-OPNSENSE.md) |

## Flux de trafic

```
Client LAN
  │
  ├── Requête DNS ──► host1:53 (AdGuard Home)
  │                     │ bloque pub/trackers, répond depuis le cache
  │                     └── sinon ──► serveur amont
  │                                   (Quad9 via le VPS, ou repli DNS4EU)
  │
  ├── HTTP/HTTPS (si proxy configuré) ──► host1:3128 (Squid)
  │                                         │ cache, résolution via AdGuard
  │                                         └──► site distant
  │
  └── Interfaces web ──► host1:443 (Traefik)
                           ├── adguard.${DOMAIN}  → AdGuard Home
                           └── traefik.${DOMAIN}  → dashboard Traefik
```

## Configuration DNS des clients

Distribuez l'IP de host1 comme serveur DNS, de préférence par le DHCP de la passerelle :

```
DNS primaire : 192.168.10.10   (SERVER_IP – AdGuard Home)
```

Ne mettez pas de DNS secondaire public : les clients l'utiliseraient parfois et contourneraient le filtrage.
