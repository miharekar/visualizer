# Style

I aim to write code that is a pleasure to read, and I set a high bar for every change. I care about how code reads, how it looks, and how it makes you feel when you read it.

When writing something new, find similar code in the app and follow it. If something smells and you're not sure how to solve it, ask. A pull request is a great place for that.

RuboCop (`.rubocop.yml`) owns formatting and the order of class macros. This file covers what it can't check.

## Conditionals

I prefer expanded conditionals over guard clauses, which get hard to read when they pile up.

```ruby
# Bad
def todos_for_new_group
  ids = params.require(:todolist)[:todo_ids]
  return [] unless ids

  @bucket.recordings.todos.find(ids.split(","))
end

# Good
def todos_for_new_group
  ids = params.require(:todolist)[:todo_ids]

  if ids
    @bucket.recordings.todos.find(ids.split(","))
  else
    []
  end
end
```

A guard clause is fine when it sits right at the beginning of the method and the main body is several lines long:

```ruby
def after_recorded_as_commit(recording)
  return if recording.parent.was_created?

  if recording.was_created?
    broadcast_new_column(recording)
  else
    broadcast_column_change(recording)
  end
end
```

Write `return`, not `return nil`.

Assign first, then branch on the result:

```ruby
# Bad
if (shared = SharedShot.find_by(code:))
  render json: shared.shot
end

# Good
shared = SharedShot.find_by(code:)
if shared
  render json: shared.shot
end
```

## Blocks

Prefer `it` for single-parameter blocks. Name the parameter when blocks are nested or the name makes the code clearer.

```ruby
shots.find_each { it.refresh_coffee_bag_fields }

rows = values.flat_map { |kind, kind_values| Array(kind_values).map { |value| {kind:, value:} } }
```

Don't extract a helper for a one-line block.

## Line breaks

Keep a call on one line when its arguments fit comfortably. There is no line length limit.

```ruby
# Bad
create(
  :shot,
  public: true,
  profile_title: "Sweet Bloom"
)

# Good
create(:shot, public: true, profile_title: "Sweet Bloom")
```

## Comments

Avoid them. Make the code clear with names, and leave the why to git history and the pull request.

## Modern Ruby and Rails

Use newer Ruby and Rails features when they are clearer or cut boilerplate, as long as they fit the surrounding code.

## Method order

1. Class methods
2. Public methods, with `initialize` at the top
3. Private methods

Within those groups, order methods by invocation, so the file reads from top to bottom:

```ruby
class SomeClass
  def some_method
    method_1
    method_2
  end

  private

  def method_1
    method_1_1
  end

  def method_1_1
    # ...
  end

  def method_2
    # ...
  end
end
```

Put a blank line after `private` and don't indent the methods under it.

## Bang methods

Only use `!` when there is a counterpart without it. It doesn't flag destructive actions; plenty of destructive methods in Ruby and Rails don't end with `!`.

## Errors

Use validations and return values for failures you expect. Use `save!`, `create!` and `update!` when a failure means a bug and the exception should bubble up.

## Controllers and models

Thin controllers call a rich domain model directly. Plain Active Record calls in a controller are fine; anything more complex gets an intention-revealing method on the model:

```ruby
class CoffeeBags::FreezersController < ApplicationController
  def create
    respond_with_transition(@coffee_bag.freezer.put_in, notice: "#{@coffee_bag.display_name} was frozen.")
  end
end
```

I don't add a service layer between the two. A service or form object is fine when justified, but it's just another object, not a special artifact.

Endpoints are CRUD operations on resources. When an action doesn't map to a CRUD verb, add a resource instead of a custom action:

```ruby
# Bad
resources :coffee_bags do
  member do
    post :archive
    post :restore
  end
end

# Good
resources :coffee_bags do
  scope module: :coffee_bags do
    resource :archive, only: %i[create destroy]
  end
end
```

Some older routes still use custom actions. Don't copy them.

## Jobs

Jobs are shallow and delegate to the domain model.

When a job only calls one model method, don't write a job class. Declare it with `performs` (from `active_job-performs`), which generates the job and a `_later` method:

```ruby
class CoffeeBag < ApplicationRecord
  performs :refresh_shot_values

  after_save_commit :refresh_shot_values_later

  def refresh_shot_values
    # ...
  end
end
```

Write a job class for scheduled work, or when the job needs its own logic. Methods that enqueue a job end in `_later`:

```ruby
def delete_shot_data_later
  ShotDataDeleteJob.perform_later(id)
end
```

## State

Pick the storage by the shape of the state:

| Shape of the state | Store as | Behavior lives in |
|---|---|---|
| Exclusive states the app moves between | Postgres enum type + `enum ..., validate: true` | `<Model>::<Machine>` PORO with a literal `TRANSITIONS` graph, guards and events |
| Mirror of an outside system | nullable Postgres enum type | provider handler maps the values in; a PORO reads them |
| States derived from facts users edit | the fact columns | PORO derives `state` and owns guards and events |
| Two states where *when* matters | nullable timestamp + predicate + scopes | model methods returning `true`/`false` |
| Time-boxed | `created_at` + TTL constant | `active`/`expired` scopes |
| UI-only | DOM attributes owned by one controller | Stimulus controller |

- Declare enums as `enum :status, %w[a b c].index_with(&:itself), validate: true`, backed by a Postgres enum type. Add `prefix:` when a value could clash with another method.
- Put each machine in `app/models/<model>/<machine>.rb` with its `TRANSITIONS` graph at the top, reached through `record.<machine>`. Back the column with `validates :status, transition: {allowed: TRANSITIONS}` so illegal moves fail even through a plain `update`.
- Transitions are verbs that return `true` or `false` and add a readable error to `errors[:base]` when refused. Never raise for a move the user caused. Guards are `can_<event>?`, and views use the same guards.
- Don't write state columns directly or through enum bang methods; call the transition.
- Expose transitions as resources (`resource :archive`), not member actions.
- Never define `freeze`, `frozen?`, `dup`, `clone` or `hash`.

`CoffeeBag::Freezer` is a good example of derived state, `User::Account` of an enum. `STATE_MACHINES.md` lists every machine and the steps for adding a state.

## JavaScript

Prettier owns formatting. Unlike in Ruby, one-line early returns are welcome when they keep the code clear:

```js
queueSelect() {
  if (this.selectQueued) return
  this.selectQueued = true
  // ...
}
```

Stimulus controller filenames use snake_case (`journal_table_controller.js`).

## Tests

Name tests after behavior, build records with FactoryBot, and check the outcome instead of the implementation:

```ruby
test "put_in refuses a bag already in the freezer" do
  coffee_bag = create_bag(frozen_date: Date.new(2025, 1, 10))

  assert_not coffee_bag.freezer.put_in
  assert_equal ["Bourbon is already in the freezer."], coffee_bag.errors[:base]
end
```
