#!/usr/bin/perl
# Send one semantic datagram to an already running embedded host, never spawn it.
use strict;
use warnings;
use Socket;
use JSON::PP;
use Fcntl qw(F_SETFL O_NONBLOCK);
my ($kind,$id,$pid)=@ARGV;
my $root="/private/tmp/claura-$<";
my @info=lstat($root);
exit 1 unless @info && -d _ && $info[4]==$< && !($info[2] & 077);
socket(my $sock,AF_UNIX,SOCK_DGRAM,0) or exit 1;
fcntl($sock,F_SETFL,O_NONBLOCK) or exit 1;
my $msg=encode_json({kind=>$kind,id=>lc($id),pid=>int($pid)});
send($sock,$msg,0,sockaddr_un("$root/audio.sock")) or exit 1;
