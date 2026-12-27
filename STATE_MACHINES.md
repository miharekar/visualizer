# State machines

Conventions are in `STYLE.md` (State). Every machine, where its rules live:

| Machine | States | Stored in | Owner | Guard | Side effects | Tests |
|---|---|---|---|---|---|---|
| Account | unconfirmed → active, unconfirmed or active → disabled, disabled → active | `users.account_status` (Postgres enum), plus the `confirmed_at` fact | `User::Account` | transition validator | disabling makes profile and shots private; the daily cleanup deletes stale unconfirmed users without shots (those with shots stay unconfirmed and can resend the email) | `test/models/user/account_test.rb`, `test/controllers/unconfirmed_user_test.rb`, `test/controllers/disabled_user_test.rb`, `test/jobs/unconfirmed_user_cleanup_job_test.rb` |
| Subscription status | trialing, active, canceling, past_due, paused, ended; nil = unknown | `users.subscription_status` (Postgres enum), plus `premium_expires_at` and `supporter` | provider maps (`STATUSES`) in `CreemWebhookHandler` and `LemonSqueezyWebhookHandler`, applied through `User::Subscription#sync`; read by `User::Subscription#state` | the provider is the source of truth; unknown statuses keep the previous value and go to AppSignal | none; access is still `premium?` (`supporter` or a future `premium_expires_at`) regardless of status; `past_due` only counts while `premium_expires_at` is within `User::Subscription::LAPSE_GRACE` (after that the state is `lapsed`), which drives the header status line and past-due banner; `PremiumFeedbackJob` skips supporters and `past_due` users still within that grace | `test/models/user/subscription_test.rb`, `test/models/creem_webhook_handler_test.rb`, `test/models/lemon_squeezy_webhook_handler_test.rb`, `test/jobs/premium_feedback_job_test.rb` |
| Coffee management | off ⇄ on, on → suspended → on or off | `users.coffee_management` (Postgres enum) | `User::Subscription` (`lapse`, `resume`); the settings form sets only on or off; `coffee_management_enabled?` is `premium? && on` | transition validator | `CoffeeManagementUpdateJob` links or unlinks bags; `PremiumLapseJob` suspends after `User::Subscription::LAPSE_GRACE` (14 days); regaining premium resumes `suspended` to `on` | `test/models/user/subscription_test.rb`, `test/jobs/premium_lapse_job_test.rb` |
| Journal access | boolean, gated by `premium?` | `users.journal_enabled` | `User` | none | none | none |
| Coffee bag freezer | fresh, frozen, defrosted | `frozen_date`, `defrosted_date` | `CoffeeBag::Freezer` | PORO guards + date validation | none; `by_brewability` restates the rule in SQL | `test/models/coffee_bag/freezer_test.rb` |
| Coffee bag archive | active, archived | `archived_at` | `CoffeeBag#archive`, `#restore` | method guards | YearlyBrew counts bags archived per year | `test/models/coffee_bag_test.rb` |
| Share code | active, deleted | `shared_shots.created_at` | `SharedShotCleanupJob` | creating needs a signed-in user (`ShotsController#share`, `#beanconqueror`); using a code needs none | hourly cleanup deletes codes older than 1 h, so they work for 1-2 h (kept on purpose, `openapi.yaml` documents it) | `test/jobs/shared_shot_cleanup_job_test.rb`, `test/controllers/shots_controller_test.rb` |
| Scraper progress | starting, fetching, retrying, extracting, finalizing | `CoffeeBagScraper::STEPS` (label and progress per step) | `CoffeeBagScraper` | `STEPS.fetch` in `run_step` | ActionCable broadcasts (`starting` is client-only); the form renders the steps from `STEPS` and `coffee_bag_scraper_controller.js` reads order and progress from the DOM | `test/lib/coffee_bag_scraper_test.rb`, `test/javascript/coffee_bag_scraper_controller_test.mjs` |
| Journal cell (JS) | clean, unsaved, saving, failed; saving and failed imply unsaved | `data-unsaved`, `data-saving`, `data-failed` | `journal_table_controller.js` | none | `journal_navigation_controller.js` waits while any cell is saving | `test/javascript/journal_table_controller_test.mjs`, browser tests |

Adding a state:

1. Add a migration with `add_enum_value :<type>, "<value>"`, on its own. Postgres can't use a new enum value inside the transaction that adds it, so any backfill goes in a second migration.
2. Add the value to the model's `enum` list.
3. Add its edges to `TRANSITIONS`. The graph test (`assert_transition_graph`) fails until every value has a row.
4. Update the guards, the UI copy and this registry row.
