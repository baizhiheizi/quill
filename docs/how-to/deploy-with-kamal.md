# Deploy Quill with Kamal

Run the manual [Release workflow](../../.github/workflows/release.yml) to deploy an existing branch or tag. [`config/deploy.yml`](../../config/deploy.yml) defines the target host, roles, accessories, and storage.

## Release

From GitHub Actions, select **Release → Run workflow**, or run:

```bash
gh workflow run Release --ref main
```

The workflow first requires a green `Check` CI run for the target commit SHA (refusing untested, failed, or in-progress commits). Pass `skip_ci_gate=true` (`-f skip_ci_gate=true`) only for emergencies or commits outside `check.yml`'s path filter (such as docs-only changes that do not trigger `Check`). It then builds and pushes `ghcr.io/baizhiheizi/quill` tagged with the commit SHA and `latest`, runs `kamal deploy --skip-push`, and creates a GitHub release on success. Watch the run in Actions and verify that <https://quill.im/up> returns `200`.

## Topology and persistence

| Role | Entrypoint | Purpose |
| --- | --- | --- |
| `web` | `./bin/rails server` | Serves the web app and API behind `kamal-proxy` on `quill.im` (TLS, health check `/up`) |
| `job` | `bin/jobs` | Processes Solid Queue jobs |
| `blaze` | `bin/mixin_blaze` | Polls Mixin Safe snapshots |

The `db` accessory runs PostgreSQL 16. The `db_backup` accessory uploads daily PostgreSQL dumps to S3 with seven days of retention. Use [the deployment config](../../config/deploy.yml) for database and backup connection details.

The host bind mount `/var/lib/quill/storage:/rails/storage` persists the Solid Queue, Cable, and Cache SQLite files and shares them across the roles. On a new host, create the directory and make it writable by the image's `rails` user. Keep the mount under the top-level `volumes:` key; Kamal rejects it under a role. The [container entrypoint](../../bin/docker-entrypoint) runs `db:prepare` for `web` and `job`. Article snapshots live in PostgreSQL; production ActiveStorage uses the S3-compatible `quill` service in [`config/storage.yml`](../../config/storage.yml).

## Credentials

GitHub Actions supplies the secrets below. For local Kamal commands, [`.kamal/secrets.example`](../../.kamal/secrets.example) shows the required environment lookups; use an ignored `.kamal/secrets` file and load values from your secret store.

| Secret | Used for |
| --- | --- |
| `RAILS_MASTER_KEY` | Decrypting the deployed Rails credentials |
| `KAMAL_REGISTRY_PASSWORD` | Authenticating to GitHub Container Registry |
| `SSH_PRIVATE_KEY` | The workflow's SSH agent |
| `POSTGRES_PASSWORD` | PostgreSQL authentication for the app and accessories |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`, `S3_BUCKET`, `S3_ENDPOINT` | PostgreSQL backup uploads |

App containers take environment changes on the next deploy. For accessory environment changes, coordinate a reboot of the affected accessory.

## Inspect or roll back

- `bin/kamal details` lists running containers. `bin/kamal app containers` shows app containers by version, and `bin/kamal app images` shows the images kept on the host.
- `bin/kamal logs` follows web logs. Use `bin/kamal logs -r job` or `bin/kamal logs -r blaze` for the other roles.
- `bin/kamal console`, `bin/kamal shell`, and `bin/kamal dbc` use the web container. Pass `-r job` to `bin/kamal app exec` for work in the job container.

Every local `bin/kamal` command works against the production host in `config/deploy.yml`. Read usage with `bin/kamal help <command>`: for a command that takes a version argument, such as `rollback`, a trailing `--help` is read as the version and contacts the host.

Roll back with `bin/kamal rollback VERSION` while containers for the known-good version still exist on the host; otherwise Kamal reports that the version is unavailable. If the image tag is still in the registry, redeploy it with `VERSION=<commit sha> bin/kamal deploy --skip-push` from a checkout whose `config/deploy.yml` matches that revision. You can also dispatch Release from a branch or tag at the known-good commit to rebuild it. Rolling back the app does not roll back the schema, so check migration compatibility first.

## Troubleshoot

- **Image not found:** check that the build pushed the exact SHA Kamal expects; `latest` alone is insufficient.
- **Rails cannot decrypt credentials:** check that `RAILS_MASTER_KEY` matches the encrypted credentials in the deployed revision.
- **Unhealthy `web` or `job` fails to start:** check its logs for PostgreSQL connectivity, migrations, or SQLite mount permissions.
- **`db_backup` fails:** check its S3 variables and PostgreSQL reachability from the accessory's Docker network.
