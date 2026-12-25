Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins "*"
    resource "/api/*", headers: :any, methods: %i[get post patch put delete options head], expose: %w[Retry-After X-RateLimit-Limit X-RateLimit-Remaining X-RateLimit-Reset]
    resource "/oauth/*", headers: :any, methods: %i[get post options head]
  end
end
