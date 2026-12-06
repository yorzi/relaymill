Rails.application.routes.draw do
  root "workspaces#show"
  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]
  resource :bootstrap, only: %i[new create]
  resources :workspaces, only: :create do
    post :select, on: :member
  end
  mount RailsAiAdmin::Engine => "/admin", as: :admin
end
