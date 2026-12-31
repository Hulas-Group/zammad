# Hulas helpdesk: production

Zammad with daily backups, run as pods on the RKE2 server. The files are in `deploy/k8s`, one per part.
It runs the official Zammad image plus the small add-on in `deploy/k8s/addon`. Other code changes in
this repository do not affect it.

## Install

Run these on the server as root, in the cloned folder. The cluster needs a default StorageClass
(`kubectl get sc`), and about 1.5 GB of free memory.

1. Create the passwords. They stay in the cluster and are never in git.

   ```sh
   kubectl create namespace helpdesk
   kubectl -n helpdesk create secret generic helpdesk-secrets \
     --from-literal=db-password="$(openssl rand -hex 24)" \
     --from-literal=admin-email=admin@hulasgroup.com \
     --from-literal=admin-password="Hd1-$(openssl rand -hex 10)"
   ```

2. Get the certificate. The name points to a private address, so certbot has to check a DNS record:
   add the TXT record it shows in Bluehost, wait a few minutes, then press Enter.

   ```sh
   certbot certonly --manual --preferred-challenges dns -d helpdesk.hulasgroup.com
   kubectl -n helpdesk create secret tls helpdesk-tls \
     --cert=/etc/letsencrypt/live/helpdesk.hulasgroup.com/fullchain.pem \
     --key=/etc/letsencrypt/live/helpdesk.hulasgroup.com/privkey.pem
   ```

3. Start it. The first start takes a few minutes.

   ```sh
   kubectl apply -k deploy/k8s
   kubectl -n helpdesk rollout status deploy/zammad --timeout=15m
   ```

4. Show the first password for `admin@hulasgroup.com`, sign in and change it.

   ```sh
   kubectl -n helpdesk get secret helpdesk-secrets -o jsonpath='{.data.admin-password}' | base64 -d; echo
   ```

The certificate does not renew by itself. Before it expires, run
`kubectl -n helpdesk delete secret helpdesk-tls` and repeat step 2.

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

Under Admin > Users, add each person with the role Agent. The role gives Full access to IT Support, so
leave the group table empty. `deploy/customize.rb` gives Krishna and Utshav this role if their accounts exist.
Agents get a mail for every new ticket by default. For mails about replies on other people's
tickets too, each person changes their own notification settings in their profile.

## Hulas look, dashboard and SAP B1 form

There are three parts:

- `deploy/k8s/addon`: the dashboard, colours, logo and ticket buttons. Kubernetes mounts these files
  into the official Zammad image.
- `deploy/k8s/addon/hulas_auto_assign.rb`: gives each new ticket to the IT person with the fewest open
  tickets. People who are out of office are skipped, and so are administrators when others are available.
- `deploy/customize.rb`: the ticket form, lists, ready-made replies, button actions and security
  settings. It overwrites the auto-reply and the default lists, and makes administrators use a phone
  code at sign-in. Existing tickets stay.

If the add-on ever breaks after an update, remove its mounts from `deploy/k8s/zammad.yaml` and apply
again. Zammad then shows its normal screens.

## Daily use

| Task | Command |
| --- | --- |
| Status | `kubectl -n helpdesk get pods` |
| Logs | `kubectl -n helpdesk logs deploy/zammad -c rails --tail 100` |
| Restart | `kubectl -n helpdesk rollout restart deploy/zammad` |
| Stop / start | `kubectl -n helpdesk scale deploy/zammad --replicas=0` / `--replicas=1` |
| Backup now | `kubectl -n helpdesk create job --from=cronjob/backup backup-$(date +%s)` |

Never delete the `helpdesk` namespace or its volume claims: that deletes the tickets and the backups.

## Backups

A backup runs daily at 02:00 and is kept for about 14 days. This shows its folder on the server:

```sh
PV=$(kubectl -n helpdesk get pvc backups -o jsonpath='{.spec.volumeName}')
DIR=$(kubectl get pv "$PV" -o jsonpath='{.spec.hostPath.path}{.spec.local.path}')
ls -lh "$DIR"
```

Copy that folder to another machine regularly: a failed disk would take both the tickets and the
backups.

To restore, choose one backup by the date and time its two files start with. **This replaces all
current tickets.** In the same terminal as above:

```sh
kubectl -n helpdesk scale deploy/zammad --replicas=0
kubectl -n helpdesk wait --for=delete pod -l app=zammad --timeout=120s
mkdir "$DIR/restore"
cp "$DIR"/<date and time>_zammad_* "$DIR/restore/"
kubectl -n helpdesk create job --from=cronjob/backup restore
kubectl -n helpdesk wait --for=condition=complete job/restore --timeout=30m
kubectl -n helpdesk delete job restore
kubectl -n helpdesk scale deploy/zammad --replicas=1
```

If the restore job fails, read `kubectl -n helpdesk logs job/restore` before starting Zammad.

## Deploy changes

The server runs what is on the `main` branch. Merge a change into `main`, then on the server:

```sh
~/zammad/deploy/deploy.sh
```

It makes a backup, gets `main`, applies it, waits until Zammad runs and checks the site. If Zammad does
not start, it puts the previous setup back, except after a change of the Zammad version. It runs
`deploy/customize.rb` only when that file changed, because running it resets later changes to the
things it sets up. The site is down for a few minutes each time Zammad restarts.

## Update Zammad

1. Read the release notes, then change the Zammad version in `deploy/k8s/kustomization.yaml`.
2. Deploy the change as described above.
3. Check the dashboard, the New ticket button and the buttons inside a ticket: the add-on changes
   Zammad's own screens, so a new version can affect them.
