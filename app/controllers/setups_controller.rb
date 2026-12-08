# The setup checklist (onboarding spec, section 4): every step on one page, done and skipped ones
# folded, the step the owner is on open. The step's own controllers live in Setup.
class SetupsController < ApplicationController
  skip_before_action :open_welcome_on_first_run
  # Setting up for real starts from the demo banner, which wipes the Demo first.
  before_action -> { redirect_to root_path if demo? }

  def show
    render_setup
  end

  # Opens another step: Back, Change and Set up.
  def update
    step = params[:step].to_s
    return head(:not_found) unless Setting::SETUP_STEPS.key?(step)

    Setting.current.open_setup_step!(step)
    redirect_to setup_path, status: :see_other
  end

  private

  # Also used to show a form again with its errors. inbox: the First Inbox step's unsaved Inbox.
  def render_setup(status: :ok, inbox: nil)
    @setting = Setting.current
    @inbox = inbox || setup_inbox_form
    @key_test = KeyTestResult.from_flash(flash[:key_test])
    render "setups/show", status:
  end

  # The last Inbox added, unless the owner has chosen another provider (?provider=): then a new one.
  def setup_inbox_form
    provider = params[:provider].presence_in(Inbox::PROVIDERS.keys)
    inbox = Inbox.last_added
    return inbox if inbox && (provider.nil? || provider == inbox.provider)

    Inbox.new(provider: provider || Inbox::PROVIDERS.keys.first)
  end

  def redirect_with_key_test(result, step:)
    redirect_to setup_path(anchor: "setup-#{step}"), status: :see_other, flash: { key_test: result.to_flash }
  end
end
