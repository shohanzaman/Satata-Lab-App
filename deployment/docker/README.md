# Satata Lab App — Docker (Local LAN Hosting)

## Important scope notice

This package runs the **existing Supabase-connected PWA** in a local Docker container. It makes the web server local and allows multiple computers on the same LAN to open the app through one host computer.

It does **not yet make patient, invoice, payment, result, accounts, or report operations fully offline**. The current frontend still authenticates and reads/writes data through Supabase. Internet and the configured Supabase project remain required for those operations. Do not treat this deployment as the completed offline/LIS migration.

## Requirements

- Windows 10/11 (64-bit)
- Docker Desktop installed and running, using Linux containers
- LAN connectivity between the server PC and client PCs

## Start

1. Extract the project folder.
2. Open PowerShell or Windows Terminal in the project folder.
3. Run:

   `docker compose up -d --build`

4. On the server PC open `http://localhost:8080`.
5. On another LAN PC open `http://SERVER-IP:8080` (for example `http://192.168.1.10:8080`).

Allow inbound TCP port 8080 in Windows Firewall only on the Private network profile. Prefer a reserved DHCP address for the server PC.

## Stop / update

- Stop: `docker compose down`
- Rebuild after source changes: `docker compose up -d --build`
- Logs: `docker compose logs -f satata-lab`
- Health check: open `http://localhost:8080/health`

## Port configuration

Create a `.env` file next to `docker-compose.yml` if needed:

```dotenv
SATATA_HTTP_PORT=8080
```

## Security

- Do not expose this HTTP service directly to the public internet.
- Use a trusted private LAN; do not use public Wi-Fi.
- Keep Supabase RLS enabled. The browser publishable key is not a secret; service-role keys must never be placed in frontend files.
- Use HTTPS and a hardened reverse proxy if access beyond the trusted LAN is ever required.
- Back up Supabase Database and Storage separately. This static web container does not contain patient data.

## Next phase required for true offline operation

A separate local API, PostgreSQL database, local authentication, durable outbox, conflict handling, and tested bidirectional sync must be implemented before claiming full offline operation. This Docker image intentionally does not include an unused database container or pretend that the current app has been migrated to it.
