Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "home#show"

  # First run (onboarding spec, sections 3 and 4): the welcome, then the setup checklist.
  resource :welcome, only: :show
  # The checklist shows the step the owner is on; update opens another (Back, Change, Set up).
  resource :setup, only: %i[show update] do
    scope module: :setup do
      # Continue (Got it on the mail step) marks a step done; Skip for now marks it skipped.
      resources :steps, only: [] do
        member do
          post :continue
          post :skip
        end
      end
      # Choosing a provider sets the model in use; a key typed is saved and tested at once.
      resource :llm, only: :update do
        post :test
      end
      # The First Inbox: a new password is saved and tested at once, as in Settings.
      resources :inboxes, only: %i[create update] do
        post :test, on: :member
      end
      resource :brandfetch, only: :update do
        post :test
      end
      # Start reading my mail (create) finishes setup; Finish later leaves it for the tracker.
      resource :finish, only: :create do
        post :later
      end
    end
  end

  # The Demo (onboarding spec, section 8): Try it with demo data (create), Reset demo, and Set it up
  # for real (destroy), which wipes it and opens the checklist.
  resource :demo, only: %i[create destroy] do
    post :reset
  end

  resources :opportunities, only: :show do
    scope module: :opportunities do
      resource :stage, only: :update
      resources :fields, only: :update, param: :name
      resources :locks, only: :destroy, param: :name
      # A Contact's parts in the People list: set by hand, which locks them (update), or unlocked.
      resources :parts, only: %i[update destroy], param: :contact_id
      resource :notes, only: :update
      # What's next: Add a follow-up (create); Done, Not needed and Reopen (update, by state).
      resources :follow_ups, only: %i[create update]
      # Names the Company while it is still unknown.
      resource :company, only: :update
      # A hand merge: pick the other one, then confirm what the Merge keeps.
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
  # Undo on a Merge in the history of the record that carried on.
  resources :merges, only: [] do
    resource :undo, only: :create, module: :merges
  end
  resources :interviews, only: :show do
    # "Same as…": folds this Interview into another of its Opportunity.
    resource :fold, only: :create, module: :interviews
  end
  resources :companies, only: :update do
    resource :merge, only: %i[new create], module: :companies
    # "Look up again" (create) and "Wrong company" (update) on the Company profile.
    resource :profile, only: %i[create update], module: :companies
  end
  resources :agencies, only: :update do
    resource :merge, only: %i[new create], module: :agencies
  end
  # Rewrite on an Interviewer brief: writes it again in the background.
  resources :interviewer_briefs, only: :update
  resources :contacts, only: [] do
    resource :merge, only: %i[new create], module: :contacts
    # The Contact profile: Paste their LinkedIn URL (create), Look up again (update) and Not them
    # (destroy), and its photo copy.
    resource :profile, only: %i[create update destroy], module: :contacts do
      resource :photo, only: :show, module: :profiles
    end
    # Find on LinkedIn and Search again (create), and None of these on the Possible matches
    # (destroy). This is them confirms a match through the profile's create, as a paste does.
    resource :linkedin_search, only: :create, module: :contacts
    resource :possible_matches, only: :destroy, module: :contacts
  end

  resources :filtered_emails, only: :index do
    # "Check this email": fetch its body and send it through extraction.
    post :send_on, on: :member
  end
  # The prompt to skim the filtered senders after a new Inbox's Backfill.
  resource :filtered_senders_prompt, only: :destroy

  resource :settings, only: :show do
    # Any number of Inboxes. One with mail read from it can't be removed, only Paused.
    resources :inboxes, only: %i[create update destroy], module: :settings do
      member do
        post :test
        post :pause
        post :resume
      end
    end
    # Saving a key tests it straight away; Test (?provider=) saves what was typed and tests again.
    resource :llm, only: :update, module: :settings do
      post :test
    end
    resource :quiet_periods, only: :update, module: :settings
    resource :time_zone, only: :update, module: :settings
    resource :brandfetch, only: :update, module: :settings do
      post :test
    end
    # Saving the Apify key tests it straight away; a blank save keeps the saved one.
    resource :apify_key, only: %i[update destroy], module: :settings do
      post :test
    end
    # Your LinkedIn URL: saving it looks up the Owner profile, saving it blank deletes it.
    resource :owner_profile, only: :update, module: :settings do
      post :look_up_again
      resource :photo, only: :show, module: :owner_profiles
    end
  end
end
