module Setup
  # The checklist's Company logos step: a client ID typed is saved and tested at once
  # (BrandfetchTest, as in Settings), and kept even when Brandfetch rejects it.
  class BrandfetchesController < SetupsController
    def update
      client_id = params[:client_id].to_s.strip.presence
      return redirect_to(setup_path(anchor: "setup-logos"), status: :see_other) unless client_id

      Setting.current.update!(brandfetch_client_id: client_id)
      redirect_with_key_test(brandfetch_test(client_id), step: "logos")
    end

    # Test again, with the saved client ID.
    def test
      client_id = Setting.current.brandfetch_client_id
      return redirect_to(setup_path, status: :see_other, alert: "Save a client ID first.") unless client_id

      redirect_with_key_test(brandfetch_test(client_id), step: "logos")
    end

    private

    # The Referer a browser showing logos here sends: Brandfetch blocks hotlinks without one.
    def brandfetch_test(client_id) = BrandfetchTest.call(client_id, referer: "#{request.base_url}/")
  end
end
