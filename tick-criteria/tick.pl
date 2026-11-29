# Reads an issue body on stdin, writes it to stdout with every task box
# "- [ ]" inside the section headed $ENV{HEADING} turned into "- [x]".
# Everything else, line endings, a byte-order mark and a missing final newline
# included, passes through byte for byte. Exit codes: 0 done, 3 (output still
# written) the body has no such section, 4 the heading is empty (nothing is read
# or written), 5 (output unchanged) the Markdown before the section was too
# ambiguous to trust any heading.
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
#   - Fenced code is never ticked. A fence at column 0 opens on ``` or ~~~ (3 or
#     more); a backtick fence whose info string holds a backtick is an inline span
#     and opens nothing. It closes on the same character, at least as long, with
#     only whitespace after it, indented at most 3 spaces (a closer-looking line
#     indented 4 or more is content); unclosed, it runs to the end.
#   - The tool gives up rather than model more Markdown. It gives up (nothing more
#     is ticked) at a fence-looking line that is indented or after a list marker
#     (its end depends on list nesting and dedents), that is inside an HTML block
#     or on a line that held a comment or block tag (the parity of fences would be
#     unknowable), and at a line of only = signs, one or two hyphens, a lone
#     hyphen or an indented --- that does not underline a plain text line (only a
#     --- of three or more hyphens at column 0 is a thematic break). A box right
#     above such a line is not ticked, since the line would underline its item.
#     Before any section has started, giving up leaves the whole body alone and
#     exits 5.
#   - Any other HTML block (a line starting, after up to 3 spaces, with < and a
#     letter or /) hides its lines up to the next blank line. A heading inside one,
#     or glued after a comment or block opener, may end a section, never start one.
#   - A byte-order mark is kept and ignored on the first line of the body only.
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
my $bom = '';
$bom = $1 if @lines && $lines[0] =~ s/^(\xEF\xBB\xBF)//;
print $bom;
my ($in_section, $done, $found) = (0, 0, 0);
my ($fence_char, $fence_len) = ('', 0);
my ($html_block, $expect_underline, $ambiguous) = (0, 0, 0);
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

# Give up: nothing more is ticked in the body. Before any section has started the
# whole body is left alone, and the exit code (5) says why.
sub give_up {
    ($in_section, $done) = (0, 1);
    $ambiguous = 1;
}

sub nocode {
    my $s = shift;
    $s =~ s/(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)//g;
    return $s;
}

my $underline = qr/^ {0,3}(?:=+|-+)[ \t]*$/;
my $thematic_break = qr/^-{3,}[ \t]*$/;

# True when the line after line $i is an underline-looking line that gives up. A box
# is held back then: an indented --- under it underlines the list item itself.
sub gives_up_next {
    my $i = shift;
    return 0 if $i >= $#lines;
    (my $next = $lines[$i + 1]) =~ s/[\r\n]+\z//;
    return $next =~ $underline && $next !~ $thematic_break ? 1 : 0;
}
my $list_start = qr/^[ \t]*(?:[-*+]|\d+[.)])(?:[ \t]|$)/;
my $tags = qr/(?:pre|script|style|textarea)/i;
my $tag_end = qr/(?=[\s>\/]|$)/;

for my $i (0 .. $#lines) {
    my $line = $lines[$i];
    (my $text = $line) =~ s/[\r\n]+\z//;

    if ($expect_underline) {
        $expect_underline = 0;
        $prev = 'heading';
        print $line;
        next;
    }
    if ($fence_len) {
        if ($text =~ /^([ \t]*)(?:\Q$fence_char\E){$fence_len,}[ \t]*$/ && $1 !~ /^(?: {4}|[ \t]*\t)/) {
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

    my $orig = $text;
    my $in_html = $html_block;
    if ($html_block && $text !~ /\S/) {
        $html_block = 0;
        $in_html = 0;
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

    # A heading inside an HTML block, or glued after a comment or block opener, may
    # end a section but never starts one.
    my $can_start = !$in_html && !($has_region && $orig =~ /^[ \t]*(?:<!--|<$tags$tag_end)/);
    my $kind = $text =~ /\S/ ? 'other' : 'blank';
    $kind = 'heading' if $text =~ $underline;
    if ($text =~ /^([ \t]*)((?:(?:[-*+]|\d+[.)])[ \t]+)*)(`{3,}|~{3,})(.*)$/
        && !(substr($3, 0, 1) eq '`' && $4 =~ /`/)) {
        my ($indent, $markers, $fence) = ($1, $2, $3);
        if ($in_html || $has_region || $markers ne '' || $indent ne '') {
            give_up();
        }
        else {
            ($fence_char, $fence_len) = (substr($fence, 0, 1), length $fence);
        }
    }
    elsif ($text =~ /^ {0,3}#{1,6}(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/) {
        heading($1, $can_start);
        $kind = 'heading';
    }
    elsif ($text =~ $underline) {
        give_up() unless $text =~ $thematic_break;
    }
    elsif ($text =~ /\S/ && $text !~ /^(?: {4}|\t)/ && $text !~ $list_start
        && $text !~ /^ {0,3}>/ && $text !~ $underline
        && $i < $#lines && do { (my $next = $lines[$i + 1]) =~ s/[\r\n]+\z//; $next =~ $underline }) {
        heading($text, $can_start && $prev =~ /^(?:start|blank|heading)$/ ? 1 : 0);
        $kind = 'heading';
        $expect_underline = 1;
    }
    elsif ($in_section && !$has_region && !$in_html && !gives_up_next($i)) {
        $line =~ s/^([ ]{0,3}[-*][ \t]+)\[ \](?=[ \t\r\n]|\z)/$1\[x\]/;
    }
    $html_block = 1 if !$in_html && $region eq '' && $orig =~ /^ {0,3}<[A-Za-z\/]/;
    $prev = $kind;
    print $line;
}
exit($found ? 0 : $ambiguous ? 5 : 3);
