# cross-aria2
CPPFLAGS="-DARIA2_MOTRIX_HERMETIC_OPENSSL=1"
在aria2.conf中启用:
check-certificate=true
ca-certificate=\path\to\ca-bundle.crt
