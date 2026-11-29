# Reads an issue body on stdin, writes it to stdout with every "- [ ]" inside
# the section headed $ENV{HEADING} turned into "- [x]". Everything else, line
# endings and a missing final newline included, passes through byte for byte.
# Lines inside a fenced code block are never ticked. Exits 3 (output still
# written) when the body has no such section.
#
# shortcut: a fence closes on any fence line (no length or marker matching), so a
# nested or mismatched fence can mis-scope one block; upgrade if a template needs it.
use strict;
use warnings;

my $want = lc($ENV{HEADING} // '');
$want =~ s/^\s+|\s+$//g;
binmode STDIN;
binmode STDOUT;

my ($in_section, $in_fence, $found) = (0, 0, 0);
while (my $line = <STDIN>) {
    (my $text = $line) =~ s/[\r\n]+\z//;
    if ($text =~ /^ {0,3}(?:`{3,}|~{3,})/) {
        $in_fence = !$in_fence;
    }
    elsif (!$in_fence) {
        if ($text =~ /^ {0,3}#{1,6}[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$/) {
            (my $title = lc $1) =~ s/^\s+|\s+$//g;
            $in_section = $title eq $want;
            $found ||= $in_section;
        }
        elsif ($in_section) {
            $line =~ s/^([ \t]*[-*][ \t]+)\[ \]/$1\[x\]/;
        }
    }
    print $line;
}
exit($found ? 0 : 3);
