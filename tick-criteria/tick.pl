# Reads an issue body on stdin, writes it to stdout with every task box
# "- [ ]" inside the section headed $ENV{HEADING} turned into "- [x]".
# Everything else, line endings, a byte-order mark and a missing final newline
# included, passes through byte for byte. Exits 3 (output still written) when the
# body has no such section.
#
# A wrong tick is the failure to prevent, so the rule is: when in doubt, do not tick.
#   - Headings end the section: ATX (any level, also an empty one) and setext (a
#     text line underlined by === or ---, which also counts as a heading when it
#     names the section). A --- after a blank line or a list item is a thematic
#     break, not a heading, and does not end the section.
#   - Only the first section with the heading is ticked.
#   - A box is "- [ ]" or "* [ ]" at a line start, indented by at most 3 spaces
#     (4 or more spaces, or a tab, is indented code), followed by whitespace or the
#     end of the line.
#   - Fenced code is never ticked. A fence opens on ``` or ~~~ (3 or more) at any
#     indent, after optional list markers, so a fence inside a list item is seen;
#     a backtick fence whose info string holds a backtick is an inline span and
#     opens nothing. It closes on the same character, at least as long, with only
#     whitespace after it; unclosed, it runs to the end.
#   - HTML comments hide their content; a line holding any part of a comment is
#     never ticked, though a heading on it still counts.
use strict;
use warnings;

my $want = lc($ENV{HEADING} // '');
$want =~ s/^\s+|\s+$//g;
binmode STDIN;
binmode STDOUT;

my @lines = <STDIN>;
my ($in_section, $done, $found, $in_comment) = (0, 0, 0, 0);
my ($fence_char, $fence_len) = ('', 0);

sub heading {
    my $title = lc(shift // '');
    $title =~ s/^\s+|\s+$//g;
    if ($in_section) {
        $in_section = 0;
        $done = 1;
    }
    if (!$done && $title eq $want) {
        $in_section = 1;
        $found = 1;
    }
}

my $underline = qr/^ {0,3}(?:=+|-+)[ \t]*$/;
my $list_start = qr/^[ \t]*(?:[-*+]|\d+[.)])(?:[ \t]|$)/;

for my $i (0 .. $#lines) {
    my $line = $lines[$i];
    (my $text = $line) =~ s/[\r\n]+\z//;
    $text =~ s/^\xEF\xBB\xBF// if $i == 0;

    if ($fence_len) {
        my $close = qr/^[ \t]*(?:\Q$fence_char\E){$fence_len,}[ \t]*$/;
        $fence_len = 0 if $text =~ $close;
        print $line;
        next;
    }
    if ($in_comment) {
        $in_comment = 0 if $text =~ /-->/;
        print $line;
        next;
    }

    my $has_comment = 0;
    if ($text =~ /<!--/) {
        $has_comment = 1;
        $text =~ s/<!--.*?-->//g;
        if ($text =~ /<!--/) {
            $in_comment = 1;
            $text =~ s/<!--.*//;
        }
    }

    if ($text =~ /^[ \t]*(?:(?:[-*+]|\d+[.)])[ \t]+)*(`{3,}|~{3,})(.*)$/
        && !(substr($1, 0, 1) eq '`' && $2 =~ /`/)) {
        ($fence_char, $fence_len) = (substr($1, 0, 1), length $1);
    }
    elsif ($text =~ /^ {0,3}#{1,6}(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/) {
        heading($1);
    }
    elsif ($text =~ /\S/ && $text !~ /^(?: {4}|\t)/ && $text !~ $list_start
        && $text !~ /^ {0,3}>/ && $text !~ $underline
        && $i < $#lines && do { (my $next = $lines[$i + 1]) =~ s/[\r\n]+\z//; $next =~ $underline }) {
        heading($text);
    }
    elsif ($in_section && !$has_comment) {
        $line =~ s/^((?:\xEF\xBB\xBF)?[ ]{0,3}[-*][ \t]+)\[ \](?=[ \t\r\n]|\z)/$1\[x\]/;
    }
    print $line;
}
exit($found ? 0 : 3);
