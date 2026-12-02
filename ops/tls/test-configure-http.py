import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('configure_http', Path(__file__).with_name('configure-http.py'))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class ConfigureTests(unittest.TestCase):
    def test_preserves_other_vhosts_and_redirects(self):
        source = 'http { server { listen 443 ssl; }\nserver\n { listen 80; server_name xyglassaccessories.com www.xyglassaccessories.com; rewrite ^(.*)$ https://$host$1 permanent; }\n}'
        result = module.render(source)
        self.assertIn('server { listen 443 ssl; }', result)
        self.assertIn('location ^~ /.well-known/acme-challenge/', result)
        self.assertIn('return 301 https://$host$request_uri;', result)
        self.assertEqual(module.render(result), result)

    def test_rejects_missing_and_ambiguous_vhosts(self):
        with self.assertRaises(ValueError): module.render('server { listen 80; }')
        one = 'server { listen 80; server_name xyglassaccessories.com www.xyglassaccessories.com; rewrite ^(.*)$ https://$host$1 permanent; }'
        with self.assertRaises(ValueError): module.render(one + one)

if __name__ == '__main__': unittest.main()
