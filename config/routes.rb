Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "home#show"

  resources :opportunities, only: :show do
    scope module: :opportunities do
      resource :stage, only: :update
      resources :fields, only: :update, param: :name
      resources :locks, only: :destroy, param: :name
      resource :prep_notes, only: :update
      # Names the Company while it is still unknown.
      resource :company, only: :update
      # A hand merge: pick the other one, then pick between the fields that differ.
      resource :merge, only: %i[new create]
      # "Not a job": removes an Opportunity that was never a real one.
      resource :removal, only: :create
    end
  end

  # "Sync now": polls every Inbox at once, also in branch worktrees.
  resource :sync, only: :create

  # The Review list: Flags, Suggested changes and Merge suggestions.
  resources :flags, only: :update
  resources :suggested_changes, only: :update
  resources :merge_suggestions, only: :update
  resources :interviews, only: :show
  resources :companies, only: :update do
    resource :merge, only: %i[new create], module: :companies
    # "Look up again" (create) and "Wrong company" (update) on the Company profile.
    resource :profile, only: %i[create update], module: :companies
  end
  resources :contacts, only: [] do
    resource :merge, only: %i[new create], module: :contacts
  end

  resources :filtered_emails, only: :index do
    # "Check this email": fetch its body and send it through extraction.
    post :send_on, on: :member
  end
  # The once-only prompt to skim the filtered senders after the first backfill.
  resource :filtered_senders_prompt, only: :destroy

  resource :settings, only: :show do
    # One Inbox per provider (gmail, fastmail), created the first time it's saved.
    resources :inboxes, only: :update, param: :provider, module: :settings do
      post :test, on: :member
    end
    resource :llm, only: :update, module: :settings
    resource :quiet_periods, only: :update, module: :settings
    resource :time_zone, only: :update, module: :settings
    resource :brandfetch, only: :update, module: :settings
  end
end
