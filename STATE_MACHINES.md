# State machines

Every state machine in the app and where its rules live. Conventions are in `STYLE.md` (State). Update the entry here when a machine changes.

## Account

- **States:** unconfirmed → active or disabled, active → disabled, disabled → active
- **Stored in:** `users.account_status` (Postgres enum), plus the `confirmed_at` fact
- **Owner:** `User::Account` (`confirm`, `disable`, `enable`)
- **Guard:** transition validator with `User::Account::TRANSITIONS`
- **Side effects:** disabling makes the profile and shots private. The daily `UnconfirmedUserCleanupJob` deletes unconfirmed users older than `CONFIRMATION_WINDOW` without shots. Those with shots stay unconfirmed and can resend the email.
- **Tests:** `test/models/user/account_test.rb`, `test/controllers/unconfirmed_user_test.rb`, `test/controllers/disabled_user_test.rb`, `test/jobs/unconfirmed_user_cleanup_job_test.rb`

## Subscription status

- **States:** trialing, active, canceling, past_due, paused, ended; nil = unknown
- **Stored in:** `users.subscription_status` (nullable Postgres enum), plus `premium_expires_at` and `supporter`
- **Owner:** the provider. `STATUSES` in `CreemWebhookHandler` and `LemonSqueezyWebhookHandler` map its values, `User::Subscription#sync` writes them and `User::Subscription#state` reads them.
- **Guard:** none, any status can follow any other. Unknown statuses keep the previous value and go to AppSignal.
- **Access:** status never decides it. `premium?` does (`supporter` or a future `premium_expires_at`).
- **Past due:** only counts while `premium_expires_at` is within `User::Subscription::LAPSE_GRACE`; after that the state is `lapsed`. It drives the header status line and past-due banner. `PremiumFeedbackJob` skips supporters and `past_due` users still within the grace.
- **Tests:** `test/models/user/subscription_test.rb`, `test/models/creem_webhook_handler_test.rb`, `test/models/lemon_squeezy_webhook_handler_test.rb`, `test/jobs/premium_feedback_job_test.rb`

## Coffee management

- **States:** off ⇄ on, on → suspended, suspended → on or off
- **Stored in:** `users.coffee_management` (Postgres enum)
- **Owner:** `User::Subscription` (`lapse`, `resume`). The settings form sets only on or off. Check access with `coffee_management_enabled?` (`premium?` and on).
- **Guard:** transition validator with `User::Subscription::COFFEE_MANAGEMENT_TRANSITIONS`
- **Side effects:** `CoffeeManagementUpdateJob` links or unlinks bags. `PremiumLapseJob` suspends after `LAPSE_GRACE` (14 days). Regaining Premium resumes suspended to on.
- **Tests:** `test/models/user/subscription_test.rb`, `test/jobs/premium_lapse_job_test.rb`, `test/jobs/coffee_management_update_job_test.rb`

## Journal access

- **States:** on, off
- **Stored in:** `users.journal_enabled` (boolean)
- **Owner:** `User`. Check access with `journal_enabled?` (`premium?` and the column).
- **Guard:** the profile form accepts the setting only from Premium users
- **Side effects:** none
- **Tests:** `test/controllers/journals_controller_test.rb`

## Coffee bag freezer

- **States:** fresh → frozen → defrosted. Editing the dates in the form can move a bag to any state.
- **Stored in:** `frozen_date`, `defrosted_date`
- **Owner:** `CoffeeBag::Freezer` (`put_in`, `take_out`)
- **Guard:** `can_put_in?` (also refuses archived bags), `can_take_out?` and the date validation in `CoffeeBag`
- **Side effects:** none. The `CoffeeBag.by_brewability` scope restates the rule in SQL, so change both together.
- **Tests:** `test/models/coffee_bag/freezer_test.rb`, `test/controllers/coffee_bags/freezers_controller_test.rb`

## Coffee bag archive

- **States:** active ⇄ archived
- **Stored in:** `archived_at`
- **Owner:** `CoffeeBag#archive`, `CoffeeBag#restore`
- **Guard:** inside those methods
- **Side effects:** none. `YearlyBrew` counts bags archived per year.
- **Tests:** `test/models/coffee_bag_test.rb`, `test/controllers/coffee_bags/archives_controller_test.rb`

## Share code

- **States:** active → deleted
- **Stored in:** `shared_shots.created_at`
- **Owner:** `SharedShotCleanupJob`
- **Guard:** creating a code needs a signed-in user (`ShotsController#share`, `#beanconqueror`); using one needs none
- **Side effects:** the hourly cleanup deletes codes older than 1 hour, so they work for 1-2 hours. That is on purpose and documented in `openapi.yaml`.
- **Tests:** `test/jobs/shared_shot_cleanup_job_test.rb`, `test/controllers/shots_controller_test.rb`

## Scraper progress

- **States:** starting → fetching → (retrying) → extracting → finalizing
- **Stored in:** nothing; broadcast over ActionCable. `starting` is client-only.
- **Owner:** `CoffeeBagScraper::STEPS` (label and progress per step)
- **Guard:** `STEPS.fetch` in `run_step`
- **Side effects:** the form renders the steps from `STEPS`, and `coffee_bag_scraper_controller.js` reads order and progress from the DOM
- **Tests:** `test/lib/coffee_bag_scraper_test.rb`, `test/javascript/coffee_bag_scraper_controller_test.mjs`

## Journal cell (JS)

- **States:** clean, unsaved, saving, failed. Saving and failed imply unsaved.
- **Stored in:** `data-unsaved`, `data-saving`, `data-failed` on the cell
- **Owner:** `journal_table_controller.js`. `journals/_cell.html.erb` also renders unsaved and failed when the server rejects a value.
- **Guard:** none
- **Side effects:** `journal_navigation_controller.js` waits while any cell is saving and asks before discarding unsaved ones
- **Tests:** `test/javascript/journal_table_controller_test.mjs`, `test/browser/journal_test.mjs`

## Adding a state to an enum

1. Add a migration with `add_enum_value :<type>, "<value>"`, on its own. Postgres can't use a new enum value inside the transaction that adds it, so any backfill goes in a second migration.
2. Add the value to the model's `enum` list.
3. Add its edges to the transition graph. The graph test (`assert_transition_graph`) fails until every value has a row. Subscription status has no graph; map the provider's value in `STATUSES` and handle it in `User::Subscription#state` instead.
4. Update the guards, the UI copy, the tests and the entry here.
