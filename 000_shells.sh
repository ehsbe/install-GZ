#!/bin/sh
printf 'Installiere ksh und tcsh ...'
apt update
apt install -y ksh tcsh
if grep -qs iks.cs.ovgu.de /etc/resolv.conf ; then
	SITE='pkg.iks.cs.ovgu.de'
else
	SITE='pkg.cs.ovgu.de'
fi
# for Versions bundled in jammy or better we possible need a workaround
wget -O /tmp/ksh93ok --no-check-certificate https://${SITE}/ubuntu/ksh93_2012-08-01
if [ -s /tmp/ksh93ok ]; then
	cp /tmp/ksh93ok /bin/
	chmod 0755 /bin/ksh93ok
fi
