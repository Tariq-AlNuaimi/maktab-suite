# Maktab look and first-run setup for the Help Desk (Chatwoot). Runs on every
# start, see stacks/business.yaml.
name = ENV.fetch('SUITE_NAME', 'Maktab Suite')
home = "https://#{ENV.fetch('MAKTAB_DOMAIN')}/"
{
  'INSTALLATION_NAME' => name,
  'BRAND_NAME' => name,
  'LOGO' => '/_maktab/logo.svg',
  'LOGO_DARK' => '/_maktab/logo-dark.svg',
  'LOGO_THUMBNAIL' => '/_maktab/mark.svg',
  'BRAND_URL' => home,
  'WIDGET_BRAND_URL' => home,
  'DISPLAY_MANIFEST' => false
}.each do |key, value|
  config = InstallationConfig.find_or_initialize_by(name: key)
  config.value = value
  config.save!
end
GlobalConfig.clear_cache
puts 'Maktab branding applied'

# First run: create the organisation and the first admin (as Chatwoot's own
# onboarding form would), so that form is never shown.
unless User.exists?
  email = ENV.fetch('ADMIN_EMAIL')
  password = ENV['CHATWOOT_ADMIN_PASSWORD'].to_s
  password = "#{SecureRandom.urlsafe_base64(18)}aA1!" if password.empty?
  ActiveRecord::Base.transaction do
    account = Account.create!(name: name, locale: 'ar')
    user = User.new(name: 'مدير مكتب', email: email, password: password,
                    password_confirmation: password, type: 'SuperAdmin')
    user.skip_confirmation!
    # The suite's admin password follows the installer's rules, which do not
    # require the symbols Chatwoot asks for; every other check still applies.
    unless user.save
      raise ActiveRecord::RecordInvalid, user unless (user.errors.attribute_names - %i[password password_confirmation]).empty?

      user.uid = email
      user.save!(validate: false)
    end
    AccountUser.create!(account: account, user: user, role: :administrator)
  end
  Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
  puts 'Help Desk set up'
end
