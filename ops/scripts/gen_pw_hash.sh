#!/bin/sh
H=$(openssl passwd -5 -salt pt952gx password)
echo "HASH=$H"
