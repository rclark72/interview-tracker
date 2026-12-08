Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"

  resource :settings, only: :show do
    # One Inbox per provider (gmail, fastmail), created the first time it's saved.
    resources :inboxes, only: :update, param: :provider, module: :settings do
      post :test, on: :member
    end
    resource :llm, only: :update, module: :settings
  end
end
