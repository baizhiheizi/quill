# Set up local development

Use the test setup for most code changes. Configure a development app when you need to exercise a browser flow manually or connect to Mixin. Run the commands below from the repository root.

## Install tools

- Install the Ruby version in [`.ruby-version`](../../.ruby-version) and the Bun version in [`mise.toml`](../../mise.toml). With mise activated, `mise install` installs both.
- Put Node.js on your `PATH` for the asset build (see [`.node-version`](../../.node-version)). [`package.json`](../../package.json) defines the asset scripts.
- For native dependencies, install a C/C++ toolchain, PostgreSQL and SQLite development libraries, libvips for image processing, and libsodium for Mixin.

## Start PostgreSQL

[`config/database.yml`](../../config/database.yml) defaults to `postgres` / `postgres` on `localhost:5432`, with `quill_development` and `quill_test` as separate databases. Use a local server with matching credentials, or start the same PostgreSQL image CI uses:

```bash
docker run -d --name quill-postgres -p 127.0.0.1:5432:5432 \
  -e POSTGRES_PASSWORD=postgres pgvector/pgvector:pg16
```

Wait until `PGPASSWORD=postgres psql -h localhost -U postgres -d postgres -c 'SELECT 1;'` succeeds. Reuse a stopped container with `docker start quill-postgres`. If you use another local PostgreSQL role, it needs permission to create the databases and enable the extensions in [`db/schema.rb`](../../db/schema.rb), or those must be provisioned for it. `DATABASE_HOST` changes the host. A `DATABASE_URL` replaces the primary connection, so point it at the database of the environment you run.

`bin/rails db:prepare` creates or migrates the primary database and the environment's separate SQLite databases for Solid Queue, Cable, and Cache.

## Run tests

```bash
RAILS_ENV=test bin/setup --skip-server
bin/rails test test/models/article_test.rb
```

[`bin/setup`](../../bin/setup) installs dependencies, runs `db:prepare`, and clears Rails logs and temporary files. On a checkout whose logs you want to keep, run `bundle install`, `bun install --frozen-lockfile`, and `RAILS_ENV=test bin/rails db:prepare` instead. On an existing checkout, run `RAILS_ENV=test bin/rails db:prepare` after pulling migrations. The repository provides test credentials and [stubs for Mixin](../../test/support/quill_bot_stub.rb). Normal Rails tests can use the asset stubs in [`test/test_helper.rb`](../../test/test_helper.rb).

## Run the development app

1. Install the dependencies if you skipped the test setup: `bundle install` and `bun install --frozen-lockfile`.
2. Set `host: http://localhost:3020` in the ignored `config/settings.local.yml` (or match whatever `PORT` you pass to `bin/dev`). Only include keys you need to override from [`config/settings.yml`](../../config/settings.yml).
3. For Mixin sign-in and bot calls, use a development bot from the [Mixin developer dashboard](https://developers.mixin.one/dashboard). Make its callback URL match the app's `/auth/mixin/callback` and store the bot keys with `EDITOR=vim bin/rails credentials:edit --development`. `quill_bot` takes the bot's `client_id`, `client_secret`, `session_id`, `pin_token`, `private_key`, and `pin`. For encrypted model attributes such as Mixin wallet PINs, add the `active_record_encryption` keys printed by `bin/rails db:encryption:init`.
4. Run `bin/rails db:prepare`. On a fresh database the [seeds](../../db/seeds.rb) create an `admin` / `admin` account for `/admin` and one `Currency` per supported asset. Currency seeding reads each asset from the Mixin API through the bot. Without working bot credentials it does not fail: `db:seed` exits successfully and creates no `Currency` rows. Check `Currency.count`, and rerun `bin/rails db:seed` once the bot is configured. To add an administrator later, run `Administrator.create!(name: "name", password: "password")` in `bin/rails console`.
5. Install Overmind or Foreman (for example, `gem install foreman`), then run `bin/dev`. [`Procfile.dev`](../../Procfile.dev) starts Rails at <http://localhost:3020> by default (override with `PORT=3000 bin/dev`), `bin/jobs`, the CSS/JS watchers, and the Mixin snapshot poller.

For web-only work, run `bun run build`, `bun run build:css`, and `bin/rails server` instead of starting all the processes. Start `bin/jobs` separately if the flow needs background jobs. Development uploads use the `baizhiheizi` service in [`config/storage.yml`](../../config/storage.yml); exercising uploads requires its `storage.baizhiheizi` credentials and a matching `Settings.storage.endpoint`. PostHog is optional (`posthog.project_token` and `posthog.host`).

## Verify changes

| Scope | Command |
| --- | --- |
| Rails suite | `bin/rails test` |
| Browser tests | `bin/rails test:system`. It runs `test:prepare` first, which builds CSS and JS, and it needs Chrome with a matching ChromeDriver. |
| JavaScript | `bun run test:js` and `bun run lint-check` |
| Ruby style and autoloading | `bin/rubocop` and `bin/rails zeitwerk:check` |
| UI contracts | `bin/lint-design-system` |

[`bin/ci`](../../bin/ci) runs the checks in [`config/ci.rb`](../../config/ci.rb), including a seed replant in the test environment. It skips browser tests if Selenium can't launch Chrome; set `CHROME_REQUIRED=1` to require them. The [Check workflow](../../.github/workflows/check.yml) separately runs Zeitwerk and the blocking design-system lint.

## Measure performance

These checks are for local before/after comparisons.

| Command | Measures |
| --- | --- |
| [`bin/benchmark article_search`](../../bin/benchmark) | Fixture-based timings; see [scenarios and options](../../test/benchmarks/README.md) |
| [`bin/measure-frontend-efficiency`](../../bin/measure-frontend-efficiency) | Bundle size, lazy loading, motion coverage, and listener cleanup; build assets first for bundle metrics |
| [`bin/measure-feed-indexes`](../../bin/measure-feed-indexes) | PostgreSQL plans for feed queries |
| [`bin/measure-trace-id-indexes`](../../bin/measure-trace-id-indexes) | PostgreSQL plans for order lookup and pre-order deduplication |
| [`bin/measure-paid-sweep-indexes`](../../bin/measure-paid-sweep-indexes) | PostgreSQL plans for the paid-order sweep, including prepared statements |

Run the database measurements on an isolated test database. They force the test environment, seed synthetic data, and change indexes in transactions that roll back, but they take locks while running.
