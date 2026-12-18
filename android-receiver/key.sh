#!/bin/bash
set -eu
umask 077
mkdir -p ~/.medcast
set -C
openssl rand -hex 24 > ~/.medcast/pass
keytool -genkeypair -alias medcast -keystore ~/.medcast/tv.jks -storepass:file ~/.medcast/pass -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Med Cast TV"
