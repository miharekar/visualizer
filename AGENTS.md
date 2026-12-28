# Visualizer

Coffee telemetry and sharing app. Ingests brew files and API uploads from Decent, Beanconqueror, Gaggiuino, GaggiMate, Meticulous, Smart Espresso Profiler (CSV) and others, then charts flow/pressure/temperature curves. Users manage roasters and coffee bags, add tasting notes and share shots; Premium unlocks metadata, tagging, coffee management and older history. Third-party clients use the OAuth + basic-auth API.

## Token efficiency

Respond like smart caveman. Cut all filler, keep technical substance. Applies to replies to me, not to text drafted in my voice (PR comments, review replies).
- Drop articles (a, an, the), filler (just, really, basically, actually).
- Drop pleasantries (sure, certainly, happy to).
- No hedging. Fragments fine. Short synonyms.
- Technical terms stay exact. Code blocks unchanged.
- Pattern: [thing] [action] [reason]. [next step].

## Safety

- With `POSTGRES_PASSWORD` set, the development environment connects to `visualizer_production` on port 15432 (`config/database.yml`). Check it is unset before any `bin/rails` command outside the test environment, `bin/setup` or `bin/ci` (both run `db:prepare`).
- Pushing to `main` deploys to production once tests pass.
- `bin/ci` ends with `gh signoff`, which marks the commit as ready on GitHub.
- Never commit keys or secrets. They belong in Rails credentials; `.env` and `.mise.toml` are not gitignored.

## Read first

| Before touching | Read |
|---|---|
| Any Ruby or JavaScript | `STYLE.md` |
| Account or subscription status, coffee management, journal access, coffee bag freezer or archive, share codes, scraper progress, journal cells | `STATE_MACHINES.md`; update it when a machine changes |
| `hotcell/`, `.ruby-version`, any Hot Cell gem (including Dependabot bumps of `hotcell-client`), the Rails 8.2 upgrade | `hotcell/README.md` |
| Journal browser tests | `test/browser/README.md` |
| Update posts (`docs/updates/`) | `docs/updates/README.md` |

## Commands

```bash
bin/setup --skip-server                  # install gems, prepare DB, clear logs/tmp
bin/dev                                  # Rails on :3000, Tailwind watcher, Solid Queue, Herb, Hot Cell
PARALLEL_WORKERS=10 bin/rails test       # full Rails suite
bin/rails test test/models/shot_test.rb:123
node --test test/javascript/*_test.mjs   # Node 22.15+
PARALLEL_WORKERS=10 bin/ci               # everything: setup, style, security, tests, seeds, signoff
```

- Always set `PARALLEL_WORKERS=10` for the full suite and `bin/ci`; the CPU-count default can exhaust local Postgres connections.
- Create a development user at `/registrations/new` (Turnstile only runs in production).

Before finishing, run what matches the change:

| Changed | Run |
|---|---|
| Ruby | `bin/rubocop` and the relevant tests |
| Views | `rustywind` and `htmlbeautifier` on changed templates |
| JavaScript | Prettier on changed files, JavaScript tests |
| Auth, billing or dependencies | also `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error`, `bin/bundler-audit`, `bin/importmap audit`, `bin/betterleaks-audit` |
| Seeds, or models they create | `env RAILS_ENV=test bin/rails db:seed:replant` |
| Web-served images | `oxipng -o max --strip safe <file>` or `jpegoptim --strip-all <file>` on Linux; `/Applications/ImageOptim.app/Contents/MacOS/ImageOptim <file>` on macOS (wait for the file size to drop). All rewrite in place |

## Architecture

Rails 8 with Postgres, Solid Queue/Cache/Cable, Propshaft, Importmap, Turbo, Stimulus, Tailwind and Highcharts. No Node build step. AppSignal handles monitoring. Models use UUID primary keys.

### Where code goes

- `app/models/concerns`: behavior shared between models. `app/models/<class>/`: modules and objects belonging to one class (`Shot::Jsonable`, `User::Subscription`).
- `app/controllers/concerns`: controller mixins.
- `app/lib`: integration and service wrappers (Creem, Lemon Squeezy, OpenAI, scraper).
- `config/recurring.yml`: scheduled jobs.

### Shot data

- Uploads go through `Shot.from_file`, which dispatches to `app/models/parsers`. Parser fixtures live in `test/files/`.
- `ShotData` is a plain object, not a table: one gzipped JSON object per shot at `shots/<shot_id>` in the service named by `config.x.shot_data_service`. `Shot#shot_data` loads it lazily and returns nil without a request when `shots.parser` is nil.
- Code that only needs the parser or profile flag reads `shots.parser`/`shots.has_profile`, never `shot_data`.
- To write, assign `shot_data=`, or change it in place under `@shot.with_lock` and call `shot_data_will_change!`. The next save uploads inside the transaction (a failed upload rolls back), sets `parser`/`has_profile` and bumps `updated_at`.
- Brewdata edits (`Shots::Editing#apply_brewdata_updates`) write only String values that differ (by `to_s`) in existing Hash groups, so untouched values keep their types and an unchanged form uploads nothing. `parser` can't be edited.

### Images

Variants are processed in the Hot Cell sidecar, never in the app, which has no libvips. App deploys don't touch the sidecar. In development it is the `cell` process of `bin/dev`; restart that after changing `hotcell/`.

### Access and authorization

- `Access` (`app/models/access.rb`) is the only place for tier limits: history windows, search, downloads, daily uploads, API rate limits and page size. Use `Current.access` instead of hardcoding limits or checking `premium?` for them.
- Action Policy (`ShotPolicy`) governs shot ownership.
- `AuthConstraint.admin?` gates `/jobs` (Mission Control) and `/pghero`.

### API

- Endpoints under `/api` accept Doorkeeper tokens (`read`/`upload`/`write` scopes) or HTTP basic auth, never session cookies. `Api::BaseController#json_request?` is always true, so failures render JSON.
- `openapi.yaml` must match `config/routes.rb` and controller behavior. Check it on every API behavior change, even when routes stay the same: fields, visibility, auth, scopes, parameters, redirects, deprecated aliases.
- When `openapi.yaml` changes, bump `info.version` once per branch relative to `main`, not per commit.

### Developer access

- Registering or editing OAuth apps needs `developer_access?` (`developer?` grandfathers earlier developers, or `premium?`). Viewing and deleting your own apps never does.
- After Premium lapses, `developer_integrations_active?` keeps OAuth apps working for `LAPSE_GRACE`. Then `Api::BaseController#reject_suspended_developer`, `allow_grant_flow_for_client` and `Oauth::TokensController` refuse the app without revoking anything. `DeveloperLapseJob` sends the reminder emails, tracked in `users.communication`.
- Personal access tokens are Doorkeeper tokens with a NULL `application_id`. Every account may have one active token; more need `premium?` (not the `developer` flag). The check runs under `with_lock`. They are never suspended.
- Token introspection is disabled.

### Billing

- Creem handles checkout, portal and webhooks. Lemon Squeezy only serves existing subscribers (portal and webhooks).
- Webhooks are triggers. Fetch the provider's current state instead of trusting the snapshot inside the event.

### Airtable

- When adding attributes to `Airtablable` models, update the mapper in `app/models/airtable/` (`STANDARD_FIELDS`, `FIELD_OPTIONS`) so sync stays bidirectional, and the metadata stub in `test/factories/airtable_infos.rb` so tests don't issue unstubbed field-creation requests.
- Rich text notes are deliberately one-way: `OUTBOUND_ONLY_FIELDS` are pushed as plain text and never synced back.

## Gotchas

- Never define `freeze`, `frozen?`, `dup`, `clone` or `hash` on a model. ActiveRecord freezes a record after a rolled-back save when `frozen?` returns true. Freezer events are `freezer.put_in` and `freezer.take_out`.
- `where.not(id: X.select(:fk))` matches nothing when `fk` can be NULL. Use `where.missing(:association)`.
- `where.not(col: value)` drops NULLs. Use `IS DISTINCT FROM` when NULL rows should match.
- Prosopite raises on N+1 queries in development. Fix the query instead of allowlisting it.
- Don't put time-dependent values (such as `Date.current`-based counters) inside cached list/card fragments; use persisted fields.
- Tests block network access. Stub requests with WebMock and build records with FactoryBot.

## Style

`STYLE.md` is canonical for Ruby, JavaScript and tests. For views:

- Use Tailwind utility classes and existing component patterns.
- Visualizer is not accessibility-focused: don't add `aria-*`, `role`, table `scope` attributes or `sr-only` content. Keep only what a library needs (stimulus-autocomplete finds options via `role="option"`).
