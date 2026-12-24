#!/usr/bin/perl
# Run in the isolated guest. Read regular files and link text, never link targets.
use strict;
use warnings FATAL => 'all';
use Digest::SHA;
use Encode qw(decode_utf8 FB_CROAK LEAVE_SRC);
use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
use JSON::PP;
use Unicode::Normalize qw(NFC);

@ARGV == 1 or die "Expected the installed .app directory\n";
my $app = shift;
-d $app && !-l $app or die "Expected a real app directory\n";
my %members;

sub visit {
    my ($dir, $prefix) = @_;
    opendir(my $dh, $dir) or die "Cannot read directory: $!\n";
    while (1) {
        $! = 0;
        my $entry = readdir($dh);
        if (!defined $entry) {
            die "Incomplete enumeration: $!\n" if $!;
            last;
        }
        next if $entry eq '.' || $entry eq '..';
        my $path = "$dir/$entry";
        my $name = $prefix . NFC(decode_utf8($entry, FB_CROAK | LEAVE_SRC));
        die "Duplicate app path\n" if exists $members{$name};
        if (-l $path) {
            my $target = readlink($path) // die "Cannot read link: $!\n";
            $members{$name} = {target => decode_utf8($target, FB_CROAK)};
        } elsif (-d $path) {
            visit($path, "$name/");
        } elsif (-f $path) {
            sysopen(my $fh, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) or die "Cannot open member: $!\n";
            -f $fh or die "Unexpected member\n";
            binmode $fh;
            my $hash = Digest::SHA->new(256);
            my $length = -s $fh;
            $hash->addfile($fh);
            tell($fh) == $length or die "Incomplete read\n";
            close $fh or die "Cannot close member: $!\n";
            $members{$name} = {bytes => $length, sha256 => $hash->hexdigest};
        } else {
            die "Unexpected app member\n";
        }
    }
    closedir $dh or die "Cannot close directory: $!\n";
}

visit($app, '');
%members or die "Empty app\n";
print JSON::PP->new->utf8->canonical->encode(\%members), "\n";
