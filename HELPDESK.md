# Hulas helpdesk: production

Zammad with search and daily backups, run by Docker Compose.
It runs the official Zammad image, so code changes in this repository do not affect it.

## Install

The server needs Docker with Compose 2.24.4 or newer, and about 4 GB of free memory.

1. Point a DNS A record for `helpdesk.hulasgroup.com` at the server.
2. In the cloned folder, start everything. The first start takes several minutes.

   ```sh
   docker compose up -d
   ```

3. Read the admin login, then change the password after you sign in.

   ```sh
   docker compose logs helpdesk-setup
   ```

4. Add the site to the server's nginx, then get the certificate.

   ```sh
   sudo cp helpdesk.nginx.conf /etc/nginx/sites-available/helpdesk
   sudo ln -s /etc/nginx/sites-available/helpdesk /etc/nginx/sites-enabled/
   sudo nginx -t && sudo systemctl reload nginx
   sudo certbot --nginx -d helpdesk.hulasgroup.com
   ```

Zammad listens on `127.0.0.1:8060`, so only the server itself can reach it directly.

For another domain, port or admin address, set `DOMAIN`, `HTTP_PORT` or `ADMIN_EMAIL` in a `.env`
file before the first start, and edit `helpdesk.nginx.conf` to match.

## Connect the support mailbox (Microsoft 365)

Zammad connects through an app registration, which a Microsoft 365 admin creates in Entra ID.

1. In Zammad, open Admin > Channels > Microsoft 365 Graph Email and choose
   Connect Microsoft 365 App. It shows the callback URL.
2. In Entra ID, register an app with that callback URL and create a client secret.
   Follow the permissions list for this channel in the Zammad admin documentation.
3. Enter the app's details in Zammad, then add the support@ account.
4. Under Admin > Groups, set support@ as the sending address of IT Support.

Decide what should happen to mail already in the mailbox before you connect it.

## Copy both IT people on every ticket

Under Admin > Users, add each person with the role Agent and Full access to IT Support.
Agents get a mail for every new ticket by default. For mails about replies on other people's
tickets too, each person changes their own notification settings in their profile.

## Daily use

| Task | Command |
| --- | --- |
| Status | `docker compose ps` |
| Logs | `docker compose logs -f --tail 100` |
| Stop / start | `docker compose stop` / `docker compose start` |
| Backup now | `docker compose run --rm -e BACKUP_ONCE=true zammad-backup` |

Never run `docker compose down -v`: it deletes the tickets.

## Backups

A backup runs daily at 02:00 inside Docker and is kept for about 14 days. A failed disk would take
both the tickets and the backups, so copy them to another machine regularly. This puts them in
`./zammad`:

```sh
docker compose cp zammad-backup:/var/tmp/zammad .
```

To restore, put one `*_zammad_db.psql.gz` and its matching `*_zammad_files.tar.gz` in a folder
named `restore`. **This replaces all current tickets.** Then:

```sh
docker compose cp restore zammad-backup:/var/tmp/zammad/
docker compose stop
docker compose up -d
```

## Update

1. Make a backup with the command above.
2. Read the release notes, then replace `docker-compose.yml` with the current one from
   <https://github.com/zammad/zammad-docker-compose>. Keep `docker-compose.override.yml`.
3. Set the same version in the `helpdesk-setup` image line of `docker-compose.override.yml`.
4. Run `docker compose pull`, then `docker compose up -d`.
