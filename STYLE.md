# Style

I aim to write code that is a pleasure to read, and I have a lot of opinions about how to do it well. Writing great code is essential to this project, and I deliberately set a high bar for every code change anyone contributes. I care about how code reads, how code looks, and how code makes you feel when you read it.

I love discussing code. If you have questions about how to write something, or if you detect some smell you are not quite sure how to solve, please ask away to other programmers. A Pull Request is a great way to do this.

When writing new code, unless you are very familiar with my approach, try to find similar code elsewhere to look for inspiration.

## Conditional returns

In general, I prefer to use expanded conditionals over guard clauses.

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

This is because guard clauses can be hard to read, especially when they are nested.

As an exception, I sometimes use guard clauses to return early from a method:

- When the return is right at the beginning of the method.
- When the main method body is not trivial and involves several lines of code.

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

## Block style

Prefer `it` for single-parameter blocks where it makes the code more readable.

```ruby
# Good
records.each { it.process }

# Acceptable when clarity needs a name
records.each do |record|
  record.process
end
```

## Simple predicates

Prefer one-line selection blocks with `it` when the logic is straightforward. Avoid extracting a helper for a one-liner.

```ruby
# Good
active_transactions = transactions.select { now_ms.between?(it["period_start"], it["period_end"]) }
```

## Line breaks for arguments

Keep method calls on a single line when the arguments fit comfortably. Avoid multi-line formatting for short argument lists.

```ruby
# Bad
create(
  :shot,
  public: true,
  profile_title: "Sweet Bloom",
  start_time: recent_time
)

# Good
create(:shot, public: true, profile_title: "Sweet Bloom", start_time: recent_time)
```

## Modern Ruby/Rails

Adopt newer Ruby and Rails methods when they are clearer or reduce boilerplate, as long as they match existing project conventions.

## Methods ordering

I order methods in classes in the following order:

1. `class` methods
2. `public` methods with `initialize` at the top.
3. `private` methods

## Invocation order

I order methods vertically based on their invocation order. This helps me understand the flow of the code.

```ruby
class SomeClass
  def some_method
    method_1
    method_2
  end

  private
  def method_1
    method_1_1
    method_1_2
  end

  def method_1_1
    # ...
  end

  def method_1_2
    # ...
  end

  def method_2
    method_2_1
    method_2_2
  end

  def method_2_1
    # ...
  end

  def method_2_2
    # ...
  end
end
```

## To bang or not to bang

Should I call a method `do_something` or `do_something!`?

As a general rule, I only use `!` for methods that have a correspondent counterpart without `!`. In particular, I don’t use `!` to flag destructive actions. There are plenty of destructive methods in Ruby and Rails that do not end with `!`.

## Visibility modifiers

I don't indent method bodies under visibility modifiers.

```ruby
class SomeClass
  def some_method
    # ...
  end

  private
  def some_private_method_1
    # ...
  end

  def some_private_method_2
    # ...
  end
end
```

If a module only has private methods, I mark it `private` at the top and add an extra new line after it.

```ruby
module SomeModule
  private

  def some_private_method
    # ...
  end
end
```

## CRUD controllers

I model web endpoints as CRUD operations on resources (REST). When an action doesn't map cleanly to a standard CRUD verb, I introduce a new resource rather than adding custom actions.

```ruby
# Bad
resources :cards do
  post :close
  post :reopen
end

# Good
resources :cards do
  resource :closure
end
```

## Controller and model interactions

In general, I favor a vanilla Rails approach with thin controllers directly invoking a rich domain model. I don't use services or other artifacts to connect the two.

Invoking plain Active Record operations is totally fine:

```ruby
class Cards::CommentsController < ApplicationController
  def create
    @comment = @card.comments.create!(comment_params)
  end
end
```

For more complex behavior, I prefer clear, intention-revealing model APIs that controllers call directly:

```ruby
class Cards::GoldnessesController < ApplicationController
  def create
    @card.gild
  end
end
```

When justified, it is fine to use services or form objects, but don't treat those as special artifacts:

```ruby
Signup.new(email_address: email_address).create_identity
```

## Run async operations in jobs

As a general rule, I write shallow job classes that delegate the logic itself to domain models:

- I typically use the suffix `_later` to flag methods that enqueue a job.
- A common scenario is having a model class that enqueues a job that, when executed, invokes some method in that same class. In this case, I use the suffix `_now` for the regular synchronous method.

```ruby
module Event::Relaying
  extend ActiveSupport::Concern

  included do
    after_create_commit :relay_later
  end

  def relay_later
    Event::RelayJob.perform_later(self)
  end

  def relay_now
    # ...
  end
end

class Event::RelayJob < ApplicationJob
  def perform(event)
    event.relay_now
  end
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
