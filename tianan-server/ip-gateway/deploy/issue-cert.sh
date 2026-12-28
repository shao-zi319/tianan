#!/usr/bin/env bash
# Run once on the target machine. Neither private key belongs in the source tree or the HAP.
set -euo pipefail
umask 077
ip=$1
directory=$2
[[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ && ! -e $directory ]]
mkdir -m 700 "$directory"
cd "$directory"
cat > issuer.cnf <<'CONF'
[req]
distinguished_name=dn
x509_extensions=issuer
prompt=no
[dn]
CN=Tianan API Private Issuer
[issuer]
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
CONF
openssl req -config issuer.cnf -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 \
  -keyout issuer.key -out issuer.pem
openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$ip" -keyout server.key -out server.csr
printf '%s\n' 'basicConstraints=critical,CA:FALSE' 'keyUsage=critical,digitalSignature,keyEncipherment' \
  'subjectKeyIdentifier=hash' 'authorityKeyIdentifier=keyid:always' \
  'extendedKeyUsage=serverAuth' "subjectAltName=IP:$ip" >server.ext
openssl x509 -req -in server.csr -CA issuer.pem -CAkey issuer.key -CAcreateserial \
  -out server.pem -days 730 -sha256 -extfile server.ext
openssl verify -CAfile issuer.pem -purpose sslserver -verify_ip "$ip" server.pem
openssl x509 -noout -dates -fingerprint -sha256 -in server.pem
