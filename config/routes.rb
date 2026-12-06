Rails.application.routes.draw do
  root "workspaces#show"
  if Rails.env.test?
    get "/operator/login", to: "operator_sessions#new", as: :operator_login
    post "/operator/login", to: "operator_sessions#create"
  end
  mount RailsAiAdmin::Engine => "/admin", as: :admin
end
