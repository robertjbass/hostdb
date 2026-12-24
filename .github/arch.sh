set -e
pacman -Syu --noconfirm nodejs npm >/dev/null 2>&1
useradd -m u; npm i -g spindb@0.84.6 --silent >/dev/null 2>&1; spindb --version
su u -c 'cd; spindb create t1 --engine postgresql --db-version 18.7.0 --start 2>&1 | tail -15' || true
echo "=== after installing openssl-3"
pacman -S --noconfirm openssl-3 >/dev/null 2>&1
su u -c 'cd; spindb create t2 --engine postgresql --db-version 18.7.0 --start 2>&1 | tail -8; spindb list 2>&1 | tail -6; spindb run t2 -c "select xpath(\$\$/a/text()\$\$, \$\$<a>xml works</a>\$\$::xml)" 2>&1 | tail -5'
