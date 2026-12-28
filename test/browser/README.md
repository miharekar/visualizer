# Journal browser tests

Journal regressions that need a real browser. They use the Node test runner and a Playwright installed outside this repository, and aren't part of `bin/rails test`, `test/javascript/*_test.mjs` or `bin/ci`. GitHub Actions runs them in their own job.

**Never run them against production.** The fixture refuses environments other than development and test, but that doesn't protect you when `POSTGRES_PASSWORD` is set: development then connects to `visualizer_production`. Check it is unset first.

## Run

Needs Node 22.15+. Install the browser tooling once:

```sh
npm install --prefix /tmp/visualizer-browser playwright@1.63.0
/tmp/visualizer-browser/node_modules/.bin/playwright install chromium
```

With `bin/dev` running, from the repository root:

```sh
PLAYWRIGHT_MODULE=/tmp/visualizer-browser/node_modules/playwright \
  node --test test/browser/journal_test.mjs
```

The runner and the app must use the same Rails environment and database. To use the test environment, prepare its database, start Rails with `RAILS_ENV=test` and run the command with `RAILS_ENV=test` too.

| Variable | Default |
|---|---|
| `PLAYWRIGHT_MODULE` | `playwright`, resolved by Node; accepts an absolute module directory or entrypoint |
| `JOURNAL_BROWSER_URL` | `http://localhost:3000` |
| `RAILS_ENV` | `development` |
| `JOURNAL_BROWSER_EMAIL` | random; must match `journal-browser-<UUID>@example.invalid` and not belong to an existing user |
| `JOURNAL_BROWSER_PASSWORD` | random |

## Fixture

Each run creates its own account with 35 shots, one roaster, one coffee bag and one tag, and enqueues no jobs. Setup is transactional and rejects existing accounts. Cleanup runs in `finally` and only deletes the account with that exact email and the fixture name.

A killed run can leave its account behind. The test prints the email, so clean it up with:

```sh
JOURNAL_BROWSER_EMAIL=journal-browser-REPLACE-WITH-UUID@example.invalid \
  bin/rails runner test/browser/fixture.rb cleanup
```

## What is covered

Checks run one after another in a single browser session, each as its own subtest.

- **Saving:** pending-cell replacement, overlapping saves, 422 values and focus, Enter/change/blur duplication, transport retry, numeric bounds
- **Search and pagination:** stale pagination, search deferral, serialized latest-query searches with inert results, notes search
- **Unsaved changes:** discard confirmation for search and columns Apply
- **Popups and dialogs:** coffee and tag popups, backdrop clicks, pending-dialog dismissal, open-panel button styling
- **Columns:** mouse and touch dragging without the upload overlay, pending Apply dismissal, filter retention
- **Keyboard:** Enter and Shift+Enter navigation from unchanged cells, confirmation Cancel via native Enter, Enter-to-confirm without duplicate deletion
- **Creating:** manual shots
- **Phones:** column picker opening in full with Apply reachable, open Columns, Upload and site menu scrolling the whole page, selection toolbar at 390px without moving the table or overflowing the page
- **Pull to refresh:** works from the header, search field and table top; not while the table is scrolled, swiping sideways, dragging columns or editing

Phone checks use Chromium touch emulation, so they don't cover real mobile Safari. The Journal runs its own pull to refresh in mobile browsers, so the session is a plain touch browser, not an installed app.

## Writing checks

- Wait for events or DOM state. Use a fixed wait only to prove that nothing happens: longer than the search debounce for a premature request, two animation frames for a stale pagination render.
- To delay a response body, hold `Response.text()` after the headers arrive. Don't dispatch synthetic Turbo events or replace controllers.
- Columns Apply redirects to HTML instead of returning a Turbo Stream, so hold its request before delivery.
