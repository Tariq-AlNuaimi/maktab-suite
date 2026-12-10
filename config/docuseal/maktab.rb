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

# Outgoing e-mail from SMTP_* in the suite's settings (passed as MAKTAB_SMTP_*), only
# when set: otherwise DocuSeal's own e-mail settings page (Settings, Email) applies.
if ENV['MAKTAB_SMTP_HOST'].to_s != ''
  ENV['SMTP_FROM'] = ENV['MAKTAB_SMTP_FROM'].to_s
  maktab_ssl = ENV['MAKTAB_SMTP_SSL'] == 'true'
  maktab_smtp = {
    address: ENV['MAKTAB_SMTP_HOST'],
    port: ENV.fetch('MAKTAB_SMTP_PORT', '587').to_i,
    user_name: ENV['MAKTAB_SMTP_USER'].presence,
    password: ENV['MAKTAB_SMTP_PASSWORD'].presence,
    enable_starttls: !maktab_ssl && ENV['MAKTAB_SMTP_STARTTLS'] != 'false',
    ssl: maktab_ssl,
    open_timeout: 15,
    read_timeout: 25
  }.compact
  Rails.application.config.action_mailer.delivery_method = :smtp
  Rails.application.config.action_mailer.smtp_settings = maktab_smtp
  ActiveSupport.on_load(:action_mailer) do
    self.delivery_method = :smtp
    self.smtp_settings = maktab_smtp
  end
end
