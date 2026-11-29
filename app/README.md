# Shop application (Rails 8.1)

See the [main README](../README.md) for the architecture, how to run the stack and the design decisions.

Quick reference (inside the `web` container started by Docker Compose):

```sh
bin/rails test                               # RAILS_ENV=test, database shop_test
bundle exec ruby script/smoke_test.rb        # end-to-end journey against the running app
bin/rails console
```

`db:migrate` never loads `db/schema.rb` (see `lib/tasks/safe_migrate.rake`); never run `db:prepare`,
`db:schema:load` or `db:reset` against the development database `shop`.
