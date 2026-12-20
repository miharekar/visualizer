Rails.application.routes.draw do
  match "(*any)", to: ->(env) { [301, {"location" => Rack::Request.new(env).url.sub("://www.", "://")}, []] }, via: :all, constraints: {subdomain: "www"}

  if Rails.env.local?
    mount Scalar::UI, at: "/apidocs"
  else
    mount Scalar::UI, at: "/", constraints: {subdomain: "apidocs"}
  end

  constraints ->(request) { AuthConstraint.admin?(request) } do
    mount MissionControl::Jobs::Engine, at: "/jobs"
    mount PgHero::Engine, at: "/pghero"
  end

  post "/rails/active_storage/direct_uploads", to: ->(_env) { [404, {}, []] }

  use_doorkeeper { controllers applications: "oauth/applications", tokens: "oauth/tokens" }

  root to: "home#show"

  resource :session, only: %i[new create destroy]
  resources :passwords, param: :token, only: %i[new create edit update]
  resources :registrations, only: %i[new create]
  resources :confirmations, param: :token, only: %i[show create]

  resources :personal_access_tokens, only: %i[new create destroy]

  resources :passkeys, only: %i[create destroy] do
    collection do
      post :options
      post :sign_in
      post :callback
    end
  end

  get "auth/airtable/callback", to: "omniauth_callbacks#airtable"
  get "auth/airtable", as: :connect_airtable
  get "auth/failure", to: "sessions#omniauth_failure"

  namespace :api do
    get :me, to: "credentials#me"
    resources :shots, only: %i[show index update destroy] do
      get :download
      get :profile
      collection do
        get :shared
        post :upload
      end
    end

    resources :roasters, only: %i[index show create update destroy]
    resources :coffee_bags, only: %i[index show create update destroy]
    resources :canonical_roasters, only: %i[index]
    resources :canonical_coffee_bags, only: %i[index]
  end

  get :heartbeat, to: "heartbeat#show"
  get :privacy, to: "home#privacy"
  get "sitemap.xml", to: "sitemaps#show", format: false, defaults: {format: :xml}, as: :sitemap
  post :lemon_squeezy, to: "webhook#lemon_squeezy"
  post :creem, to: "webhook#creem"
  post "emails/unsubscribe"

  resources :people, only: %i[show] do
    get :feed, on: :member
  end

  scope :shots do
    resource :journal, only: %i[create edit update destroy]
  end

  resources :shots do
    resource :profile, only: :show, module: :shots
    resource :details, only: :show, module: :shots
    member do
      delete :remove_image
      get :share
      get :beanconqueror
      get "/compare/:comparison", to: "shots#compare"
    end
    collection do
      post :search
    end
  end

  resources :coffee_bags, except: [:show] do
    scope module: :coffee_bags do
      resource :archive, only: %i[create destroy]
      resource :freezer, only: %i[create destroy]
    end
    member do
      delete :remove_image
      post :duplicate
    end
    collection do
      post :search
      post :scrape_info
    end
  end

  resources :roasters, except: %i[show] do
    delete :remove_image, on: :member
    post :search, on: :collection
  end

  resources :canonical, only: [] do
    collection do
      get :autocomplete_roasters
      get :autocomplete_coffee_bags
    end
  end

  resources :community, only: [:index] do
    collection do
      get :autocomplete
      get :banner
      get :trending
    end
  end
  get "/search", to: redirect("/community")

  resource :profile, only: %i[edit update] do
    resource :journal_columns, only: :update
    delete :reset_chart_settings
    delete :disconnect_airtable
  end

  resource :shot_metadata, only: %i[create destroy]
  resource :coffee_bag_metadata, only: %i[create destroy]
  resources :dropdown_values, only: %i[index update]

  resources :premium, only: %i[index create] do
    collection do
      get :manage
      get :success
      get :cancel
    end
  end

  resources :push_subscriptions, only: %i[create]

  slug_constraint = ->(r) { r.params[:x].present? && YearlyBrewController::WHITELISTED_YEARS.map(&:to_s).exclude?(r.params[:x]) }
  get "yearly_brew", to: redirect { "/yearly_brew/#{YearlyBrewController::WHITELISTED_YEARS.last}" }, as: :yearly_brew_redirect
  get "yearly_brew/:x", to: redirect { |params| "/yearly_brew/#{params[:x]}/#{YearlyBrewController::PUBLIC_YEARS.last}" }, constraints: slug_constraint
  get "yearly_brew(/:year)", to: "yearly_brew#personal", as: :personal_yearly_brew
  get "yearly_brew/:slug(/:year)", to: "yearly_brew#show", as: :yearly_brew

  resources :stats, only: [:index]
  resources :updates, except: %i[destroy] do
    get :feed, on: :collection
  end
  get "/changes(/*path)", to: redirect { |params| params[:path].present? ? "/updates/#{params[:path]}" : "/updates" }, constraints: ->(request) { request.params[:path].blank? || Update.exists?(slug: request.params[:path]) }

  post :airtable, to: "airtable#notification"

  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  match "/404", to: "errors#not_found", via: :all
  match "/500", to: "errors#internal_server_error", via: :all
  match "/503", to: "errors#service_unavailable", via: :all
  get "/up" => "rails/health#show", :as => :rails_health_check
  get "/up/db" => "health#show", :as => :db_health_check
end
