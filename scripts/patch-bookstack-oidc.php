<?php
$file = '/app/www/app/Access/Oidc/OidcProviderSettings.php';
$content = file_get_contents($file);

// issuer에 http:// 허용 (개발환경)
$old1 = "if (!str_starts_with(\$this->issuer, 'https://'))";
$new1 = "if (!str_starts_with(\$this->issuer, 'https://') && !str_starts_with(\$this->issuer, 'http://'))";
$content = str_replace($old1, $new1, $content);

// 엔드포인트(tokenEndpoint, authorizationEndpoint, userinfoEndpoint)에 http:// 허용
$old2 = "if (is_string(\$this->\$prop) && !str_starts_with(\$this->\$prop, 'https://'))";
$new2 = "if (is_string(\$this->\$prop) && !str_starts_with(\$this->\$prop, 'https://') && !str_starts_with(\$this->\$prop, 'http://'))";
$content = str_replace($old2, $new2, $content);

file_put_contents($file, $content);
echo "patched\n";
