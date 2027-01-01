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

## Sign in with the Hulas portal

Staff sign in through `auth.hulasgroup.com`, and the portal `app.hulasgroup.com` gives the IT roles.

1. In the portal, Modules > Add module > "Fill in by hand": the link `https://helpdesk.hulasgroup.com`, all
   companies, "The application does it", only the role Admin, and "Role-based access" ticked. The portal cannot read
   the helpdesk by itself, because the helpdesk has an address inside the office network.
2. Copy the client ID and the secret from the page of the module.
3. Here, under System settings > Security > Third-party Applications, turn on OpenID Connect with the issuer
   `https://auth.hulasgroup.com/realms/hulas`, the client ID as identifier, the client secret and PKCE. Submit sends
   the roles of the helpdesk to the portal, under the names they have here.
4. Set "Automatic account link on initial logon" to yes. Otherwise everybody who already has an account gets
   "Email address is already used for another user".
5. Sign in once with the new button before you turn the old Microsoft button off. The app registration for the
   support mailbox stays. Keep one admin with a password, and the passwords of the vendors.

Give the roles in the portal under Access > Hulas Group. They become the roles here at the next sign-in. Admin and
Scrum master include Agent. Roles of other companies give no rights here. Roles ticked in Zammad itself stay, and the
portal never removes those. The helpdesk sends its roles at each start and after
each change of a role. For a new one, press "Read the list again" on the page of the module.

## Copy both IT people on every ticket

Under Admin > Users, add each person with the role Agent. The role gives Full access to IT Support, so leave
the group table empty. The
assigned person gets a mail for a new ticket, an answer, a reminder and an overdue ticket. For mails about
replies on other people's tickets too, each person changes their own notification settings in their profile.

## Emails, reminders and reports

The add-on sends all emails from the support mailbox, also those to IT staff and password emails.
Automatic emails are replies in the conversation the person started, with the ticket number, the status,
the owner and a link. The ticket number is not in the subject, because that would start a new
conversation. Answers are matched by the conversation or by the number in the quoted text.

| What | When | Change it in Zammad under |
| --- | --- | --- |
| Received, in progress, waiting, solved | On each change, to the person who asked | Trigger |
| "Was this solved?" | With the solved email. "No" opens the ticket again | |
| Reminder to the person who asked | When the waiting time ends, then every 3 days, up to 2 weeks | Trigger |
| Reminder to IT | Waiting time over, 15 minutes before a limit, and when it is overdue | SLAs |
| Open tickets of each IT person | Working days at 10:00 | Calendars |
| Numbers of the week | Sundays at 10:00, to everyone who may see reports | Roles |

Time limits count working hours, Sunday to Friday from 10:00 to 18:00. Can't work: answer in 1 hour,
solved in 8. Everything else: answer in 4 hours, solved in 24.

**Ticket rules:** System settings > Ticket rules decides which words give a ticket its topic and who gets it,
for example "sap" to one person. The first rule that fits wins. Everything else goes to the IT person with the
fewest open tickets.

**Vendors:** add outside companies and their people under System settings > Vendors. They get an invitation by email.
Inside a ticket, IT presses "Send to vendor" and can choose one person, who then gets the emails. The vendor sees only
what IT wrote, and the first message if IT shares it. They answer on their own screen or by email. Staff never see
these messages. After the vendor presses "Fixed", IT checks it and either solves the ticket or sends it back. The IT
person stays the owner all the time. A vendor who does not answer gets a reminder every 2 days, on working days only;
change this on the same page. To stop access, press "Block".

**Notifications:** the bell shows what is new: a ticket was created, assigned, answered, solved or opened again. IT
sees tickets of their own and tickets without a person, as set under My settings > Notifications. Staff see their own
tickets, and vendors see tickets sent to them. A new one plays a sound and appears in Zammad, or as a notification of
the browser while Zammad is in the background. For that, each person presses "Turn on notifications" under the bell
once, and keeps Zammad open in a tab.

**AnyDesk:** staff enter their AnyDesk ID once, in the form for a new ticket or on one of their tickets. IT can also add
it on a ticket, or under System settings > Users. Each ticket of that person then has a "Connect" button, which opens
AnyDesk on the computer of the IT person. Both need AnyDesk, and the person still presses Accept. Never store AnyDesk
passwords here. AnyDesk's free version is for personal use only, so check your licence.

**Ticket views:** Ticket Overviews opens as a Kanban board or as a list. The switch is at the top right, and Zammad
remembers the last choice. On the board, a column is a ticket status, so moving a card changes the ticket, and staff
get the usual emails. Drag a card, or press "Change" on it. There you also set the size, the sprint and why a
ticket is blocked. A click on a card opens a preview in the same place, with a button for the full
ticket. A ticket dropped on "Vendor" opens "Send to vendor". The pages next to it are Sprints,
Stand-up (who does what, what is blocked) and Reports (how fast tickets are solved, past sprints).

**Scrum master:** give the person the roles Agent and "Scrum master" under System settings > Users. They add, start
and complete sprints, and set how many tickets a column should have at most. Administrators can do that too. Use
sprints for work you can plan. Daily problems do not need one.

**Teams:** in the Teams channel, add the workflow that posts to a channel when a webhook request is
received, and copy its address. In Zammad, open Webhook, then "Hulas: Microsoft Teams". Paste the address
as the endpoint and set it to active. Treat the address like a password.

**Help pages:** 93 pages are under Knowledge Base: SAP Business One by module, Windows, internet, VPN,
email, printers and passwords. At first only IT sees them. Open a page, check the yellow box, try the steps,
delete the box and publish. Published pages can be read by anybody on the internet who has the address, so
keep passwords, server names and customer data out of them. Each page is added once. After that, pages that you
change, rename or delete stay that way.

## Hulas look, dashboard and SAP B1 form

The parts:

- `deploy/k8s/addon`: the dashboard, colours, logo and ticket buttons. Kubernetes mounts these files
  into the official Zammad image.
- `deploy/k8s/addon/hulas_auto_assign.rb`: applies the ticket rules. People who are out of office are skipped,
  and so are administrators when others are available.
- `deploy/k8s/addon/hulas_vendor.rb`, `hulas_handover_controller.rb`, `hulas_vendor_tickets_controller.rb` and
  `hulas_vendors_controller.rb`: the work with outside vendors.
- `deploy/k8s/addon/hulas_board.rb`, `hulas_board_controller.rb`, `hulas_sprints_controller.rb`, `web/board.js` and
  `web/board.css`: the board and the sprints.
- `deploy/k8s/addon/hulas_sign_in.rb`: the roles that the Hulas portal gives.
- `deploy/k8s/addon/hulas_anydesk.rb` and `hulas_anydesk_controller.rb`: the AnyDesk ID of each person.
- `deploy/k8s/addon/hulas_notices.rb` and `hulas_notices_controller.rb`: notifications in the browser.
- `deploy/k8s/addon/hulas_mail.rb`, `hulas_reports.rb` and `hulas_solved_controller.rb`: emails, reports
  and the "Was this solved?" page.
- `deploy/help_pages.rb`: the first help pages.
- `deploy/customize.rb`: adds the first ticket form, lists, emails, ready-made replies, buttons and security
  settings. Each is added once and then belongs to System settings. The script never changes it again.

If the add-on ever breaks after an update, remove its mounts from `deploy/k8s/zammad.yaml` and apply
again. Zammad then shows its normal screens.

## Daily use

| Task | Command |
| --- | --- |
| Status | `kubectl -n helpdesk get pods` |
| Logs of the website | `kubectl -n helpdesk logs deploy/zammad -c rails --tail 100` |
| Logs of emails and reminders | `kubectl -n helpdesk logs deploy/worker --tail 100` |
| Restart | `kubectl -n helpdesk rollout restart deploy/zammad deploy/worker` |
| Stop / start | `kubectl -n helpdesk scale deploy/zammad deploy/worker --replicas=0` / `--replicas=1` |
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
kubectl -n helpdesk scale deploy/zammad deploy/worker --replicas=0
kubectl -n helpdesk wait --for=delete pod -l 'app in (zammad, worker)' --timeout=120s
mkdir "$DIR/restore"
cp "$DIR"/<date and time>_zammad_* "$DIR/restore/"
kubectl -n helpdesk create job --from=cronjob/backup restore
kubectl -n helpdesk wait --for=condition=complete job/restore --timeout=30m
kubectl -n helpdesk delete job restore
kubectl -n helpdesk scale deploy/zammad deploy/worker --replicas=1
```

If the restore job fails, read `kubectl -n helpdesk logs job/restore` before starting Zammad.

## Deploy changes

The server runs what is on the `main` branch. Merge a change into `main`, then on the server:

```sh
~/zammad/deploy/deploy.sh
```

It makes a backup, gets `main`, applies it, waits until Zammad runs and checks the site. If Zammad does
not start, it puts the previous setup back, except after a change of the Zammad version. It runs
`deploy/customize.rb` only when that file changed. It adds new things and leaves your settings alone.

## Update Zammad

1. Read the release notes, then change the Zammad version in `deploy/k8s/kustomization.yaml`.
2. Deploy the change as described above.
3. Check the dashboard, the New ticket button and the buttons inside a ticket: the add-on changes
   Zammad's own screens, so a new version can affect them.
