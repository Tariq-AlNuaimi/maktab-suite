<?php
// Roundcube reaches Stalwart over the private Docker network by container name,
// which does not match the public certificate. Encryption stays on; only the
// host-name check is relaxed for this internal hop.
$ssl = ['ssl' => ['verify_peer' => false, 'verify_peer_name' => false]];
$config['imap_conn_options'] = $ssl;
$config['smtp_conn_options'] = $ssl;
$config['managesieve_conn_options'] = $ssl;
$config['managesieve_host'] = 'tls://stalwart';
$config['product_name'] = getenv('SUITE_NAME') ?: 'Mail';
$config['language'] = 'ar_SA';
// Maktab look: the suite logo, served at /_maktab/ on every host. A full URL, because
// Roundcube rewrites relative paths into its own skin folder.
$config['skin_logo'] = 'https://mail.' . getenv('MAKTAB_DOMAIN') . '/_maktab/logo.svg';
