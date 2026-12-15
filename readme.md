# FenixPyre on-prem server

Use release 2.2.1 for a fresh installation on Linux AMD64. The default setup runs on one VM. Existing MinIO deployments need a separate migration plan. These instructions do not upgrade an existing installation.

## Before you start

Use a permanent installation directory. Download the installer from the official repository.

```bash
curl -fsSL https://raw.githubusercontent.com/dataanchor/onprem-secure-sharing-scripts/main/setup_onprem.sh -o setup_onprem.sh
```

Copy the installation token from the dashboard. In Bash, run this command and paste the token at the hidden prompt. Clear it with `unset INSTALL_TOKEN` after installation.

```bash
read -rsp "Installation token: " INSTALL_TOKEN && echo && test -n "$INSTALL_TOKEN"
```

Both setups register with production services and pull images from GHCR by digest. [Storage licences and MPL source code](https://github.com/dataanchor/onprem-secure-sharing-scripts/releases/download/seaweedfs-4.57-r3/r3-licences.zip).

### Storage protection before installation

The VM administrator is responsible for enabling and verifying encryption at rest. Cover the operating system, Docker data, storage mounts, swap, snapshots and backups. Keep the evidence with your infrastructure records. The installers check host FIPS mode but do not verify disk encryption or require an evidence file.

### Internal service certificates

PostgreSQL has no TCP listener. The database gateway authenticates the connector with mutual TLS 1.3, then forwards to a private Unix socket where PostgreSQL enforces SCRAM. Gotenberg 8.40.0 binds to loopback in a namespace shared only with its gateway. Both gateways use the connector image and require Go FIPS mode. Neither gateway publishes a host port. The underlying native file-encryption library still requires independent review.

On a fresh install, systemd checks certificates daily at 03:15 local time and after missed runs. It rotates the 365-day client and gateway identities 30 days before expiry. On single-VM installs it also checks the separate 825-day storage certificate. Keys stay under /etc/postauth/sharing. Allow a short interruption when the affected gateways or storage and the connector restart. PostgreSQL data and public certificates are unchanged. Monitor postauth-internal-tls.timer and journalctl -u postauth-internal-tls.service. If a health check fails, the job attempts to restore the previous set and reports failure. Inspect the service log before retrying. Run setup_onprem.sh --verify and test a file transfer and Office preview after recovery.

## Single VM (default for fresh installations)

Run `sudo bash setup_onprem.sh "$INSTALL_TOKEN"` for the interactive setup. Enter one sharing hostname. Storage needs no public DNS record or customer-provided certificate. The explicit `--single-vm` flag still works. Specifying `--target-version 2.2.1` alone also selects one VM.

Point one DNS record such as `sharing.example.com` to the new VM. Clients must be able to reach this name. Allow HTTPS on 443, restrict mTLS port 8080 to authorized callers, and allow HTTP on 80 for Certbot standalone challenges if using Let's Encrypt. Check access to Docker Hub and GHCR.

Mount the data disk persistently before setup and confirm the mount with `findmnt /mnt/storage`. From a clean, permanent installation folder run only the sharing installer. Pass the installation token from the dashboard as the final argument.

```sh
sudo bash setup_onprem.sh --data-dir /mnt/storage/objects --letsencrypt "$INSTALL_TOKEN"
sudo bash setup_onprem.sh --verify
```

The connector serves HTTPS directly on port 443. It must proxy client file transfers, including desktop and Outlook uploads. A connector that returns internal S3 URLs to clients is incompatible. The installer generates storage credentials and configures bucket `data` before starting sharing. Only the connector joins the private Docker network at `storage-service.internal:8333`. Storage and PostgreSQL publish no host ports. The connector uses mutual TLS on an isolated network for document previews. Only the gateway can reach the renderer on its shared loopback interface. No preview port is published.

For `--manual-tls`, supply `server.crt` and `server.key` under `fenixpyre-onprem-secure-sharing/certs/ssl/` for sharing. Keep keys and backups private.

Fresh single-VM installations keep the private storage certificate under /etc/postauth/sharing/storage/internal-tls. Older installations using minio/certs/minio still require their existing manual renewal procedure. The timer does not replace public certificate management on a separate storage VM.

Run verification from the original working directory. Check upload and download from an external client. Preserve legacy two-domain installs as they are. This profile does not support converting existing installs or in-place upgrades. If setup fails after storage starts, preserve both deployment directories, the database volume and the data disk. Inspect each Compose project's logs before retrying.

## Separate VMs (`--two-vm`)

On the storage VM, download the storage installer and renewal check. The filenames are retained for compatibility.

```bash
curl -fsSL https://raw.githubusercontent.com/dataanchor/onprem-secure-sharing-scripts/main/setup_minio.sh -o setup_minio.sh
curl -fsSL https://raw.githubusercontent.com/dataanchor/onprem-secure-sharing-scripts/main/validate_minio_renewal.sh -o validate_minio_renewal.sh
```

1. Use Linux AMD64 with outbound HTTPS to GHCR and its download hosts. Setup pulls the exact image digest automatically unless already cached. Use a clean directory. Keep existing MinIO data separate.
2. Run `sudo bash setup_minio.sh --letsencrypt` or place the certificate chain and key at `minio/certs/minio/public.crt` and `minio/certs/minio/private.key` and run `sudo bash setup_minio.sh --manual-tls`. The default connector access key is `storage-connector`. Keep the connector access key and secret in a secure location.
3. Run `sudo bash setup_minio.sh --verify`. For Let's Encrypt, also run `sudo bash validate_minio_renewal.sh` from the same directory. This checks the installed certificate and weekly copy job. Test actual renewal separately.
4. On the connector VM run `sudo bash setup_onprem.sh --two-vm "$INSTALL_TOKEN"` for a fresh install. Pass --two-vm even if specifying version 2.2.1. Supply the same storage hostname without a scheme or port, the dedicated bucket and the connector credentials. Do not use the bootstrap administrator. Existing setup reuse keeps the old storage location and does not migrate data.
5. Verify DNS and HTTPS port 443 from the connector container and direct clients. Install the CA in each trust store for private PKI. Preserve the hostname on signed requests.

## Storage capacity

For either layout, pass `--data-dir /mnt/storage/objects` during fresh setup on the VM that hosts storage. Omit it to use `minio/data`. Choose an absolute path with an existing parent and a new or empty root-owned directory. Avoid symlinks. Back up the hidden mount marker with the data. A missing marker blocks startup and verification. This option does not move existing objects.

The storage-service sizes the volume count automatically from the selected filesystem and uses 3 GiB volumes so metadata and file data can both be allocated on smaller disks. The volume size does not limit individual file size. Fresh installs require 9 GiB free above the 5% reserve for two metadata volumes and one data volume. Allow at least 27 GiB above the reserve for two metadata volumes and seven data volumes. This removes the default ten-volume limit. To add capacity, expand that disk and its filesystem. Check available space with `df -h /mnt/storage/objects` (or `df -h minio/data` for the default) from the installation directory.

Setup and `--verify` require at least 6% free on the data filesystem. Below 5% free space, the storage-service marks volumes read-only. Restore at least 6% free space before retrying writes. Allow extra space for other services sharing the disk. The threshold does not guarantee a hard reserve.
