# frozen_string_literal: true

# First-run setup for DocuSeal (service docuseal-setup), so nobody sees its
# "Initial Setup" form: creates the organisation and the first admin from the
# installer's values, in Arabic. Does nothing once an account exists.
# Mirrors DocuSeal's own SetupController#create.
deadline = Time.now + 900
until (ActiveRecord::Base.connection.table_exists?(:users) rescue false) && (User.count rescue nil)
  abort('DocuSeal database is not ready') if Time.now > deadline
  sleep 10
  ActiveRecord::Base.connection.reconnect! rescue nil
end

if User.exists?
  puts 'ok   DocuSeal already set up'
else
  domain = ENV.fetch('MAKTAB_DOMAIN')
  password = ENV['DOCUSEAL_ADMIN_PASSWORD'].to_s
  password = SecureRandom.urlsafe_base64(24) if password.empty?
  account = Account.create!(name: ENV.fetch('SUITE_NAME', 'Maktab Suite'),
                            timezone: Accounts.normalize_timezone(ENV.fetch('TZ', 'Asia/Muscat')),
                            locale: 'ar')
  account.users.create!(first_name: 'مدير', last_name: 'مكتب', role: 'admin',
                        email: ENV.fetch('ADMIN_EMAIL'), password: password)
  account.encrypted_configs.create!(
    [{ key: EncryptedConfig::APP_URL_KEY, value: "https://sign.#{domain}" },
     { key: EncryptedConfig::ESIGN_CERTS_KEY, value: GenerateCertificate.call.transform_values(&:to_pem) }]
  )
  account.account_configs.create!(key: :fulltext_search, value: true) if SearchEntry.table_exists?
  puts 'ok   DocuSeal set up'
end
