#!/usr/bin/perl
use strict;
my $stored = '$5$pt952gx$CPMe.ba7rSuSKf5y9jyfCot185/3eT.IkOajldIuoEA';
my $computed = crypt('password', $stored);
print "computed: $computed\n";
print "MATCH: ", ($computed eq $stored ? 'YES' : 'NO'), "\n";
