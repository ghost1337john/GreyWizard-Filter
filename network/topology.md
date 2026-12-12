# Exemple lab – Topologie réseau

## Vue d'ensemble

```
Internet
    │
    │  (WAN)
    ▼
┌─────────────────────────────────┐
│  gw.lab.local                   │
│  gw.${DOMAIN}                   │
│  192.168.10.1                   │
│  Passerelle / Routeur           │
│  Portail d'entrée du LAN        │
└────────────────┬────────────────┘
                 │
                 │  LAN 192.168.10.0/24 
    ┌────────────┴────────────┐
    │                         │
    ▼                         ▼
┌───────────────────┐   ┌───────────────────────────────────┐
│  media            │   │  host1                            │
│  192.168.10.20    │   │  192.168.10.10                    │
│  Hub multimédia   │   │  Filtering Stack (Docker)         │
│  (Jellyfin...)    │   │                                   │
│                   │   │  ┌─────────┐ ┌───────┐ ┌───────┐ │
│                   │   │  │Traefik  │ │Pihole │ │Squid  │ │
│                   │   │  │:80/:443 │ │:53    │ │:3128  │ │
└───────────────────┘   │  └─────────┘ └───────┘ └───────┘ │
|                   │   │  │Traefik  │ │AdGuard│ │Squid  │ │
|                   │   │  │:80/:443 │ │:53    │ │:3128  │ │
                        └───────────────────────────────────┘
```

## Machines

| Hostname           | IP            | Rôle                     | Note                         |
|--------------------|---------------|--------------------------|------------------------------|
| `gw.lab.local`     | 192.168.10.1  | Passerelle / Routeur     | Gateway LAN, garde l'entrée  |
| `media.lab.local`  | 192.168.10.20 | Hub multimédia           | Serveur multimédia du lab    |
| `host1.lab.local`  | 192.168.10.10 | Filtrage & Reverse Proxy | Hôte Docker principal        |
| `gw.${DOMAIN}`     | 192.168.10.1  | Passerelle / Routeur     | Gateway LAN, garde l'entrée  |
| `media.${DOMAIN}`  | 192.168.10.20 | Hub multimédia           | Serveur multimédia du lab    |
| `host1.${DOMAIN}`  | 192.168.10.10 | Filtrage & Reverse Proxy | Hôte Docker principal        |

## Services déployés sur host1

| Service  | URL interne                    | Port local | Rôle                           |
|----------|--------------------------------|------------|--------------------------------|
| Traefik  | https://traefik.lab.local      | 80 / 443   | Reverse proxy, dashboard       |
| Pi-hole  | https://pihole.lab.local/admin | —          | DNS, bloqueur pub (si choisi)  |
| AdGuard  | https://adguard.lab.local      | —          | DNS, bloqueur pub (si choisi)  |
| Squid    | —                              | 3128       | Proxy HTTP/HTTPS, cache        |
| Traefik  | https://traefik.${DOMAIN}      | 80 / 443   | Reverse proxy, dashboard       |
| AdGuard  | https://adguard.${DOMAIN}      | —          | DNS, bloqueur pub              |
| Squid    | —                              | 3128       | Proxy HTTP/HTTPS, cache        |

## Réseaux

| Réseau          | CIDR              | Utilisation                                |
|-----------------|-------------------|--------------------------------------------|
| LAN lab.local   | 192.168.10.0/24   | Réseau physique du lab                     |
| LAN ${DOMAIN}   | 192.168.10.0/24   | Réseau physique du lab                     |
| Docker `proxy`  | bridge auto       | Communication inter-conteneurs             |
| `pihole_net`    | 172.30.0.0/24     | Réseau isolé DNS (IP Pi-hole: .2, AdGuard: .3) |

## Flux de trafic

```
Client LAN
  │
      ├── Requête DNS ──► host1:53 (Pi-hole/AdGuard) ──► upstream DNS (Quad9 via VPS, voir docs/QUAD9-VIA-VPS.md)
      │                        │
      │                   Filtre pub + résolution locale lab.local
      │
      ├── Requête HTTP/HTTPS ──► host1:3128 (Squid)
      │                              │
      │                         Cache + filtrage DNS Pi-hole
      │                              │
      │                         Serveur distant
      │
      └── Services web ──► host1:443 (Traefik)
             │
            ┌──────┴──────┐
            │             │
           pihole.lab.local  adguard.lab.local  traefik.lab.local
             (Pi-hole UI)   (AdGuard UI)      (Dashboard)
```

## Configuration DNS requise

Pointez le DNS primaire de chaque machine du lab vers le moteur choisi (Pi-hole ou AdGuard Home) :

```
DNS primaire  : 192.168.10.10  (host1 – Pi-hole/AdGuard)
```

Ou configurez le DHCP de gw.lab.local pour distribuer `192.168.10.10` comme serveur DNS.
