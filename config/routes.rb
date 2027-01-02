Rails.application.routes.draw do
  get "/up", to: "rails/health#show", as: :rails_health_check
  root "workspaces#show"
  patch "/account/language", to: "workspaces#language", as: :account_language
  get "/.well-known/oauth-authorization-server", to: ->(env) { McpOauth::Discovery.call(env) }, format: false
  get "/.well-known/oauth-protected-resource/mcp", to: ->(env) { McpOauth::Discovery.call(env) }, format: false
  post "/oauth/token", to: ->(env) { McpOauth::TokenEndpoint.call(env) }, format: false
  post "/oauth/revoke", to: ->(env) { McpOauth::TokenEndpoint.call(env) }, format: false
  get "/oauth/authorize", to: "mcp_authorizations#new", as: :mcp_authorization, format: false
  post "/oauth/authorize", to: "mcp_authorizations#create", format: false
  post "/oauth/register", to: ->(env) { McpOauth::Registration.call(env) }, format: false
  match "/mcp", to: ->(env) { McpEndpoint.call(env) }, via: %i[get post delete], format: false
  post "/ses/notifications/:account_id", to: "ses_notifications#create", constraints: { account_id: /[1-9]\d*/ }, format: false
  get "/mail/:signal", to: "engagements#show", constraints: { signal: /open|click|probe/ }, format: false
  get "/unsubscribe", to: "unsubscribes#show", as: :unsubscribe
  post "/unsubscribe", to: "unsubscribes#create"
  resource :session, only: %i[new create destroy]
  resource :password, only: %i[new create edit update]
  resource :workspace_join, only: %i[new create]
  resource :registration, only: %i[new create]
  resource :bootstrap, only: %i[new create]
  post "/workspace/switch", to: "workspaces#switch", as: :workspace_switch, format: false
  resources :workspaces, only: :create do
    resources :invitations, only: %i[index create destroy], controller: "workspace_invitations"
    resources :members, only: %i[index update], controller: "workspace_members"
    resource :guide, only: :show, controller: "workspace_guides"
    resources :reviews, only: :index, controller: "workspace_reviews"
    resources :sequences, only: %i[index new create show edit] do
      member do
        post :revise
        get "versions/:version_id", action: :show, as: :review
        post "versions/:version_id/decide", action: :decide, as: :decide
        post "versions/:version_id/entries/:entry_id", action: :change, as: :change
        post "versions/:version_id/entries/:entry_id/deliveries/:delivery_id/retry", action: :retry_delivery, as: :retry_delivery
      end
    end
    resources :mcp_tokens, only: %i[index create destroy]
    get "mcp_tokens/skills/:name", to: "mcp_tokens#skill", as: :mcp_skill, format: false
    resources :draft_proposals, only: %i[index create] do
      post :confirm, on: :member
      post :discard, on: :member
    end
    resources :segments, only: %i[index show create] do
      post :preview, on: :collection
      post :suggest, on: :collection
    end
    resources :broadcasts, only: %i[index show create update] do
      resource :post_send_review, only: %i[show create]
      resource :preview, only: :show, controller: "broadcast_previews" do
        post :test_email
      end
      resources :approvals, only: %i[create show], controller: "broadcast_approvals" do
        post :approve, on: :member
        post :reject, on: :member
        post :revoke, on: :member
        post :schedule, on: :member
        post :retry_delivery, on: :member
        post :eligibility, on: :member
      end
      post :add_recipient, on: :member
    end
    resources :contacts, only: %i[index show create edit update] do
      post :lookup, on: :collection
      resources :identities, only: [] do
        resource :permission, only: %i[show create], controller: "marketing_permissions" do
          post :opt_out
          post :record_tracking
          post :revoke_tracking
        end
      end
      post :add_identity, on: :member
    end
    resource :ses_channel, only: %i[show update] do
      post :preflight
      post :account_status
      post :test_email
    end
    resource :smtp_channel, only: :update do
      post :test_email
    end
    resources :model_settings, only: %i[index update] do
      patch :select, on: :member
      post :check, on: :member
    end
    post :select, on: :member
  end
  scope "/admin/workspaces/:workspace_id", as: "admin_workspace" do
    resources :contact_exports, only: %i[index create show], param: :reference do
      post :resume, on: :member
      post :download, on: :member
    end
  end
  mount RailsAiAdmin::Engine => "/admin", as: :rails_ai_admin
  # Keep the host's original URL helpers for callers outside a request as well.
  direct :admin do |options|
    options = url_options.merge(options)
    route_for(:rails_ai_admin, options.reverse_merge(only_path: options[:host].blank?))
  end
end
