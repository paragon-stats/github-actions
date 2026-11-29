#!/usr/bin/perl
# The proof that a candidate edit ticked only real task boxes of the section. It
# compares two documents rendered by GitHub's own Markdown renderer (mode=gfm),
# the old body and the candidate body. Usage: proof.pl HEADING K OLD.html
# NEW.html, with K the number of lines the candidate changed. Exit 0 accepts;
# exit 1 refuses and says why on stderr.
#
# What GitHub renders (recorded from the live endpoint, see fixtures/): a task
# item is
#   <input type="checkbox" id="" disabled="" class="task-list-item-checkbox"
#          aria-label="Incomplete task">
# and a ticked one adds aria-label="Completed task" and checked="". A heading is
# <h1>..<h6>. Boxes in a fence, an HTML block or a comment are not task items, so
# flipping them changes the rendered text or nothing at all.
#
# Accepted only when all hold: (a) the documents are identical once every task
# checkbox is replaced by a marker, (b) exactly K checkboxes went from unchecked
# to checked and none changed otherwise, (c) the box counts match (implied by a),
# and (d) each flipped box sits under the nearest preceding heading element whose
# text is HEADING.
use strict;
use warnings;

my ($heading, $k, $old_file, $new_file) = @ARGV;
die "usage: proof.pl HEADING K OLD.html NEW.html\n" unless defined $new_file;
$heading = lc $heading;
$heading =~ s/^\s+|\s+$//g;

sub slurp {
    my ($file) = @_;
    open my $fh, '<:raw', $file or die "cannot read $file: $!\n";
    local $/;
    return <$fh> // '';
}

# The document with each task checkbox replaced by a marker, the checked flag of
# every box in order, and the heading text each box sits under.
sub scan {
    my ($html) = @_;
    my (@checked, @under);
    my $current = '';
    $html =~ s{(<h[1-6][\s>].*?</h[1-6]>)|(<input\b[^>]*\btask-list-item-checkbox\b[^>]*>)}{
        my ($h, $box) = ($1, $2);
        if (defined $h) {
            ($current = lc $h) =~ s/<[^>]*>//g;
            $current =~ s/&quot;/"/g;
            $current =~ s/&#39;/'/g;
            $current =~ s/&lt;/</g;
            $current =~ s/&gt;/>/g;
            $current =~ s/&amp;/&/g;
            $current =~ s/^\s+|\s+$//g;
            $h;
        } else {
            push @checked, $box =~ /\schecked(?:=|\s|\/?>)/ ? 1 : 0;
            push @under, $current;
            '<BOX>';
        }
    }gse;
    return ($html, \@checked, \@under);
}

my ($old_doc, $old_box, undef) = scan(slurp($old_file));
my ($new_doc, $new_box, $new_under) = scan(slurp($new_file));

sub refuse { print STDERR "$_[0]\n"; exit 1 }

refuse "the rendered text differs outside the checkboxes" if $old_doc ne $new_doc;
refuse "the checkbox count differs" if @$old_box != @$new_box;
my $flipped = 0;
for my $i (0 .. $#$old_box) {
    next if $old_box->[$i] == $new_box->[$i];
    refuse "a checkbox went from checked to unchecked" if $old_box->[$i];
    # No text from the rendered documents goes into a reason: it is issue content.
    refuse "a ticked box is under another heading than the section's" if $new_under->[$i] ne $heading;
    $flipped++;
}
refuse "$flipped boxes render as ticked, the edit changed $k lines" if $flipped != $k;
exit 0;
