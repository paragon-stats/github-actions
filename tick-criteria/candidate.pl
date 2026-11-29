#!/usr/bin/perl
# The candidate edit, deliberately simple and blind to Markdown: it ticks every
# line that starts, unindented, with "- [ ] " or "* [ ] " (or the box alone at the
# end of the line) between the first ATX heading whose text equals $ENV{HEADING}
# (case-insensitive, any level) and the next ATX heading. Fences, comments, HTML
# and setext headings are not understood on purpose: tick-criteria.sh renders the
# old and the candidate body with GitHub and writes only when the two differ by
# exactly these boxes. Usage: candidate.pl OUT < body; OUT gets the candidate,
# stdout the number of lines changed. Exit 3: no such heading. Bytes outside the
# boxes (CRLF, BOM, final newline or none) are kept.
use strict;
use warnings;

my $out = shift @ARGV or die "usage: candidate.pl OUT < body\n";
my $want = lc($ENV{HEADING} // '');
$want =~ s/^\s+|\s+$//g;

# The lower-cased text of an ATX heading line, or undef when the line is not one.
sub atx {
    my ($line) = @_;
    $line =~ s/^\xEF\xBB\xBF//;
    $line =~ s/\r?\n?\z//;
    return undef unless $line =~ /^ {0,3}#{1,6}(?:[ \t]+(.*))?$/;
    my $text = lc($1 // '');
    $text =~ s/[ \t]+#+[ \t]*$//;
    $text =~ s/^#+[ \t]*$//;
    $text =~ s/^\s+|\s+$//g;
    return $text;
}

local $/;
binmode STDIN;
my $body = <STDIN> // '';
my @lines = $body =~ /([^\n]*\n|[^\n]+)/g;
my ($in, $changed, $found) = (0, 0, 0);
for my $line (@lines) {
    my $h = atx($line);
    if ($in) {
        if (defined $h) { $in = 0; next }
        $changed++ if $line =~ s/^([-*] \[) \](?=[ ]|\r?\n?\z)/$1x]/;
    } elsif (!$found && defined $h && $h eq $want) {
        $in = $found = 1;
    }
}
open my $fh, '>:raw', $out or die "cannot write $out: $!\n";
print $fh @lines;
close $fh or die "cannot write $out: $!\n";
print "$changed\n";
exit($found ? 0 : 3);
