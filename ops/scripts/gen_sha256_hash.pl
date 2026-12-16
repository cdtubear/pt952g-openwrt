#!/usr/bin/perl
use strict;
# Perl crypt supports $5$ (SHA-256 crypt), which this busybox dropbear uses.
my $h = crypt('password', '$5$pt952gx');
print "HASH=$h\n";
print "VERIFY=", ($h eq crypt('password', $h) ? 'YES' : 'NO'), "\n";
