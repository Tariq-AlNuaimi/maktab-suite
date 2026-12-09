# frozen_string_literal: true

# Maktab: people who are not signed in go to the sign-in page, not to DocuSeal's
# product page. (Mounted into config/initializers by stacks/comms.yaml.)
Rails.application.config.to_prepare do
  DashboardController.class_eval do
    private

    def maybe_render_landing
      redirect_to new_user_session_path unless signed_in?
    end
  end
end
