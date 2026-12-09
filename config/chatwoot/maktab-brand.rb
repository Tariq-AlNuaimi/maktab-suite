# Maktab look for the Help Desk (Chatwoot). Runs on every start, see stacks/business.yaml.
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
