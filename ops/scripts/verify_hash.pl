#!/usr/bin/perl
use strict;
my $salt = '$1$pt952g$';
my $h = crypt('password', $salt);
print "perl crypt: $h\n";
print "matches openssl: ", ($h eq '$1$pt952g$0bHK4lc58thOr0m1iCByF0' ? 'YES' : 'NO'), "\n";
