#!/usr/bin/env python3
"""Render the one known HTTP vhost with a webroot ACME challenge location."""
import pathlib
import re
import sys

MARKER = '# xyglass managed ACME challenge'
PATTERN = re.compile(
    r'(server\s*\{\s*listen\s+80\s*;\s*server_name\s+'
    r'xyglassaccessories\.com\s+www\.xyglassaccessories\.com\s*;\s*)'
    r'rewrite\s+\^\(\.\*\)\$\s+https://\$host\$1\s+permanent\s*;', re.S)
LOCATIONS = '''# xyglass managed ACME challenge
        location ^~ /.well-known/acme-challenge/ {
            root /var/lib/xyglass-acme;
            default_type text/plain;
            try_files $uri =404;
        }
        location / { return 301 https://$host$request_uri; }'''


def render(source: str) -> str:
    if MARKER in source:
        if source.count(MARKER) != 1 or LOCATIONS not in source:
            raise ValueError('Existing ACME configuration is ambiguous')
        return source
    result, count = PATTERN.subn(lambda match: match.group(1) + LOCATIONS, source)
    if count != 1:
        raise ValueError('Expected exactly one matching HTTP virtual host')
    return result


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit('Usage: configure-http.py SOURCE OUTPUT')
    source, output = map(pathlib.Path, sys.argv[1:])
    output.write_text(render(source.read_text()))


if __name__ == '__main__':
    main()
