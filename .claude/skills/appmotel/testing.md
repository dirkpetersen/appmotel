# Appmotel Testing and Development

## Clean Install Testing

```bash
sudo -u appmotel bash bin/reset-home.sh --force  # Reset appmotel home
sudo bash install.sh                              # System-level setup (root)
sudo -u appmotel bash install.sh                  # User-level setup
```

## Syntax Validation

```bash
bash -n install.sh
bash -n bin/appmo
bash -n /home/appmotel/install.sh
```

## Test App Deployment

```bash
# Deploy test Flask app
appmo add flask-test https://github.com/dirkpetersen/appmotel main examples/flask-hello

appmo status flask-test
appmo logs flask-test 50

# Test access. On a server without a wildcard certificate, the first app is at
# https://apps.yourdomain.edu itself (ROOT_APP): see the URL in appmo list
curl -I http://flask-test.apps.yourdomain.edu    # Should redirect to HTTPS
curl https://flask-test.apps.yourdomain.edu

# Cleanup
appmo remove flask-test
```
