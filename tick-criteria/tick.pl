# Reads an issue body on stdin, writes it to stdout with every task box
# "- [ ]" inside the section headed $ENV{HEADING} turned into "- [x]".
# Everything else, line endings, a byte-order mark and a missing final newline
# included, passes through byte for byte. Exit codes: 0 done, 3 (output still
# written) the body has no such section, 4 the heading is empty (nothing is read
# or written).
#
# A wrong tick is the failure to prevent, so the rule is: when in doubt, do not tick.
#   - Headings end the section: ATX (any level, also an empty one) and setext (a
#     text line underlined by === or ---). A text line under another text line
#     ends a section but never starts one: only a setext title that follows a
#     blank line, a heading or the start of the body can be the section, and a
#     list item is never a title. A --- after a blank line or a list item is a
#     thematic break, not a heading, and does not end the section.
#   - Only the first section with the heading is ticked.
#   - A box is "- [ ]" or "* [ ]" at a line start, indented by at most 3 spaces
#     (4 or more spaces, or a tab, is indented code), followed by whitespace or the
#     end of the line.
#   - Fenced code is never ticked. A fence opens on ``` or ~~~ (3 or more),
#     indented by at most 3 spaces or after list markers, so a fence inside a list
#     item is seen; a backtick fence whose info string holds a backtick is an
#     inline span and opens nothing. It closes on the same character, at least as
#     long, with only whitespace after it; unclosed, it runs to the end. A
#     fence-looking line indented 4 or more columns with no list marker is indented
#     code or a fence in a list item whose content indent is not tracked: it is not
#     taken as a fence, and nothing is ticked after it (a guessed fence could be
#     "closed" by a later real one and invert the state).
#   - HTML comments and <pre>, <script>, <style> and <textarea> blocks hide their
#     content, and so does a line holding any part of one (a heading on it still
#     counts). Markers inside an inline code span are ignored. A block that is not
#     closed hides the rest of the body. Once a comment that began inside the
#     section ends, nothing more is ticked; after another block, ticking resumes.
use strict;
use warnings;

my $want = lc($ENV{HEADING} // '');
$want =~ s/^\s+|\s+$//g;
if ($want eq '') {
    print STDERR "tick.pl: the heading must not be empty\n";
    exit 4;
}
binmode STDIN;
binmode STDOUT;

my @lines = <STDIN>;
my ($in_section, $done, $found) = (0, 0, 0);
my ($fence_char, $fence_len) = ('', 0);
my ($region, $region_stops) = ('', 0);
my $prev = 'start';    # start, blank, heading or other: what the previous line was

sub heading {
    my ($title, $can_start) = @_;
    $title = lc($title // '');
    $title =~ s/^\s+|\s+$//g;
    if ($in_section) {
        $in_section = 0;
        $done = 1;
    }
    if (!$done && $can_start && $title eq $want) {
        $in_section = 1;
        $found = 1;
    }
}

sub nocode {
    my $s = shift;
    $s =~ s/(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)//g;
    return $s;
}

my $underline = qr/^ {0,3}(?:=+|-+)[ \t]*$/;
my $list_start = qr/^[ \t]*(?:[-*+]|\d+[.)])(?:[ \t]|$)/;
my $tags = qr/(?:pre|script|style|textarea)/i;
my $tag_end = qr/(?=[\s>\/]|$)/;

for my $i (0 .. $#lines) {
    my $line = $lines[$i];
    (my $text = $line) =~ s/[\r\n]+\z//;
    $text =~ s/^\xEF\xBB\xBF// if $i == 0;

    if ($fence_len) {
        my $close = qr/^[ \t]*(?:\Q$fence_char\E){$fence_len,}[ \t]*$/;
        if ($text =~ $close) {
            $fence_len = 0;
            $prev = 'blank';
        }
        print $line;
        next;
    }
    if ($region ne '') {
        my $probe = nocode($text);
        my $close = $region eq 'comment' ? qr/-->/ : qr{</\Q$region\E\s*>}i;
        if ($probe =~ $close) {
            if ($region eq 'comment' && $region_stops) {
                $in_section = 0;
                $done = 1;
            }
            $region = '';
            $prev = 'blank';
        }
        print $line;
        next;
    }

    my $has_region = 0;
    my $probe = nocode($text);
    if ($probe =~ /<!--|<$tags$tag_end/) {
        $has_region = 1;
        my $clean = $probe;
        $clean =~ s/<!--.*?-->//g;
        if ($clean =~ /<!--/) {
            ($region, $region_stops) = ('comment', $in_section);
            $clean =~ s/<!--.*//;
        }
        else {
            1 while $clean =~ s{<($tags)$tag_end[^>]*>.*?</\1\s*>}{}i;
            if ($clean =~ /<($tags)$tag_end/) {
                $region = lc $1;
                $clean =~ s/<$tags$tag_end.*//i;
            }
        }
        $text = $clean;
    }

    my $kind = $text =~ /\S/ ? 'other' : 'blank';
    $kind = 'heading' if $text =~ $underline;
    if ($text =~ /^([ \t]*)((?:(?:[-*+]|\d+[.)])[ \t]+)*)(`{3,}|~{3,})(.*)$/
        && !(substr($3, 0, 1) eq '`' && $4 =~ /`/)) {
        my ($indent, $markers, $fence) = ($1, $2, $3);
        if ($markers eq '' && $indent =~ /^(?: {4}|[ \t]*\t)/) {
            ($in_section, $done) = (0, 1);
        }
        else {
            ($fence_char, $fence_len) = (substr($fence, 0, 1), length $fence);
        }
    }
    elsif ($text =~ /^ {0,3}#{1,6}(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/) {
        heading($1, 1);
        $kind = 'heading';
    }
    elsif ($text =~ /\S/ && $text !~ /^(?: {4}|\t)/ && $text !~ $list_start
        && $text !~ /^ {0,3}>/ && $text !~ $underline
        && $i < $#lines && do { (my $next = $lines[$i + 1]) =~ s/[\r\n]+\z//; $next =~ $underline }) {
        heading($text, $prev =~ /^(?:start|blank|heading)$/ ? 1 : 0);
        $kind = 'heading';
    }
    elsif ($in_section && !$has_region) {
        $line =~ s/^((?:\xEF\xBB\xBF)?[ ]{0,3}[-*][ \t]+)\[ \](?=[ \t\r\n]|\z)/$1\[x\]/;
    }
    $prev = $kind;
    print $line;
}
exit($found ? 0 : 3);
