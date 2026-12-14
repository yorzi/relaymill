# Try RelayMill Core on your computer

Start a private local instance from a source checkout with Docker Compose.

After reading this guide, you will know how to create the first workspace, verify persistence and stop the preview.

## Start here

Use a clean checkout, a running local Docker engine with Compose and a BuildKit frontend supporting symbolic `COPY --chmod` (Dockerfile 1.14 or newer), a POSIX shell, OpenSSL and curl. Reserve a free loopback port. The default is 8443. The first build needs internet access for base images, Debian packages, gems and npm packages. Do not enter customer data, live sending credentials or model keys into this trial.

If another site uses 8443, run `export RELAYMILL_LOCAL_PORT=18443` before any of the commands below. Choose one unused decimal port from 1024 to 65535. Keep the setting for reinstalls and replace 8443 with the selected port in the browser and curl examples. The proxy still publishes only on 127.0.0.1. On a shared machine, first check resource headroom and reserve the project name `relaymill-local`, its volumes and the image tag `relaymill-rehearsal:local`. The port setting does not create a second independent Compose project. Leave other sites and their proxies running.

The runtime image makes its application files readable and preserves executable entry points even when the checkout was created with `umask 077`. The build checks access as UID 1000. Keep the host data directory private and the instance keys at mode 0600. Changing host key permissions does not fix an unreadable image entry point.

Start with `./install.sh --check`. It checks the selected local Docker engine, project ownership, Compose configuration and availability of curl and OpenSSL. It makes no containers, directories or keys. If Docker cannot list the project's containers, all modes stop before making changes. On a remote test machine run the command from a shell **on that machine** with a local Docker socket.

The check does not download images, verify registry access, reserve the selected port or validate existing data. Record its reported versions before the first build. Use an untouched checkout for the automated acceptance test below, or start an interactive trial with these commands.

```sh
./install.sh --local
./install.sh --status
```

Only Caddy publishes a host port, on 127.0.0.1. The Rails host listens on a shared Unix socket. Web and Solid Queue use an internal Docker network. This build runs in the Rails production environment with four local SQLite stores and a separate worker. It excludes local credentials and developer files from the build context. The preview has no public DNS or outbound provider setup.

1. Check for a successful health response. Caddy issues a local certificate for localhost. The script validates it against the exported local CA without changing your system trust settings. You can repeat the check from the repository root.

   ```sh
   curl --noproxy '*' --cacert storage/local-preview/root.crt --resolve localhost:8443:127.0.0.1 https://localhost:8443/up
   ```

2. Use a dedicated browser profile that trusts this instance's local CA. Open `https://localhost:8443/bootstrap/new`. The installer leaves the one-time credential in the private file `storage/local-preview/bootstrap`. Read it privately and use it within 15 minutes. Rerun the local installer to replace an expired, unused credential. Never paste the file into an issue.
3. Supply a synthetic email address, a unique password of at least 12 characters and a workspace name. The bootstrap page closes after first use. First-operator access does not grant broadcast approval rights.
4. Open **Contacts**, add a synthetic email contact, then rerun the installer and sign in. The first workspace and encrypted address should still be readable. The installer restarts the local services, so finish edits before rerunning it.
5. Stop the services with `./install.sh --stop`. This retains the local data and keys. Store a protected copy of `storage/local-preview/instance.keys` separately from backups. Missing keys or a changed key fingerprint with existing data stop the installer. Restore the matching material before retrying. The fingerprint detects accidental mismatches and is not a signed backup manifest.

## Repeat the acceptance check

Run `test/preview-check.sh` to exercise the read-only checks, conflicting Docker settings and failed ownership queries without a live daemon.

In a fresh checkout with no local instance, install the locked npm packages and Playwright Chromium, then run `test/local-preview.sh`. The script consumes the one-time setup credential and creates a synthetic operator. It checks missing and wrong keys, first setup, the workspace, a Stimulus control, the encrypted contact, fresh login after a rebuild, a closed bootstrap page, a running worker and scheduler, and zero deliveries. It stops the containers and retains the disposable test files under the ignored preview directory. The Node HTTPS check verifies the local CA. The isolated Chromium test context allows the local certificate without installing it system-wide.

On 2026-12-13 the local run used Docker Engine 29.5.3, Compose 5.1.4, Ruby 4.0.10 on Linux ARM64 and Caddy 2.11.9. With base images and dependency layers cached, the script reached its first verified HTTPS 200 in 5 seconds with empty application storage and 4 seconds on repeat. Timing ends before operator creation. The initial build needed an explicit npx executable. The separate proxy network and Unix socket allowed the loopback port to work while keeping Rails on an internal network. A cold VPS install, a public certificate, external mail and hosted AI remain unmeasured.

## Linux cloud rehearsal · 2026-12-14

On Debian 13 x86-64 with rootless Docker 29.9.2, Compose 2.40.3 and Chromium 156, the first clean build fetched the base images and Debian packages. The RubyGems request during Bundler installation returned HTTP 403. There is no successful uncached time for the unmodified online install on this host.

The test used a disposable build context. We downloaded the Linux gem archives from RubyGems and checked them against the SHA-256 entries in the lockfiles. We populated a fresh npm cache with `npm ci`. Only the rehearsal Dockerfile mounted those caches for local Bundler installation and `npm ci --offline`. The final image excluded the cache directory. No registry or certificate settings were changed.

With source extracted under `umask 077`, the original image failed to read `bin/rails` as the runtime user. The corrected image prepared the four databases. For a repeat check, use a fresh private checkout, the normal online build on a host with registry access, and the acceptance command above. An empty 404 can fail Chromium navigation, so the final bootstrap assertion uses the browser context's HTTP client with redirects disabled.

With the corrected image layers cached, `test/local-preview.sh` measured 40 seconds to verified local HTTPS with empty application storage and 38 seconds on reinstall. Missing and mismatched keys stopped startup. After reinstall the operator signed in again and read the same encrypted address. Bootstrap returned 404, the worker and scheduler were registered, and there were zero deliveries. The test stopped the stack. Public DNS, public TLS, a clean VPS install and live sends remain unverified.

In a separate run, an independent HTTP fixture held 127.0.0.1:8443. With `RELAYMILL_LOCAL_PORT=18443 RELAYMILL_PAUSE_DISPATCH=1 test/local-preview.sh` and the same offline build method, local HTTPS took 31 seconds on installation and 23 on reinstall. The test checked the actual Docker binding, encrypted contact, worker, scheduler and zero deliveries. The original fixture returned the same response before the test and after the preview stopped. This used synthetic data on the cloud development machine. The target VPS still needs its own checks.

[Review assistant suggestions](ASSISTED_DRAFTS.md) or return to the [development checks](../../RE_ENTRY.md).
