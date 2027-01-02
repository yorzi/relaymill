# Try RelayMill Core on your computer

Start a private local instance from a source checkout with Docker Compose.

After reading this guide, you will know how to create the first workspace, verify persistence and stop the preview.

For a shared test server, [build the two images on another machine](#transfer-a-private-core-preview) before you start. The target can then install without a compiler, package registry or application checkout.

## Start here

Use a clean checkout, a running local Docker engine with Compose and a BuildKit frontend supporting symbolic `COPY --chmod` (Dockerfile 1.14 or newer), a POSIX shell, OpenSSL and curl. Reserve a free loopback port. The default is 8443. The first build needs internet access for base images, Debian packages, gems and npm packages. Do not enter customer data, live sending credentials or model keys into this trial.

If another site uses 8443, run `export RELAYMILL_LOCAL_PORT=18443` before any of the commands below. Choose one unused decimal port from 1024 to 65535. Keep the setting for reinstalls and replace 8443 with the selected port in the browser and curl examples. The proxy still publishes only on 127.0.0.1. On a shared machine, first check resource headroom and reserve the project name `relaymill-local`, its volumes and the image tag `relaymill-rehearsal:local`. The port setting does not create a second independent Compose project. Leave other sites and their proxies running.

The runtime image makes its application files readable and preserves executable entry points even when the checkout was created with `umask 077`. The build checks access as UID 1000. Keep the host data directory private and the instance keys at mode 0600. Changing host key permissions does not fix an unreadable image entry point.

Start with `./install.sh --check`. It checks the selected local Docker engine, project ownership, Compose configuration and availability of curl and OpenSSL. It makes no containers, directories or keys. If Docker cannot list the project's containers, all modes stop before making changes. On a remote test machine run the command from a shell **on that machine** with a local Docker socket.

On Linux with a working Python 3 interpreter, `--check` and `--local` briefly bind the selected address when the project has no running proxy. The check does not listen or connect. If the address is occupied, check the previous preview before choosing another port. If the installer asks for a manual check, confirm availability on the host yourself. Python is optional. A successful bind cannot guarantee that the address will remain free until Docker starts.

On an existing preview the check also compares the key fingerprint and checks for four nonempty database files. It does not open SQLite, download images, verify registry access or reserve the port. Record its reported versions before the first build. Use an untouched checkout for the automated acceptance test below, or start an interactive trial with these commands.

```sh
./install.sh --local
./install.sh --status
```

Only Caddy publishes a host port, on 127.0.0.1. The Rails host listens on a shared Unix socket. Web and Solid Queue use an internal Docker network. This build runs in the Rails production environment with four local SQLite stores and a separate worker. It excludes local credentials and developer files from the build context. The preview has no public DNS or outbound provider setup. [Both services keep dispatch paused](#check-the-local-dispatch-pause) when you repeat the install.

1. Check for a successful health response. Caddy issues a local certificate for localhost. The script validates it against the exported local CA without changing your system trust settings. You can repeat the check from the repository root.

   ```sh
   curl --noproxy '*' --cacert storage/local-preview/root.crt --resolve localhost:8443:127.0.0.1 https://localhost:8443/up
   ```

2. Use a dedicated browser profile that trusts this instance's local CA. Open `https://localhost:8443/bootstrap/new`. The installer leaves the one-time credential in the private file `storage/local-preview/bootstrap`. Read it privately and use it within 15 minutes. Rerun the local installer to replace an expired, unused credential. Never paste the file into an issue.
3. Supply a synthetic email address, a unique password of at least 12 characters and a workspace name. The bootstrap page closes after first use. First-operator access does not grant broadcast approval rights.
4. Check for **Dispatch is paused** in the workspace. Open **Contacts**, add a synthetic email contact, then rerun the installer in the same directory and sign in. Check the pause again. The first workspace and encrypted address should still be readable. The installer restarts the local services, so finish edits before rerunning it.
5. Stop the services with `./install.sh --stop`. This retains the local data and keys. Store a protected copy of `storage/local-preview/instance.keys` separately from backups. Missing keys or a changed key fingerprint with existing data stop the installer. Restore the matching material before retrying. The fingerprint detects accidental mismatches and is not a signed backup manifest.

## Check the local dispatch pause

The local Compose file sets `RELAYMILL_PAUSE_DISPATCH` to `1` for both web and worker. Starting from a source checkout used to default to `0` while a packaged trial forced a pause. A fresh shell could therefore change how the two processes handled due work. The local trial now keeps the pause even when a shell or Compose environment supplies zero. This setting is specific to this local Compose file. It does not change other deployments, cancel saved schedules or stop a process already running on an older configuration.

Run `test/preview-dispatch.sh` with Docker Compose and Node. This reads the rendered configuration and checks both processes, the internal network and the single loopback listener. It starts no containers. Run `test/preview-check.sh` for the installer checks. For a live check on a disposable trial, use `test/local-preview.sh`. It checks both running processes on first start and again after reopening. If the workspace lacks the pause notice, stop with `./install.sh --stop` and verify the checkout before continuing.

WORK-20261220-03 · Linux amd64, Compose 2.40.3. The original source configuration failed the unset case. The updated file passed with the variable unset, empty, zero and one. Source `--check` made no stores. A first run on Docker VFS passed initialization but hit a storage or quota error when the installer tried to mount an empty marker on reinstall. A successful configuration check does not guarantee room for another container. After making more space, the full check started again in a new directory. The updated kit files ran against the previously verified local application image `sha256:70749d7de268268fc45cd1691360399e88109df90401512dc27e27eb41f7c824` with an isolated Compose project and a shell value of zero. Local HTTPS returned 200 after 168 seconds on first start, 233 seconds on reinstall and 263 seconds when reopening from a stop. Timing began inside the installer after project checks and excluded loading the images and signing in. The browser saved and reopened the encrypted test contact. Both processes remained paused and no deliveries appeared. Port, directory and disk failure checks retained the live instance. Missing and substituted primary stores stopped the reinstall. The temporary project was removed. This run reused images and did not measure a clean build or public VPS.

## Check directory sharing before a start

`./install.sh --check` checks configuration and, where supported, loopback availability. On `--local`, after the web image is available, the installer asks Docker to mount one new empty file read-only in a disposable container with no network. It removes the file on exit. A failed check stops the start before creating instance keys, preparing stores or taking down a running preview. A successful check covers that directory at that point in time. It cannot guarantee that every later mount will succeed.

If Docker cannot verify access, check the local engine, the original directory and its file sharing settings. Keep any existing installation, volumes, keys and matching backup together. Do not regenerate keys or move a running installation. For a first trial with no data, use a fresh shared directory instead of reusing a path just moved elsewhere.

Run `test/preview-check.sh` for first start and reinstall with a simulated failure. The [disposable acceptance check](#repeat-the-acceptance-check) also simulates failure of the empty file check on a live stack and verifies the same containers, key digest and HTTPS 200 before a normal reinstall.

### Distinguish a full disk from a directory error

If the installer reports `Insufficient disk space or quota`, check both the host directory and the Docker engine's storage. On Linux, use `df -h .` for space and `df -i .` for inodes. Check any applicable quota and the engine's storage limit separately. During a reinstall, a temporary verification container must fit alongside the running services. If a lock or marker cannot be created, check write permissions too.

Keep the original keys, stores and backups. Check `./install.sh --status` before retrying from the same directory on the original port. A failure at the empty marker check leaves the running services alone. Older installers can report a directory access error even when the engine has run out of space.

### Reinstall check on 2026-12-17

Run `test/preview-check.sh` for the lock, marker and Docker failure cases. Use a fresh disposable checkout for [the live check](#repeat-the-acceptance-check). The test simulates the two errors on the empty marker only. Do not fill the disk to reproduce them.

On an isolated Linux amd64 Docker project with the images built from Core `bdb082ca`, the updated installer retained all three container IDs, the key digest and trusted loopback HTTPS 200 after a simulated storage error and a separate mount refusal. Both failures suppressed the raw diagnostic. A missing or substituted primary store stopped preparation. After the correct store was restored, Chromium reopened the workspace with the same encrypted contact. The worker and scheduler were running with dispatch paused and zero deliveries. The disposable project and its two volumes were removed. This checks the source installer with existing images. A new archive and a fresh reference host still need separate checks.

For a fresh source checkout, run `bin/vite build` before the Rails suite. With the assets built, `bin/rails test test/preview_stores_test.rb` passed 5 tests and 70 assertions. The full suite passed 402 tests and 8,554 assertions.

### Reinstall check on 2026-12-16

Skip the intermediate installer at `e53e211` for new trials. It checked a temporary lock directory. After the first start Docker could no longer see a new marker there, even though it could see one next to the original keys. A simulated failure preserved all three running containers, the key digest and HTTPS 200, but the next normal reinstall was also refused.

With the marker next to the keys, the same stopped ARM64 instance restarted successfully twice (3 and 4 seconds to local health). A browser verified the original workspace, encrypted synthetic contact and closed bootstrap. The original inaccessible trial path was still refused before creating keys. These timings exclude the image build and import.

## Check an isolated restore

Run `bin/rails test test/preview_stores_test.rb` and `test/preview-check.sh`. On a disposable target with dispatch paused, after restoring only the primary database and preparing three new auxiliary stores, call `RelayMill::PreviewStores.verify_recovery!(directory)` from the packaged host before starting any services. The directory must contain the four production-named SQLite files. This read-only check requires each store to pass SQLite integrity and foreign key checks, the single claimed bootstrap to reference a user with no pending first-login token, and all Solid Queue, Cache and Cable tables to be empty. It reports only a failing store role.

The fixture covers five invalid bootstrap states and rows in jobs, processes, scheduled executions, cache and cable. Reinstall still uses `verify!` and preserves pending work. Never empty a running installation to satisfy a restore check. Archive provenance, original keys, application data comparison, external files and cutover require separate evidence.

### Keep a review copy on a dedicated volume

After the matching host verifies the snapshot, original keys and engine, it can call `RelayMill::PreviewStores.retain_review!(directory, volume)` with the stopped verified directory and an empty, dedicated review volume. SQLite copies committed rows including those in the write-ahead log. The helper removes prior sign-ins from the new primary, rechecks all four stores and only then renames the private directory to `review`. It leaves the input databases alone. An occupied destination or failed copy must never become a new installation.

Run `bin/rails test test/preview_stores_test.rb test/workspace_guide_test.rb` with isolated test storage. Check retained contact and operator rows, new sign-in, existing destination refusal and failed copy cleanup. The paired review host sets `RELAYMILL_RESTORE_REVIEW=1` with dispatch paused to identify the copy on the application layout in English and Chinese. The banner does not control dispatch. A normal preview has no banner. The standalone installer does not create a review or perform a cutover.

### Distinguish a snapshot from a replay

The paused review notice defaults to **Snapshot only**. A paired host that has replayed the supported changes and compared the retained databases with the selected signed checkpoint may set `Rails.application.config.x.restore_review.checkpoint_at` to its source finish time during boot. The notice then shows **Changes replayed** with that UTC time. The timestamp records the source checkpoint. It cannot establish whether newer provider events or backups exist.

Run `bin/rails test test/workspace_guide_test.rb`. Verify both states in Chinese and English, including a page declaring its own locale, conversion from an offset to UTC and no notice outside review mode. The browser check and the replay itself require a matching private package.

For a replayed review check the English sign-in page and the Chinese workspace at 320, 360, 390, 768 and 1280 CSS pixels. At the default text size, keep the checkpoint label together and the complete UTC time together. The time should move to the next line when the pair is too wide. Check that the page has no horizontal overflow and that the timestamp's `datetime` still matches the selected receipt. Check again after stopping and reopening the copy.

## Inspect or stop a preview with incomplete startup settings

Use `./install.sh --status` in the original directory to see the running project and its actual port. Use `./install.sh --stop` there to stop it and retain the data. Both commands still need a readable Compose file, local Docker and matching project ownership. They can run if the selected port is invalid, the packaged image list is damaged or the build files are missing. Compose parses the file with default image names and port 8443 for these commands. Neither command publishes that port, pulls images or starts services.

Before restarting, restore the original port setting and image list or source files. Repeat `./install.sh --check`. Both preflight and startup continue to reject invalid settings.

WORK-20261224-10 · Cloud Linux amd64. With an empty port the previous script could not report status. In `test/preview-check.sh` the updated script accepted only status and stop for both damaged and missing inputs. Foreign directories, failed ownership lookups and remote engines remained blocked. Eight groups passed under the system shell and with the driver in Bash POSIX mode. All 22 host checks passed. Command doubles handled inspection and stop. Compose 2.40.3 parsed both configurations offline and passed `test/preview-dispatch.sh` without starting containers.

## Check the project directory during reinstall

Run only one installer at a time per Docker engine. The install lock belongs to the current directory. After a slow mount, store check or database preparation the installer checks which directory owns the Compose project again. If the owner changes or Docker cannot report it, stop and inspect the original checkout before retrying. Do not remove keys, volumes or the other checkout. The checks cannot lock the engine between commands.

Run `test/preview-check.sh` in a disposable checkout. The Docker double changes the owner after a mount with no existing proxy, after a store check with the same proxy port, and after database preparation. Check that the first case creates no keys, the second never stops the running project and the third never starts services. A failed lookup must also stop the reinstall. An alias of the same directory remains valid.

WORK-20261224-09 · Cloud Linux amd64. The previous installer reached the simulated startup failure after the mount changed ownership. The updated script passed seven groups under the system shell and with the driver in Bash POSIX mode. The 22 simulated host checks passed. No real engine or deployment.

## Check a busy address before first use

On Linux with Python 3 run `test/preview-check.sh` in a disposable checkout. It uses a Docker double and holds an ephemeral loopback address without listening. Both preflight and start must refuse a collision before creating storage. An existing proxy on the same verified port passes. After release, check twice to confirm the probe did not keep the socket. The test also simulates denied socket access and an unavailable interpreter.

WORK-20261224-07 · Cloud Linux amd64. The old preflight accepted the occupied address. The updated script passed six groups under the system shell and again with the test driver in Bash POSIX mode. The separate `test/preview-host.sh` suite passed 22 simulated checks. No images, services or production resources were used.

## Keep the running port on reinstall

After opening a new shell, run `./install.sh --status` and check the proxy binding. If the preview already runs on 18443, restore that setting before retrying.

```sh
export RELAYMILL_LOCAL_PORT=18443
./install.sh --check
./install.sh --local
```

Both checks read the running project's Docker port mapping. A different requested port stops the command with the current value to export. If Docker cannot identify a single loopback binding, inspect the project before retrying. An explicit `./install.sh --stop` still works. To move the listener deliberately, save changes, stop the preview, choose a free port and use that setting for all subsequent commands. A stopped project has no running binding to compare. The installer cannot reserve the desired port.

Use `test/preview-check.sh` to reproduce a forgotten or changed port and ambiguous binding without starting services. The [packaged test](#test-the-archive-on-a-disposable-docker-engine) also attempts the wrong port during a live run. The same three containers, key digest and original HTTPS 200 must survive both refusals before the ordinary reinstall. Use the matching test revision for older installers that lack this check.

## Resume an interrupted installation

Use the same checkout for start, status and stop. An absolute directory alias resolving to that checkout is accepted, including the macOS `/var` alias for `/private/var`. If another checkout owns the Compose project, return to the original directory to stop it. A relative, missing or conflicting owner path is rejected.

Retry `./install.sh --local` in the same directory after the first command exits. During the first database setup the installer keeps a private `.preparing` file. It reuses the original keys and removes the file after checking all four stores, before starting services. A failure after that point follows the normal reinstall checks. A legacy instance without this file must already have all four stores.

On reinstall a temporary container opens each database read-only before the installer stops existing services. It checks for migration history and the tables for the primary, queue, cache and cable roles. A missing, empty or misplaced file can otherwise cause Rails to prepare a new database. If a check fails, keep the original directory and keys, check the reported store and verify the matching backup. Do not create an empty file, add a preparation marker or run `db:prepare` manually. File and schema checks cannot establish that a database belongs to the expected backup or that no rows are missing.

Run `test/preview-check.sh` for the interrupted first prepare and the checks before shutdown. Run `bin/rails test test/preview_stores_test.rb` in isolated test storage for SQLite checks, including a live writer. The [disposable acceptance check](#repeat-the-acceptance-check) stops its own fixture, moves the primary aside, checks refusal with the file missing and with a cache database in its place, then restores the original primary before signing in again.

## Transfer a private Core preview

Use this workflow for a temporary, loopback-only trial with synthetic data. The archive includes the Core runtime and Caddy. It contains no instance keys or databases. The installer forces `RELAYMILL_PAUSE_DISPATCH=1` on the web and worker processes for this trial. Keep real credentials and personal data out of it. The [pause has limits](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery).

### On the build machine

Use a clean Core Git checkout, Ruby 4.0.10, Node 24 with npm, tar, curl, Docker with Compose and Buildx, and a local Linux engine. The default target is the engine platform. Select `linux/amd64` or `linux/arm64` explicitly for a cross-build. Use a builder with target emulation, the containerd image store and platform-aware inspect and save commands. Match the trial host's image store to the builder's. Classic Docker uses config IDs and supports native builds only. Mixing stores can change the IDs after import. Check both engines with `docker info --format '{{json .DriverStatus}}'` for `io.containerd.snapshotter`.

Ensure the intended Caddy image is available under `caddy:2-alpine` for the target. For example, on a new builder, run `docker pull --platform linux/amd64 caddy:2-alpine` for an x86-64 trial. Avoid replacing a shared builder's existing tag. Keep the output outside the checkout.

```sh
out=$(mktemp -d)
bin/package-preview --platform linux/amd64 "$out/core.tar.gz"
```

To repeat dependency installation without reusing BuildKit's build-step cache, use `bin/package-preview --no-cache "$out/core.tar.gz"` with a new output path. This requires no global cache cleanup. Existing base images and the local Caddy image may still be reused. Report package preparation, transfer, target import and first healthy startup separately.

The helper uses the committed files at HEAD. It reuses locally cached gem archives when available, fetches the remainder over HTTPS, verifies every selected SHA-256 against `Gemfile.lock` and fills an isolated npm cache for the target from `package-lock.json`. Both dependency installation steps inside BuildKit run with networking disabled. The builder still needs access to base images, Debian and the package registries. The regular source install keeps its online dependency path.

The archive contains two untagged images. The builder checks the exported IDs and both image configurations against the requested platform. On Docker Desktop 29.5.3 with the containerd store, an ARM64 builder produced an amd64 archive for a second Linux machine. The old build ID named a config that this engine could not export. Selecting the platform manifest from Buildx metadata and exporting Caddy by its parent ID with the same platform resolved the mismatch. An arm64 target and a classic-store retest remain open.

Record the printed Core revision, platform and SHA-256. Keep the digest in a trusted location separate from the transfer. The archive is private, includes software dependencies and embeds the application source inside the Core image. Do not put it in a website directory.

If npm exits successfully but omits a target-specific Rolldown or Lightning CSS binding, the helper checks the locked version and presence of a nonempty native file before starting Docker. It retries at most twice using the same isolated npm cache. A nonzero npm exit stops packaging immediately. If retries are exhausted, inspect the target platform and registry availability. Preserve both lockfiles. This check cannot prove that the module loads. The image still has to compile the production assets.

Run `test/preview-npm.sh` for six simulated cache outcomes without network access. On 2026-12-14 an amd64 build of Core `ed68384` failed during Vite compilation after a 24-package prefetch omitted the GNU x64 Rolldown binding. The next build with explicit optional dependencies and the preflight installed 25 packages and compiled the assets. A transient retry was exercised with the test double only.

### Rebuild with retained Linux dependencies

For a private preview on Linux amd64 with limited Docker storage, keep the original [native archive](#native-migration-correction--2026-12-16) and its independent digest. Use a clean Core checkout with that revision in its history. The helper accepts only this one archived build. A change to the runtime pin, dependency manifests, locks, Dockerfile or Docker context rules requires the full `bin/package-preview` path. This check does not qualify a fresh dependency install.

Use Python 3.11 or later, Git, tar, Ruby 4.0.10 with the locked bundle installed, and Node 24 with the locked Linux npm downloads already cached. Use a private temporary directory and a private output directory owned by the operator. Keep space for the extracted inputs and uncompressed Docker export. A memory-backed output directory is suitable for intermediate builds. Retain verified copies separately before ending the session. Loading and running the image still need free space on the Docker engine.

```sh
(
  set -eu
  umask 077
  bin/rebuild-preview "$BASE_ARCHIVE" "$OUT/first.tar.gz"
  bin/rebuild-preview "$BASE_ARCHIVE" "$OUT/second.tar.gz"
  python3 test/rebuild-preview.py "$OUT/first.tar.gz" "$OUT/second.tar.gz"
)
```

The helper verifies a private snapshot of the input. It retains the eight system and dependency layers through the bundle installation, plus the proxy. It replaces the previous app and all subsequent layers with a new application layer from the committed tree. The local build uses offline npm installation and a fresh Rails asset compilation. No registry, instance data, image tags or running service are needed for packaging. The output files must be new.

Check the independent archive digest before loading. Use the [disposable installation check](#test-the-archive-on-a-disposable-docker-engine) with the corresponding source version. Test the upgrade separately. The new image does not modify the old tag or migrate a running instance.

### Check the revision of a rebuilt preview

Check out the intended commit before comparing the two archives. The current verifier requires its exact `HEAD` and Linux amd64 in `REVISION`, the application before the retained proxy, and [all four built-in skills](ASSISTED_DRAFTS.md#use-the-four-built-in-skills) among the tracked runtime files. Two copies of the same earlier build cannot qualify a new commit. Preserve the independently obtained source revision, image IDs and archive digest.

On 2027-01-02, two separate offline exports of `6b4a5735df16616f9410ae6d3121380e9e8aaefe` used fresh private checkouts and separate copies of the cached dependencies. The [two-build procedure](#rebuild-with-retained-linux-dependencies) produced these results with the WORK-20270102-11 verifier.

| Item | Observed result |
|---|---|
| Each archive | 181,800,049 bytes, SHA-256 `62212f11c16746b4b1656783d491f30f550cf3672dc893e97b4a11ea1d7df50a` |
| Application | `sha256:100d163b90e705d3b1802c05708244d8c977052c215c25fe55a0ec052ace6192` |
| Proxy | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |
| Contents | 380 committed files, 23 generated files, installer, asset manifests and Docker and OCI digests verified |

To repeat this historical check, keep a copy of the updated verifier in the disposable checkout at the indicated commit. The verifier is outside the packaged runtime. With both archives unchanged, switch that checkout to the parent commit and repeat the comparison with the same verifier. Expect a revision refusal. This exercise reused the retained dependency layers and did not load or boot an image. The [release build](RELEASE.md#prepare-a-local-build-plan) requires separate evidence.

### Verify the review controls build

[Rebuild twice](#rebuild-with-retained-linux-dependencies) from the same clean revision and compare the following values before extracting the package. Compare the application and proxy separately. Keep the archive digest with your independent verification record.

| Item | Linux amd64 build checked on 2026-12-23 UTC |
|---|---|
| Core revision | `b5e3fc223c66165367d54d0ef9d7ac44ffd58109` |
| Archive SHA-256 | `be35c0fe42e08156f776a20181543decd0797b16ec38326085211536d3c766dd` |
| Archive bytes | 181768445 |
| Application image | `sha256:c27c7104e3c40a88adb22445b9a9dc946abf35bd4a07db177f9dff3cdfe336a0` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Both isolated builds used Ruby 4.0.10, Node v24.22.3 and the retained dependency archive with SHA-256 `0c6e6feaa76c505e5b199b7d804d26b1f0d42afcfc208a963c59181f0b42c8fb`. The offline check verified the installer, Docker and OCI digests, 357 committed files and 23 generated public files, including the asset manifests. Both archives matched byte for byte. A separate reconstruction from the saved delta matched the archive digest. These results cover build integrity only. Verify [the controls](../../RE_ENTRY.md#check-the-review-controls) and [installation](#test-the-archive-on-a-disposable-docker-engine) separately.

### Verify the reference panel build

[Rebuild twice](#rebuild-with-retained-linux-dependencies) at the revision below and compare the archive and both image IDs before loading the images. Use the [offline reference check](ASSISTED_DRAFTS.md#check-the-ids-in-the-offline-image) from the checkout containing WORK-20261223-02.

| Item | Linux amd64 build checked on 2026-12-23 UTC |
|---|---|
| Core revision | `fb06b663a68ff4a66bdf89539de5c1013b5a99cc` |
| Archive SHA-256 | `127ff15b977d7658111b0d0c66c15fa0d29b4e7871302586cf647152ce6c2407` |
| Application image | `sha256:5f3e779b5ff88e2d76b5358d31f58d6f6a07c647b050e8f53db259ae79d1d494` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

The archives matched byte for byte. The verifier checked 324 committed files, 23 generated files, the installer, Docker and OCI digests and both asset manifests. The local Compose configuration kept web and worker paused for all four shell settings. Two isolated boots passed the English and Chinese submission and scheduling checks, including revocation. These runs reused the verified dependency layers. They cover the application image only. The proxy and an installed instance were not started.

### Check the connection instructions after a restart

[Rebuild the kit twice](#rebuild-with-retained-linux-dependencies) on Linux amd64 and [verify the two archives](#check-the-compiled-files-before-opening-an-offline-preview). The following values identify the build checked on 2026-12-22 UTC.

| Item | Value |
|---|---|
| Core revision | `f97d993148dae51131a01210ae48f5f78c4dd313` |
| Archive SHA-256 | `8bf3ec455f00669f4597032a3c9018a447bb647d5003e5ffc1271fa1c73bcc0b` |
| Application image | `sha256:a73f64bd1e148b87150cf56368abcc62499b8d5874f42b0934356882559cf735` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

1. Use a disposable extraction with its own data and a free loopback port. Leave dispatch paused and OAuth disabled. Sign in with a synthetic operator and check the [connection instructions](ASSISTED_DRAFTS.md#choose-how-to-connect) in **MCP access**. The page should explain that OAuth is off. No personal token is required for this check.
2. Save a synthetic contact. Stop and reopen the same directory on the same port. Sign in again, check the contact, confirm that setup has closed and repeat the access check. Stop the preview.

WORK-20261222-03 passed both visits on loopback HTTPS. The two archives matched byte for byte. The verifier checked 322 committed files and 23 generated files. Compared with [the previous build](#check-the-compiled-files-before-opening-an-offline-preview), only the access helper, token page and translations changed in the application layer. Installer files, the proxy, eight dependency layers and the Vite and Propshaft outputs matched. This check covers the disabled state. It does not certify a production identity provider or desktop client.

### Check the compiled files before opening an offline preview

Follow [the two-build procedure](#rebuild-with-retained-linux-dependencies) and run `python3 test/rebuild-preview.py "$OUT/first.tar.gz" "$OUT/second.tar.gz"` from a checkout containing WORK-20261221-06. Use two independent builds from the same committed revision. Check the expected revision and archive digest separately before loading an image.

The verifier now reads both asset manifests inside the packaged application layer. It requires the application entry, both layout stylesheets, a nonempty file for each listed asset and a manifest record for each static or dynamic import. If a check fails, keep the working instance paused and retain its original files. Repeat the build from the pinned inputs. Copying a script from a different release can leave the manifest pointing to a missing file.

| Item | Linux amd64 check on 2026-12-21 UTC |
|---|---|
| Core revision | `88e660bb0816e5adadfd21f2e9104c9b4f5d5b26` |
| Archive SHA-256 | `edfc7cab416f06ac609bc334ac3de777a88295a9f506197ec71e164c8c3212e6` |
| Application image | `sha256:20edb0d1d7fe795d61983007128dc25043035cdf710fe7b6523a26391f798719` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

The original verifier accepted four synthetic layers that each omitted one output. The updated verifier refused all four. Regression checks also covered zero-byte files, missing import records and missing layout or application entries. Two independent builds matched byte for byte. Two reconstructed copies matched the same recorded digest and passed the updated verifier.

Compared with [the earlier image](#check-cache-policy-with-an-approved-schedule), both layers contained 322 committed files and 23 generated files. The installer, proxy and first eight layers were identical. The three changed source files were the consent form, its translations and the workspace selection controller. The Vite manifest, entry script and source map changed with them.

Run `./install.sh --check` in the extracted kit and use the [guide and schedule checks](#check-cache-policy-with-an-approved-schedule) with this application image ID. Preflight left no storage directory. The guide reopened in both languages. Under both dispatch holds the access list and guide prohibited storage, both withdrawal scopes were checked in each direction and a waiting claim remained distinct from an unconfirmed attempt. These checks used disconnected containers and local synthetic stores. They do not cover public HTTPS or real delivery.

### Check cache policy with an approved schedule

[Rebuild the offline kit twice](#rebuild-with-retained-linux-dependencies). Check both archives and image IDs against the independent values below before loading the images into a local Docker engine. Extract the kit in a private directory and run `./install.sh --check`. From a source checkout containing WORK-20261221-04, set `APP_IMAGE_ID` to the full application image ID and run the following.

```sh
ruby test/upgrade/packaged_guide.rb "$APP_IMAGE_ID"
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --scope-review
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --delivery-review
```

| Item | Linux amd64 build tested on 2026-12-21 |
|---|---|
| Core revision | `61213ce317abaab202e6ed058a47bc05fc5bf014` |
| Archive SHA-256 | `589185daeb335c72a0932a20d7c15ee4c816ee4d8f3ebe1be3a35c30ab763ccb` |
| Application image | `sha256:ad27fde7a34f71ba3f334effa00ada067a71e62599b2d808ca898925f8cee873` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Both archives matched. Checks covered 322 committed files, 23 generated files, Docker and OCI records, local preflight and Compose pause settings. Compared with `cf27c56e3521c17c85d3a4bd0463e21ec94ebcbd`, the installer, proxy and first eight layers were identical. The only changed application file was the access list controller. With that older image, the stricter scope check stopped at `guide or access list allowed storage`. Treat this as a failed storage check even when navigation works.

The updated image passed all three commands using temporary stores and disconnected containers. Two synthetic accounts kept their languages on reopen. A viewer with approval rights checked the same scheduled broadcast in both languages. The guide and personal access list both returned `Cache-Control: no-store`. Under restore review the viewer followed the link back to the same schedule in the account language. Signing out left no session or grant.

The schedule checks ran separately under operator pause and restore review. They compared contact and address withdrawals in both directions and distinguished a waiting claim from an unconfirmed attempt after restart. Keep dispatch paused while reviewing an unconfirmed result. These checks did not contact a provider or move data to another host.

### Verify the guide language after reopening the image

[Build twice with the retained dependencies](#rebuild-with-retained-linux-dependencies) from the revision below. Compare both archives with the recorded digest before loading either. Use a local Linux amd64 Docker engine. In the extracted directory, run `./install.sh --check`. In a Core checkout containing WORK-20261221-03, run the probe with the full application image ID.

```sh
ruby test/upgrade/packaged_guide.rb "$APP_IMAGE_ID"
```

| Item | Private build tested on 2026-12-21 |
|---|---|
| Core revision | `5198a87e4f35ad25e24d6f5095556fae10159593` |
| Archive SHA-256 | `b6e3edccd477fb6c43393cdd6d26ffffeba2efedcc87bd3e2b15ad3b5c91af30` |
| Application image | `sha256:9ba2da1704358bb720d82402b259303d1f3cafe0fdbb08d2e474696f0068f580` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Both archives matched byte for byte. The checks covered 322 committed files, 23 generated files, the installer, the Docker and OCI records and the Compose pause settings. Compared with `cf27c56e3521c17c85d3a4bd0463e21ec94ebcbd`, the installer, proxy and first eight layers matched. The only application file that changed was `app/controllers/mcp_tokens_controller.rb`.

The same probe stopped at reopen on the previous image. [Separate HTTP checks](UPGRADE_DRILL.md#check-cache-control-on-the-access-page) confirmed the different access list policy. On this image the guide and access list both returned `no-store`.

The disconnected probe uses two synthetic accounts and temporary stores. It first checks the guide under operator pause. A fresh Rails process reopens the same stores under restore review with the operator pause switch unset. Each account can read the guide in the other language. The access page and the link back to schedules use the account language. Both accounts keep their preferences and the grant list and job queue stay empty. For delivery reports and keyboard navigation, use the [separate browser check](UPGRADE_DRILL.md#check-the-language-before-leaving-the-guide). This run used local stores without importing a backup or contacting a delivery provider. A separate source regression at the same revision passed 482 tests and 10526 assertions with seed `26481`.

### Check restored navigation and withdrawals in the offline image

For the historical navigation check below, use the test scripts at `61213ce317abaab202e6ed058a47bc05fc5bf014`. [The later scope check](#check-cache-policy-with-an-approved-schedule) also requires the storage policy and temporary language hint. Its result must be recorded separately.

[Rebuild twice](#rebuild-with-retained-linux-dependencies) on Linux amd64. Verify the digest for this revision before unpacking the archive into a private directory. Both builds on 2026-12-20 produced identical archives. The installer, Docker and OCI metadata, 322 committed files and 23 generated public files passed the comparison.

| Item | Private build |
|---|---|
| Core revision | `c569aa8693d4511e1f2039a3128254d069d568a3` |
| Archive SHA-256 | `f4ce518817a7d3a9d627fd4a52ff7a817d9efc40e5500cf2238d4c6855e494eb` |
| Application image | `sha256:051dabe3e1e14bdb1530766f717d5145a90b61e7cf917fde34e4aa8b6aeebc2b` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified images on the local Docker engine. Run `./install.sh --check` from the extracted kit before initialization. In a checkout containing WORK-20261220-07, set `APP_IMAGE_ID` to the complete application image ID above. Run both checks without any existing data.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --scope-review
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --delivery-review
```

Each command runs once per hold in separate containers with no network or host data. In the first check a viewer signs in without personal tokens. The same approved broadcast remains visible in English and Chinese under either hold. Only [restore review](UPGRADE_DRILL.md#review-access-and-outstanding-work-together) adds the access warning and the link back to the schedule. The viewer signs out before any comparison.

The packaged tool checks [withdrawal scopes in both directions](UPGRADE_DRILL.md#compare-withdrawal-scopes-after-replay). Revoking tracking changes no withdrawal target. Withdrawing from a topic twice leaves one address and one contact decision on the later copy. Reversing the inputs reverses the counts. Both files retain their original digests. Only the synthetic fixture resumes the schedule, suppresses the first reader and leaves one unsubmitted claim with no attempt. The separate delivery check retains one unconfirmed attempt after a restart.

All four checks passed. The [local installation exercise](#verify-the-paused-local-kit) used a fresh loopback project and the same archive. Its three health checks returned 200 after 225, 266 and 321 seconds. Web and worker stayed paused. Both browser visits verified the local certificate. The original stores survived restart, a missing or substituted primary prevented startup and no message was sent. The temporary service and data were removed. These times measure local health checks with preloaded images. A clean host installation and public HTTPS remain unverified.

### Verify the paused local kit

[Build twice](#rebuild-with-retained-linux-dependencies) from the revision below. Check the digest before unpacking into a fresh private directory. Run `test/preview-dispatch.sh` in the source checkout. To check the packaged Compose file, copy that test into a new `test` directory at the root of the unpacked kit and run it there too. Load the verified images into an idle test engine and run `./install.sh --check` from the kit.

| Item | Linux amd64 · 2026-12-20 |
|---|---|
| Core revision | `6bb87c24d66815d4ef485b8cbc128e34fcff58fa` |
| Archive SHA-256 | `d1e6b11de2251d2faed5d141d3413eec89e4b44099798db5fcbb1487aa9bbaa4` |
| Application image | `sha256:e91a4b9b31e4a434d14cd47d38d7ffd6a8f2a8a9674a5a8d44a5aa26f7cd090a` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

WORK-20261220-04 · The two builds matched byte for byte. Verification covered 322 committed files, 23 generated files, both image formats and the installer. The extracted Compose file kept web and worker paused in all four environment cases. The read-only preflight matched both loaded image IDs without creating preview storage or starting a service.

Run the [three stopped-copy comparisons](#distinguish-tracking-revocation-from-a-topic-withdrawal) with this application image ID. All six disconnected checks passed. They covered the operator pause and recovery review separately.

For the [live restart check](#check-the-local-dispatch-pause), run `test/packaged-preview.sh "$ARCHIVE" "$SHA256"` on an isolated Docker engine with no previous preview or project volumes. The first installation attempt stopped at a test wrapper project name mismatch before creating storage. After correcting the wrapper, the installer ran from a fresh extraction with the same digest. This run used an isolated Compose project name and the same `test/local-preview.sh` driver. With a shell setting of zero, web and worker both reported a pause on first start and after reopening. Chromium read the original encrypted contact on the second sign-in. Bootstrap stayed closed. No deliveries were created.

The three local HTTPS checks returned 200 after 193, 191 and 237 seconds for first start, reinstall and reopening. These times exclude image loading and browser setup. Port and storage errors kept the running preview intact. A missing or substituted primary stopped preparation. The disposable project was removed and the Docker inventory matched the original. A clean VPS and public HTTPS still require separate checks.

### Distinguish tracking revocation from a topic withdrawal

[Rebuild twice with the pinned dependencies](#rebuild-with-retained-linux-dependencies) on Linux amd64. The two private builds on 2026-12-20 matched byte for byte. The comparison verified the installer, Docker and OCI digests, 322 committed files and 23 generated public files.

| Item | Private build |
|---|---|
| Core revision | `1cb5c60597e2f9bc8a163e07a635c728899b9159` |
| Archive SHA-256 | `dedf8918f486df8e0d2cad13ac712af5837946f7072e2af0c7a4cd2e4c7184c1` |
| Application image | `sha256:70749d7de268268fc45cd1691360399e88109df90401512dc27e27eb41f7c824` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified archive on a local engine. From a checkout containing WORK-20261220-02, use the application image ID above for `APP_IMAGE_ID`. Each command runs with networking disabled and no mounted data.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --consent-review
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --withdrawal-review
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --delivery-review
```

The first command stops a scheduled broadcast before the first claim. The second reader withdraws tracking permission twice. The [consent check](UPGRADE_DRILL.md#compare-recipient-consent-after-a-snapshot) reports one changed decision and holds the switch. A withdrawals-only check still returns 0. The first reader then opts out of the topic twice. The image detects one address and one contact withdrawal. Each comparison preserves both stopped snapshots.

Both hold settings passed. Only the disposable fixture resumes the schedule. It skips the first reader and records a pending claim for the second, whose separate topic permission remains. Tracking stays revoked. No attempt or queued job appears. The independent withdrawal and interrupted attempt checks also passed. A Cloud interruption stopped the first withdrawal run after one hold. The repeated check completed both holds on the same verified image. Keep real restores paused and reconcile the source cutoff separately.

### Check for a withdrawal before the first delivery

A pending broadcast can have identical delivery history on two copies even after a reader unsubscribes. Before switching, [include suppressions in the comparison](UPGRADE_DRILL.md#compare-withdrawals-and-address-blocks) and keep dispatch paused while you reconcile any missing withdrawals.

[Rebuild twice](#rebuild-with-retained-linux-dependencies) at the revision below. Both private Linux amd64 builds on 2026-12-19 matched byte for byte. The installer, 322 committed runtime files, 23 generated public files and the Docker and OCI digests passed verification. The rebuild refused a changed dependency input, the wrong base and an existing output.

| Item | Private build |
|---|---|
| Core revision | `e2bf07c8282b54f638ce127d113c9d353c94d548` |
| Archive SHA-256 | `bc33b725d5994351d83950e9fa303d6f0789f71c59cf74d327a851caeacf837f` |
| Application image | `sha256:57e544ecb5f74523b5d3fcd2eb18c55986e849a3de43d4ba526ac917bf9b94da` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified application image locally. From a checkout containing WORK-20261219-22, set `APP_IMAGE_ID` to the full application image ID and run the following checks. They use synthetic stores with networking disabled, a read-only root and no host installation mounted.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID"
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --withdrawal-review
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --delivery-review
```

The middle command takes a standalone snapshot after the schedule stops, records the same topic withdrawal twice in another process, then takes a second snapshot after that process exits. The image's `--delivery-review` alone returned 0. Adding `--explain-updates --include-suppressions` returned 1 for one address withdrawal and one contact withdrawal missing from the older copy. Neither was counted as an update to an existing row. Both copies retained their checksums.

Dispatch pause and restore review both passed. On reopening only the synthetic fixture, the withdrawn reader was skipped, one other claim remained and no attempt was made. The separate [interrupted submission check](#compare-delivery-history-inside-a-disconnected-image) still detected an unconfirmed attempt. No provider was contacted. The temporary containers were removed and image and volume inventories returned to their original state. This does not qualify a live cutover.

### Compare delivery history inside a disconnected image

Use a clean checkout of the revision below for [both independent builds](#rebuild-with-retained-linux-dependencies). On 2026-12-19 both Linux amd64 builds produced identical archives. The installer, 321 committed runtime files, 23 generated public files and Docker and OCI digests matched. Changed dependency inputs, an incorrect base archive and a pre-existing output were refused.

| Item | Private build |
|---|---|
| Core revision | `0267f6f54b622658e7cdc6a97b4a84fc9a70de82` |
| Archive SHA-256 | `c64d84dbfd369d09037201dfa4a7ffb5e5b8a7780ff27f5e3450ff60d6646387` |
| Application image | `sha256:65bd24d2acf3993f82a68a8a070f35c136c5bc3d6ac4437d8f9d7fcb74def2f9` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified application image locally. Run these checks from a source checkout containing WORK-20261219-16. Set `APP_IMAGE_ID` to the full application image ID. Both commands run with networking disabled, a read-only root and temporary stores. No installation directory is mounted.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID"
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --delivery-review
```

The second mode includes the [submission hold](#reopen-an-uncertain-attempt-without-replaying-it). It also captures two standalone primary snapshots after the respective processes exit. The first records a claim after an interrupted insert. The second records one unconfirmed attempt after commit and restart. The comparison command comes from the application image.

Both dispatch pause and restore review passed. The waiting schedule and access comparison returned 0. The [delivery comparison](UPGRADE_DRILL.md#compare-started-email-before-switching) returned 1 for one changed delivery, one additional attempt and no receipt difference. The older copy had one waiting claim and the newer copy had one unconfirmed result. Both snapshots retained their checksums. No provider submission, retry or job was created. All disposable containers were removed and the original image and volume inventories matched. This verifies the comparison inside that image only. The stopped copies still require operator review.

### Reopen an uncertain attempt without replaying it

[Rebuild twice](#rebuild-with-retained-linux-dependencies) and check both archives on Linux amd64. The following private build produced identical bytes on 2026-12-19. The installer, 320 committed files, 23 generated assets and Docker and OCI digests matched. Reconstructing the archive from the retained local base also matched.

| Item | Verified build |
|---|---|
| Core revision | `8071ac20555dcd18df89a69fb43b73ccbc9cdc5c` |
| Archive SHA-256 | `ecb81ff5ce6d13a884f0c018c12002a26f7d3e1a9ac3b7a4ab23859708449fe6` |
| Application image | `sha256:26d4a5c6b1dcc89ccb19fd487e7c667828f3e879fc723328ecc6e31e554f1784` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified images locally and use the checkout containing WORK-20261219-10. Supply the full application image ID. The [original check](#reopen-a-held-schedule-in-the-application-image) and the extended check both use disposable containers with a read-only root, no network and no host mounts.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID"
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID" --submission
```

The second command starts five Rails processes in sequence for each hold. One container exercises dispatch pause and another exercises restore review. Each keeps four temporary SQLite stores and a synthetic sender. The test replaces the sender call with a failure so any submission stops the run.

1. Start the hold during the audience check. Record a withdrawal and restart. Check one suppression and one pending marketing claim.
2. Trigger the hold again at the attempt insert. Confirm the transaction rolls back. Reopen the pending claim in a new process and trigger the hold after commit instead.
3. Reopen once more. Verify the single `unknown` attempt is unchanged after two scans with the test hold lifted. Require no retries, no queued work and no sender call.

Both commands passed for both holds. This checks the [claim and submission boundaries](SES_QUALIFICATION.md#hold-a-message-while-recording-the-attempt) across restarts. A hold cannot recall an in-flight submission. Verify settings on all workers before operating a real instance.

### Reopen a held schedule in the application image

Repeat the [private rebuild](#rebuild-with-retained-linux-dependencies) on Linux amd64. On 2026-12-19 two builds from the revision below produced identical bytes. Both matched the committed installer, 320 runtime files, 23 generated assets and the Docker and OCI digests. An independent restore after the build session reconnected matched the archive and image IDs again.

| Item | Verified build |
|---|---|
| Core revision | `8809a2ec541b9d1e9a1ebdb77c512f91a724eaa1` |
| Archive SHA-256 | `d88d1287685db74ef3e660ea82caea20055652b4a72e8a78b79c50697fe1de2b` |
| Application image | `sha256:79d16b6e6d893448d78a79c6595fc3d410ff3bd197a16ad5817b0f8c7412863f` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Load the verified images into a local Docker engine. From the checkout containing WORK-20261219-08, supply the full **application** image ID to the following command.

```sh
ruby test/upgrade/packaged_schedule.rb "$APP_IMAGE_ID"
```

The check runs two disposable containers with networking disabled and a read-only root. The four SQLite stores, synthetic configuration and logs are kept in memory. It mounts no host directory. Each container starts two separate Rails processes on its own stores.

1. The first process schedules a two-person broadcast. During the permission lookup the first container sets dispatch pause and the second sets restore review. The schedule must stay pending with no delivery rows. One reader then opts out.
2. The next process starts paused. After verifying that the schedule is still pending, it clears the test pause within that process and scans twice. Expect one suppression for the withdrawn reader, one pending claim and no attempts or queued jobs.

Both checks passed. This exercises [permission checks before claiming](SES_QUALIFICATION.md#hold-a-due-schedule-during-the-audience-check) and persists an opt-out across boots. It does not measure how quickly a setting reaches other workers. No worker or email provider is needed.

### Verify the offline access comparison

The [two private rebuilds](#rebuild-with-retained-linux-dependencies) on Linux amd64 used the same retained dependency layers. Verify the following values independently before loading the images. This check covers the application image only.

| Item | 2026-12-19 |
|---|---|
| Core revision | `a27749252c440fcc9f55bf51ea5dab259a8527e2` |
| Archive SHA-256 | `8acf68acdf58849814edeb6c24bc552a56d4c063afaa368adb7e0de23b245c0c` |
| Application image | `sha256:3078768f3299a16472e5f7a1bc5099b84efec0952cd1fb1a66d3e61b93924c54` |
| Proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Run the [offline command](UPGRADE_DRILL.md#run-the-comparison-in-an-offline-image) with a read-only directory on an isolated Linux host. Use synthetic standalone primary snapshots from one paused test instance. Run the source command on the same valid pairs. Check the five cases separately.

| Case | Expected result |
|---|---|
| A user signed out after the backup | Exit 1. The review copy still contains one session. |
| The source demoted a member and revoked application access, the linked token and a pending code | Exit 1. Four tables each show one changed row. One approved schedule remains on both sides. |
| Two copies after those decisions | Exit 0. The approved schedule is still waiting. Keep dispatch paused. |
| The reviewer then withdrew approval on the source | Exit 1. One broadcast waits only on the older copy. |
| Invalid input | Exit 2 with no counts. Use the same file twice on the host and a disposable copy with a WAL sidecar in the image. |

The two archives were byte-identical. The check matched 320 committed files and 23 generated assets, installer files and Docker and OCI metadata. Wrong input, an existing output and changes to locked dependencies were refused. All five outputs and error streams agreed across the checkout and offline image. The inputs were unchanged. The original container, image and volume inventory was restored. Only the private snapshot directory was mounted. Review late events, pending work and actual access separately before any switch.

### Check npm inputs before packaging

Run `test/preview-npm.sh`. In addition to the six cache scenarios, seven simulated lockfile failures must stop before npm runs. The final lines count entries for the application, the email template compiler and the message verifier. The packaging command reads all three pairs of manifests and version 3 lockfiles from the committed archive before fetching dependencies. It checks direct declarations, installation paths, versioned public npm archive URLs and the format of each SHA-512 digest. Optional packages for other platforms are included. A new registry or package layout needs a corresponding review of the helper.

Only the application dependencies are installed in the image build. To verify the tools, use a disposable copy of the same commit and Node 24.21.0. Run `npm ci --engine-strict --ignore-scripts --no-audit --no-fund --include=dev --include=optional` and `npm ls --all` separately at the root, in `scripts/email-template` and in `tools/verify-message`. Add `--offline` to reproduce with a populated cache. Preserve the original lockfiles. Run `node scripts/email-template/build.mjs` from the root and compare `app/email_templates/studio_letter.html` byte for byte with its committed copy. Run `node --test tools/verify-message/test.mjs` with the adjacent `bin/check-one-click-headers` in place. All five synthetic signature tests must pass.

These checks validate lock structure and locally installed packages. They cannot establish the safety of a dependency or the contents of an unfetched platform archive. Review advisories and the exact target images separately before a release.

### Check the shared Linux host before first transfer

Use the source-only `bin/check-preview-host` on the approved Linux trial host. It uses the current account, a local Docker Unix socket and the Linux `ss` tool. Pick an existing private parent directory. The default port and target platform are 18443 and linux/amd64. Match the platform argument to the archive. For example, after confirming the host and directory independently, replace the alias and path below.

```sh
ssh -T VPS_ALIAS 'sh -s -- 18443 /approved/parent linux/amd64' < bin/check-preview-host
```

| Exit | Action |
|---|---|
| 0 | No selected conflict observed. Review memory, CPU, trial and Docker storage, existing service health, site ownership and available capacity before proceeding. |
| 1 | Review conflicts, including a filesystem with no free space. Leave existing containers, networks and volumes in place. A previous trial retains volumes after stopping. Only reinstall from its original directory once ownership is confirmed. |
| 2 | Incomplete check. Verify the requested path, local Docker access and required commands. If the Docker root is hidden or unreadable, check its filesystem on the engine host. Keep any earlier warnings in view. |

The check never installs software, loads images, contacts a remote Docker engine, reserves the port or removes existing resources. Recheck the port and the existing site's health at install time. Use `test/preview-host.sh` for synthetic host states. The ARM64 branch has simulated coverage only.

#### Read both storage figures before transfer

The two KiB readings cover the trial directory and the path reported by the local Docker engine. They can refer to the same filesystem. Never add them. Confirm the engine uses that path in the same mount namespace. Check any separate containerd storage, volume mounts and quotas independently.

Allow for the compressed kit, extracted files and backups on the trial filesystem. Budget separately for image layers, runtime copies and simultaneous containers on the engine filesystem. VFS uses full copies. When both paths share a filesystem, compare the combined peak requirement with the available space once. The probe takes a snapshot and makes no space reservation. A positive reading alone cannot establish that an installation will fit.

WORK-20261226-08 · Run `test/preview-host.sh` and `test/preview-check.sh` with local command doubles. The earlier probe failed the new two-path assertion. The updated scripts passed 33 host cases and eight installer groups under both Dash and Bash. Cases include separate free-space readings, full filesystems, inaccessible paths, malformed output and VFS. On Cloud Linux amd64 the source probe identified VFS, reported existing volumes and exited 2 because the Docker root was hidden. No transfer, installation or VPS check took place.

### On the trial machine

Reserve an empty private directory, a free loopback port and the `relaymill-local` Compose project. Check free disk space for the compressed archive, extracted files, Docker layers and instance storage. Use Docker with Compose, tar, OpenSSL and curl. Verify that the Docker context is local and the archive digest matches the builder's trusted record **before** extracting or loading images. Compare the second line of `REVISION` with the engine platform and confirm the intended revision before import.

```sh
sha256sum core.tar.gz
trial=$(mktemp -d)
tar -xzf core.tar.gz -C "$trial"
cd "$trial"
cat REVISION
docker version --format '{{.Server.Os}}/{{.Server.Arch}}'
```

The following steps import the two images by ID without assigning names to them. The installer checks both IDs and platforms before creating keys or stopping services. The archive has no Dockerfile. Keep the image list, installer and Compose files together.

```sh
docker image load --input images.tar
export RELAYMILL_LOCAL_PORT=18443
./install.sh --check
./install.sh --local
./install.sh --status
```

Follow the bootstrap and reinstall steps above. Reinstall in the same directory with the same port. Stop with `./install.sh --stop`, which retains the images, data and keys. Check any existing sites again. Do not prune shared Docker resources. Review local test data retention separately.

### Check a remote loopback trial from a browser

Use a trusted SSH configuration for a synthetic instance on the approved host. Run `./install.sh --local` there with the reserved port. From the client, keep `ssh -NT -o ExitOnForwardFailure=yes -L 127.0.0.1:28443:127.0.0.1:18443 VPS_ALIAS` open in a dedicated terminal. Use a fresh private client directory with the Core checkout's local Playwright installation. Replace `VPS_ALIAS` and `/approved/trial` in these examples. Start in the Core checkout.

```sh
set -eu
umask 077
core=$PWD
client=$(mktemp -d)
cd "$client"
mkdir -p storage/local-preview
export RELAYMILL_LOCAL_PORT=28443
remote_check() {
  ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes VPS_ALIAS "cd /approved/trial/storage/local-preview && $1"
}
remote_check 'test "$(stat -c %a instance.keys)" = 600 && cat root.crt' > storage/local-preview/root.crt
remote_check 'test "$(stat -c %a bootstrap)" = 600 && cat bootstrap' |
  node "$core/test/local-preview.mjs" --initialize --forwarded
```

Keep the bootstrap pipe private. Do not use shell tracing or copy the instance keys. After reinstalling from the same directory, check the key fingerprint on the host, confirm the bootstrap file is gone and reuse the client shell and pinned CA.

```sh
remote_check 'test "$(stat -c %a instance.keys)" = 600 && test ! -e bootstrap'
node "$core/test/local-preview.mjs" --resume --forwarded
```

Check the worker and scheduler, queue, delivery history and existing sites on the server separately. Stop the trial, close the dedicated tunnel and dispose of the private client directory including its synthetic password.

### Live port and reinstall trial · 2026-12-15

The [disposable archive test](#test-the-archive-on-a-disposable-docker-engine) ran on local Linux ARM64 Docker 29.5.3 with Compose 5.1.4. Core `be02d24` produced archive SHA-256 `e7e36c1a51941463dadada08779f1825cae4c70969a3723d726b22f7a1a59d55`. The first start, repeat start and start after a stop reached CA-verified HTTPS 200 in 4, 4 and 3 seconds respectively. Timings exclude packaging, image import and operator setup.

With the first instance running on a nondefault port, both `--check` and `--local` attempted the default setting. Each stopped before replacement and reported the active port. All three container IDs, the instance key digest and the original HTTPS 200 survived each refusal. The subsequent same-port reinstall and stop/start succeeded. A missing primary and a cache file substituted for the primary both failed before preparation. The original primary was restored before the final start.

The browser resumed the same workspace with its encrypted synthetic contact and closed bootstrap. Worker and scheduler were present with dispatch paused and zero deliveries. The trial containers, networks and both volumes were removed. This covers a local loopback trial only. A fresh reference VPS and publicly trusted HTTPS remain open.

### Shared Linux trial · 2026-12-14

The ARM64 builder packaged committed Core `14da2b5` with the cross-platform helper under development. The trial archive had 180,814,401 bytes and SHA-256 `8afcc50ca76958d50706496a306ee9f97dd9bb01aab95cc99b09c22c0b2cc339` on both machines. On a shared Ubuntu 26.04.1 amd64 host with four CPUs, about 7.6 GiB of RAM, Docker 29.10.1 and Compose 5.8.1, the two image IDs were absent before import. Transfer took 48 seconds, import 8 seconds. The first install reached a CA-verified HTTPS 200 in 11 seconds and reinstall in 10 seconds, excluding build, transfer, import and operator setup.

Only the loopback proxy was published. Web and worker ran with dispatch paused on the internal network. Reinstall preserved the mode-0600 key file and its digest. A separate web and worker restart also passed. The four SQLite stores passed integrity and foreign key checks. The browser verified the same workspace and encrypted contact after login, a working Stimulus control and closed bootstrap. The worker and scheduler were registered, with zero deliveries, attempts and receipts. The trial services, networks and two volumes were removed. Existing web service health was unchanged.

This trial used an existing Docker host, a local CA and synthetic data. A clean reference VPS, public DNS, publicly trusted HTTPS and production cutover remain unverified.

### Test the archive on a disposable Docker engine

With the Core checkout's npm packages and Playwright Chromium available, run `RELAYMILL_LOCAL_PORT=18443 test/packaged-preview.sh PATH_TO_ARCHIVE EXPECTED_SHA256`. The check prints the temporary directory and leaves it private for inspection. It verifies the digest, loads the images, runs the normal synthetic acceptance check without a Dockerfile, checks the three containers' image IDs and both pause settings, then stops the project. Record transfer and import times separately from startup.

## Repeat the acceptance check

To cover a directory alias, set `TMPDIR` to an absolute alias of a private disposable directory and run `RELAYMILL_LOCAL_PORT=18443 test/packaged-preview.sh PATH_TO_ARCHIVE EXPECTED_SHA256` with a free loopback port. Use an unused Compose project as described above. The test stops the disposable instance, moves its primary aside and tries a restart with the file missing, then with the cache in its place. Both attempts must stop before database preparation. Only the original primary should reopen the workspace. Never perform these file changes on an operator's installation.

On 2026-12-15 the Linux ARM64 package built from `8dc0370` passed through the macOS `/tmp` alias. After image import, the first and repeat starts reached a trusted local HTTPS 200 in 4 seconds each. After both refusal checks and restoration of the original primary, the next start took 3 seconds. A fresh login showed the encrypted contact, bootstrap stayed closed, the worker and scheduler ran and deliveries stayed at zero. The [upgrade drill](UPGRADE_DRILL.md) with the same image preserved two withdrawals after rollback with no queued jobs. These timings exclude package preparation and import. The five-minute public HTTPS target on a fresh reference VPS remains open.

Run `test/preview-check.sh` to exercise the read-only checks, conflicting Docker settings and failed ownership queries without a live daemon.

In a fresh checkout with no local instance, install the locked npm packages and Playwright Chromium, then run `test/local-preview.sh`. The script consumes the one-time setup credential and creates a synthetic operator. It checks missing and wrong keys, first setup, the workspace, a Stimulus control, the encrypted contact, fresh login after a rebuild, a closed bootstrap page, a running worker and scheduler, and zero deliveries. It stops the containers and retains the disposable test files under the ignored preview directory. The Node HTTPS check verifies the local CA. The isolated Chromium test context allows the local certificate without installing it system-wide.

On 2026-12-13 the local run used Docker Engine 29.5.3, Compose 5.1.4, Ruby 4.0.10 on Linux ARM64 and Caddy 2.11.9. With base images and dependency layers cached, the script reached its first verified HTTPS 200 in 5 seconds with empty application storage and 4 seconds on repeat. Timing ends before operator creation. The initial build needed an explicit npx executable. The separate proxy network and Unix socket allowed the loopback port to work while keeping Rails on an internal network. A cold VPS install, a public certificate, external mail and hosted AI remain unmeasured.

## Grant identification build · 2026-12-18

Run the [retained dependency rebuild](#rebuild-with-retained-linux-dependencies) twice from a clean checkout at `f8d91efa1a871b3a7e9cd99864027b7015e3dd50`. Check the two archives with `python3 test/rebuild-preview.py "$FIRST" "$SECOND"` and compare both files byte for byte.

| Linux amd64 input | Verified value |
|---|---|
| Preview archive SHA-256 | `f4a7a2309c60bc105f60b610d529b4cc3b4a467ddd389f256e5ef0dea9655e24` |
| Application image | `sha256:cb1fbd957b2976250b7b95f18939655f896aad36bc9a5ce864e3531629a0c0ca` |
| Local proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Two independent Cloud builds matched. The check verified 319 committed files, 23 generated public files, the installer, Docker metadata and OCI digests. It rejected an incorrect dependency archive, an existing output and changed dependency inputs. A separate reconstruction matched the archive checksum and revision. [Grant identification](ASSISTED_DRAFTS.md#identify-a-grant-before-revoking-it) was tested on source. Check the installed image separately before use.

## Retry report build · 2026-12-18

Run the [retained dependency rebuild](#rebuild-with-retained-linux-dependencies) twice from a clean checkout at `faad9e91c4963e7af4e5deda9f00133b646b6593`. Check the two archives with `python3 test/rebuild-preview.py "$FIRST" "$SECOND"` and compare both files byte for byte.

| Linux amd64 input | Verified value |
|---|---|
| Preview archive SHA-256 | `6e98f8fbdc4b34b6722618dc38ea3155b81e8dc4d52655fe78dc2f6cd2caed81` |
| Application image | `sha256:32fef63196fe8ab6e9139bbd63659e3a2f3b619ef57b34a3327b1abfbfd143cd` |
| Local proxy image | `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Two independent Cloud builds matched. The check verified 319 committed files, 23 generated public files, the installer, Docker metadata and OCI digests. It rejected an incorrect dependency archive, an existing output and changed dependency inputs. The [retry history filter](SMTP_QUALIFICATION.md#find-recipients-with-retries) was tested on the source host. Installation and browser checks on this particular image are still pending.

## Membership fallback build · 2026-12-18

Two [private Linux amd64 rebuilds](#rebuild-with-retained-linux-dependencies) of `30c837156547f7ed5f61120f49aebcc58a015d2c` produced identical archives. The check compared 319 committed files, 23 generated files, the installer, Docker and OCI digests. Ruby 4.0.10, Node 24.22.3 and Docker 29.9.2 ran in Cloud.

| Input | Previous | Candidate |
|---|---|---|
| Core revision | `3e31a706e7e545520b44caa707c25b474288f98c` | `30c837156547f7ed5f61120f49aebcc58a015d2c` |
| Archive SHA-256 | `4365a2ace5055c735aa19090905011fb0bf09ca24ee78634a3b10c70b2cf6316` | `2adf54603a988c7bd937db09079907ac93766191cdad5fbdf59f68ab5a133356` |
| Application image SHA-256 | `2b6fcd3a16e0fded703b6c9c38d5771503624183cbcf387431700b2ae29fe126` | `85d8f63890627533649d2ccfd155f1b91f1b34871dc8cf92d7aa823a52af91db` |

Both archives include the same local proxy image `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c`. The [offline checks](UPGRADE_DRILL.md#reconcile-membership-changes-on-fallback) used the two application images alone. Neither archive is a public release.

## Stopped queue build · 2026-12-17

Rebuild Core `ae296913f35a6d5e68331ed84501abe4ab8b2860` from the [retained Linux dependencies](#rebuild-with-retained-linux-dependencies). On Linux amd64 two independent archives matched byte for byte. The comparison covered 319 committed inputs, 23 generated files, the installer and both image manifests.

| Component | SHA-256 |
|---|---|
| Core archive | `7e09ca7063fef8723837a18c816c460b9a3169cd63b6ee0fa019165ff1d616fa` |
| Application image | `e071753f5dc8634b9a46a907f1351d8ef6f0876d422e02fc8da43a3d4f6eb036` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Pair this application image with the [earlier access review build](#access-review-build--2026-12-17). The [stopped queue rehearsal](UPGRADE_DRILL.md#carry-a-stopped-queue-between-two-images) preserved all jobs through the upgrade, restart, index reversal, previous application boot and second upgrade. Run only on trusted local images with synthetic stores.

## Queue and installer build · 2026-12-17

Rebuild `9b5260a17c7cf9ca6530a9f9ccdc7d420fbd7ef4` twice using the [retained Linux dependencies](#rebuild-with-retained-linux-dependencies) on Linux amd64. The two private archives matched byte for byte. The independent check covered 319 committed inputs and 23 generated files. It refused the wrong base archive, an existing output and changed dependency inputs.

| Component | SHA-256 |
|---|---|
| Core archive | `27479320059165f277f2fecae11e49726e8d232ec08c5d3498ed3852ad521b1f` |
| Application image | `777e754884a8c159b819c00cba8fe2b6d43679564246316434198ca015ca1e5d` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

The archive contains the [storage diagnostics](#distinguish-a-full-disk-from-a-directory-error) and [open job index](UPGRADE_DRILL.md#check-the-open-job-index). Run `bin/test-upgrade --image "$CORE_IMAGE_ID"` with the verified application ID including its `sha256:` prefix. The [packaged rehearsal](UPGRADE_DRILL.md#rehearse-the-packaged-runtime) started with two encrypted contacts, one opt-out and one waiting job. Upgrade and restart with dispatch paused preserved the job and both withdrawals. Restoring the old primary with the later withdrawal and fresh auxiliary stores retained both withdrawals and no waiting jobs. The image ran without networking. This check used cached dependencies and disposable data. A cold installation on the target host remains unverified.

## Callable tools build · 2026-12-17

Use Core `10dcb997589e77e5049010606035107b80fc32c6` and the [retained Linux dependencies](#rebuild-with-retained-linux-dependencies) on Linux amd64. Two offline builds from this revision matched byte for byte. The verifier checked 317 committed files and 23 generated public files, including the installer and application image checks. The archive is 181,724,839 bytes.

| Component | SHA-256 |
|---|---|
| Core archive | `08a293896c38306ebae0f50c06c3c3f37b9cf7d6021167ee1428f15e7e1e59ce` |
| Application image | `95a4865487ff426f6e03e7ddd2bc4082224b4ca2317b654326e930d361e1117e` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

The new image includes the [callable tool list](ASSISTED_DRAFTS.md#check-callable-tools-for-one-token). Use the [five-boot check](UPGRADE_DRILL.md#check-the-token-list-across-an-upgrade) to compare the stored choices with the older display before and after fallback. This is private preview evidence. No external registry or public installation was involved.

## Access review build · 2026-12-17

Rebuild Core `05abf7a2e882b0f62f8660f5e8a3bb5dd4179f5c` from a clean checkout with the [retained Linux dependencies](#rebuild-with-retained-linux-dependencies) from the [migration correction](#native-migration-correction--2026-12-16). Two independent Linux amd64 rebuilds matched byte for byte. The verifier checked 316 committed files, 23 generated assets, the installer, Docker and OCI digests. It rejected a different base, an existing destination and changed dependency inputs.

| Component | SHA-256 |
|---|---|
| Core archive | `8953b62500fe7bd679f91e9772a2378fa56894005ff4ecd19ba7949fdace2bf9` |
| Application image | `57a8b3c1a5d7f97e835d55786dc45872ac6da9bc583aea6f81e7e1fb63730605` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

The application image passed [access upgrade and fallback](UPGRADE_DRILL.md#keep-one-permission-during-fallback) with two earlier builds. This records a test archive only. Use the exact revision above for the archive and the updated rehearsal command for the check.

## Retained dependency build · 2026-12-17

Cloud Linux amd64, Ruby 4.0.10, Node 24.22.3, Python 3.12.14, Docker 29.9.2. The [retained dependency rebuild](#rebuild-with-retained-linux-dependencies) used the source and installer from `64d3d59346c0054ca7be81ba1553026c137f3e87`. The helper and this record were committed after exercising that source version. To reproduce the exact digest use the helper from this change with the source checkout at the recorded commit. A later HEAD records its own revision and time.

| Component | SHA-256 |
|---|---|
| Core archive | `a20f2e4226776ed748c7e837437d615f89a0198ea6941ab3a1797374e602f892` |
| Application image | `fe7da6e474ab617df1ee23524a301cf66394f184cf70246f6fdd86fca8383456` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

1. Two isolated builds matched byte for byte. The verifier checked 316 Git files and modes, 23 generated files, both asset manifests, installer files, every Docker and OCI layer digest, application user and writable directories. Incorrect archive, changed build inputs and existing output were refused. `test/preview-check.sh` passed.
2. Docker loaded the two untagged images. The first start exhausted space on the VFS engine. The failed fixture was stopped and left separate. After freeing test space, a fresh trial used the same verified images. Extract the installer files from the checked archive and run `test/local-preview.sh` with the matching browser script and installed dependencies, as in `test/packaged-preview.sh`. This run kept the large Docker export in separate temporary storage.
3. The proxy published only on IPv4 loopback. Wrong ports and a simulated directory failure retained the running instance and HTTPS 200. Missing and substituted primary databases blocked preparation. After putting the original primary back, the browser reopened the encrypted contact with the same keys and setup closed. Web and worker stayed paused. Worker and scheduler were present, deliveries remained empty, and the temporary services stopped. This is a same-host synthetic check. A clean VPS install, public HTTPS and production delivery remain separate.

## Native migration correction · 2026-12-16

Run `bin/package-preview --platform linux/amd64 "$ARCHIVE"` from clean Core `ac7d05a044c0ea030e430667e83ab2bbe43d0e9f`. This build checked 141 locked gem archives and 55, 199 and 39 locked npm entries. The following digests identify this run with Docker 29.9.2 and Compose 2.40.3. Check a fresh build separately.

| Component | SHA-256 |
|---|---|
| Core archive | `0c6e6feaa76c505e5b199b7d804d26b1f0d42afcfc208a963c59181f0b42c8fb` |
| Application image | `9975ffb660e6a073f031471395ae315a7159be66462376e93a849780ffb36efb` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

1. Repeat the [four-store upgrade](#native-host-upgrade--2026-12-16) from source and with the application image above. The two encrypted contacts and later unsubscribe survived restart and fallback to a separate copy. One job remained queued under pause on the candidate. The restored queue was empty.
2. Run `RELAYMILL_LOCAL_PORT=19440 test/packaged-preview.sh "$ARCHIVE" "$EXPECTED_SHA256"`. Loopback HTTPS returned 200 after 86, 153 and 98 seconds, excluding build time and host provisioning. The rehearsal rejected missing or mismatched keys, an inconsistent port, a simulated mount failure and missing or substituted primary files.
3. Check the recorded image IDs, pause on web and worker, worker and scheduler presence and zero deliveries. Chromium confirmed the closed first setup and reopened the encrypted sample after reinstall. The stack was stopped. OAuth stayed off. A separate [five-boot check](UPGRADE_DRILL.md#recheck-access-with-two-native-images) used the original confirmation image and this candidate. Both credentials kept their prior access. No broadcast rights were added. Explicit sign-out and revocation reconciliation survived the old image restarting. This step checks model state. This exercise used no live client or public VPS.

## Native optional permissions build · 2026-12-16

Historical standalone rehearsal. See the [migration version correction](UPGRADE_DRILL.md#check-the-optional-permission-migration) before choosing an upgrade candidate.

Run `bin/package-preview --platform linux/amd64 "$ARCHIVE"` from clean Core `d341dd67d9d85132198f408889a219ba44c96a97`. This build checked 141 locked gem archives and 55, 199 and 39 locked npm entries. The following digests identify this run with Docker 29.9.2 and Compose 2.40.3. Check a fresh build separately.

| Component | SHA-256 |
|---|---|
| Core archive | `2b467af42d7133f5e74771ff8d0cd6e01d6c4a5c4e9462ed0a39d86277dc901e` |
| Application image | `cb48519fd9f1877df11d2b402c30d26e1ccabad80795bece66877beffc7aac9d` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

1. Repeat the [four-store upgrade](#native-host-upgrade--2026-12-16) from source and with the application image above. The two encrypted contacts and later unsubscribe survived restart and fallback to a separate copy. One job remained queued under pause on the candidate. The restored queue was empty.
2. Run `RELAYMILL_LOCAL_PORT=19440 test/packaged-preview.sh "$ARCHIVE" "$EXPECTED_SHA256"`. Loopback HTTPS returned 200 after 101, 130 and 75 seconds, excluding build time and host provisioning. The rehearsal rejected missing or mismatched keys, an inconsistent port, a simulated mount failure and missing or substituted primary files.
3. Check the recorded image IDs, pause on web and worker, worker and scheduler presence and zero deliveries. Chromium confirmed the closed first setup and reopened the encrypted sample after reinstall. The stack was stopped. OAuth stayed off. The [two new opt-ins](ASSISTED_DRAFTS.md#choose-email-operations) and [older credentials during migration](UPGRADE_DRILL.md#verify-older-access-decisions-during-upgrade) have separate source checks. This exercise used no live client or public VPS.

## Native confirmation build · 2026-12-16

Built `f0c0d2c814de6e2a7fbda614cdc7ba73e5ac810d` from a clean checkout with `bin/package-preview --platform linux/amd64 "$ARCHIVE"`. The build checked 141 Ruby archives and 55, 199 and 39 locked npm entries. This single build ran on Linux amd64 with Docker 29.9.2 and Compose 2.40.3. Recompute the archive checksum and compare the revision, platform and both image IDs before loading it. A new build needs its own recorded digest.

| Component | SHA-256 |
|---|---|
| Core archive | `312b3459c00eec9526702796b40ddf94ecec3c6ae4931b41404e3a1451742008` |
| Application image | `aed2b99797d5e665b3992e3d5bc43e36da94ab3a5ff4cb4383648448b805150e` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

1. Repeat the [source and packaged upgrade](#native-host-upgrade--2026-12-16) with this application image. The same four-store fixture passed both paths. The encrypted contacts and later opt-out survived restart and rollback into a separate copy. The candidate retained a single queued item under pause. The old code saw an empty restored queue.
2. Run `RELAYMILL_LOCAL_PORT=19440 test/packaged-preview.sh "$ARCHIVE" "$EXPECTED_SHA256"` with no other local preview on this engine. Local HTTPS returned 200 after 104, 132 and 96 seconds. Other isolated checks shared the host. These times exclude building and provisioning. Missing and incorrect keys, an occupied project on a different port, a simulated mount failure and missing or substituted primary files were refused.
3. Chromium verified bootstrap closure and the encrypted sample after reinstall. The script checked loopback binding, both loaded image IDs, dispatch pause on web and worker, Worker and Scheduler presence and zero deliveries. It stopped the stack. These checks cover the packaged installation. The [unsegmented web confirmation](../../RE_ENTRY.md#schedule-an-approved-contact-broadcast) and [isolated MCP operations](ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate) have separate source-level tests. OAuth remained disabled in this installation. A blank VPS and public HTTPS remain unverified.

## Native host upgrade · 2026-12-16

Built `8a01dc003414868069fdb36b2ae4ebadabe97f2e` on the [same amd64 builder](#native-amd64-preview--2026-12-16) with `bin/package-preview`. Checked 141 locked Ruby packages, including Doorkeeper 5.9.10, and the three npm lockfiles. Retained the earlier archive separately.

| Component | SHA-256 |
|---|---|
| Core archive | `1cb8b63daa0e9478dfb75841569162a5e2fb124ea5034ecdbd2c8a35a74a1596` |
| Application image | `03c68094eec8a9726a3e6d50a9fba4f05e074572b2902a89d29339a41a23f35b` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Run `bin/test-upgrade` and then `bin/test-upgrade --image "$CORE_IMAGE_ID"` with the application image ID prefixed by `sha256:`. Both checks seeded `a2c736249ed964ccf678c891e64a2f5d5cd403d1` and verified four stores on upgrade, restart and fallback to the earlier code with a separate restored copy. Two encrypted contacts and both opt-outs survived, including one recorded after the snapshot. The restarted candidate retained one queued item under pause. The fallback queue was empty. See the [upgrade drill](UPGRADE_DRILL.md) for the limits of this synthetic fixture.

Ran `RELAYMILL_LOCAL_PORT=19440 test/packaged-preview.sh "$ARCHIVE" "$EXPECTED_SHA256"` with the archive digest above. All three starts returned trusted local HTTPS 200 in 73, 83 and 86 seconds. Those times exclude image construction and public provisioning. Missing or mismatched keys, another port, a missing or substituted primary and a simulated mount failure were refused. Chromium initialized a workspace and reopened the encrypted contact after reinstall. Both image IDs, loopback binding, closed bootstrap, paused dispatch, Worker, Scheduler and zero deliveries were verified. The test stopped the services. Native OAuth remained off for the packaged trial. Its [protocol checks](ASSISTED_DRAFTS.md#check-native-oauth-with-the-host-tools) used a disposable Rails host.

## Native amd64 preview · 2026-12-16

Used Core `53dfe1d2ae0ef4248daf47c9c37819944befb154` on Debian 13 with Ruby 4.0.10, Node 24.22.3, rootless Docker 29.9.2 (vfs) and Compose 2.40.3. The test checkout at `7512cc2` added workflow notes only. Used the tracked Dockerfile and the [packaging procedure](#on-the-build-machine). The build verified 140 Linux gem archives and inspected the three npm lockfiles. The image reported age 1.1.1 as its application user.

| Component | SHA-256 |
|---|---|
| Core archive | `23428100fa573887d9e77787c66d15caa026e93dc16c40ba7bcb0fdec9bdbd68` |
| Application image | `ac8752eb575f1a0f393ffc309b98fbf0a054a470c550474772cc5280403b3c1b` |
| Local proxy image | `5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c` |

Ran `RELAYMILL_LOCAL_PORT=19440 test/packaged-preview.sh "$ARCHIVE" "$EXPECTED_SHA256"` with this retained archive on a disposable local project. Use the independently saved digest for the exact build under test. New builds can produce different image and archive digests.

- The first start, reinstall and restart after restoring the original primary reached verified loopback HTTPS 200 in 150, 108 and 228 seconds respectively. The shared builder was also running tests. Times exclude packaging and image import. This does not qualify a clean public VPS or a public certificate.
- Missing and mismatched keys stopped startup. Two wrong-port checks and a simulated mount failure retained the running containers, keys and HTTPS response. The installer rejected a missing primary and a cache database in its place before preparing stores.
- Chromium completed first setup and signed in again after restart. The workspace and encrypted contact persisted and bootstrap was closed. Image IDs matched, Web and Worker remained paused for dispatch, the worker and scheduler were present, and delivery count was zero. The script stopped the services.

## Linux cloud rehearsal · 2026-12-14

On Debian 13 x86-64 with rootless Docker 29.9.2, Compose 2.40.3 and Chromium 156, the first clean build fetched the base images and Debian packages. The RubyGems request during Bundler installation returned HTTP 403. There is no successful uncached time for the unmodified online install on this host.

The test used a disposable build context. We downloaded the Linux gem archives from RubyGems and checked them against the SHA-256 entries in the lockfiles. We populated a fresh npm cache with `npm ci`. Only the rehearsal Dockerfile mounted those caches for local Bundler installation and `npm ci --offline`. The final image excluded the cache directory. No registry or certificate settings were changed.

With source extracted under `umask 077`, the original image failed to read `bin/rails` as the runtime user. The corrected image prepared the four databases. For a repeat check, use a fresh private checkout, the normal online build on a host with registry access, and the acceptance command above. An empty 404 can fail Chromium navigation, so the final bootstrap assertion uses the browser context's HTTP client with redirects disabled.

With the corrected image layers cached, `test/local-preview.sh` measured 40 seconds to verified local HTTPS with empty application storage and 38 seconds on reinstall. Missing and mismatched keys stopped startup. After reinstall the operator signed in again and read the same encrypted address. Bootstrap returned 404, the worker and scheduler were registered, and there were zero deliveries. The test stopped the stack. Public DNS, public TLS, a clean VPS install and live sends remain unverified.

In a separate run, an independent HTTP fixture held 127.0.0.1:8443. With `RELAYMILL_LOCAL_PORT=18443 RELAYMILL_PAUSE_DISPATCH=1 test/local-preview.sh` and the same offline build method, local HTTPS took 31 seconds on installation and 23 on reinstall. The test checked the actual Docker binding, encrypted contact, worker, scheduler and zero deliveries. The original fixture returned the same response before the test and after the preview stopped. This used synthetic data on the cloud development machine. The target VPS still needs its own checks.

### Rebuild without Docker step caches

On the same Linux amd64 host, two clean `docker buildx build --no-cache` attempts from 25b14a0 stopped at `gem install bundler` with HTTP 403. Do not relax TLS or change system trust. When the host has registry access but the build container does not, use the [prefetched build](#on-the-build-machine).

The optional `--no-cache` package command completed in 170 seconds. It fetched and checked 138 gem archives, populated a fresh npm cache and installed the dependencies with networking disabled in the corresponding build steps. The base images and Caddy were already present. This measures packaging on this builder. Measure transfer and startup on the intended host independently.

[Review assistant suggestions](ASSISTED_DRAFTS.md) or return to the [development checks](../../RE_ENTRY.md).
