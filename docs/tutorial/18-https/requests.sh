# The requests scripts/test-examples.sh sends to this program, in order. It
# runs without names, so it answers plain HTTP on the port it is given.
req GET /hello/goose
req GET /hello/goose -H 'Host: example.com'
# The site's check, which opens no port and asks no CA: names a CA can issue
# for, and problems, a line each.
check() { env "$@" "$out/$name" --check || echo "exit $?"; }
check SITE_DATA=data SITE_NAMES=example.com,www.example.com
check SITE_DATA=data SITE_NAMES=example.com,localhost,192.0.2.1
check SITE_CERT=site.crt SITE_NAMES=example.com
