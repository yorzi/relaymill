Rails.application.routes.draw do
  root "workspaces#show"
  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]
  resource :bootstrap, only: %i[new create]
  resources :workspaces, only: :create do
    resources :contacts, only: %i[index show create] do
      post :add_identity, on: :member
    end
    resource :ses_channel, only: %i[show update] do
      post :account_status
      post :test_email
    end
    resources :model_settings, only: %i[index update] do
      patch :select, on: :member
      post :check, on: :member
    end
    post :select, on: :member
  end
  mount RailsAiAdmin::Engine => "/admin", as: :admin
end
