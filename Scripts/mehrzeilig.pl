#!/usr/bin/env perl
# Findet nackten `Text(…)` und nacktes `Label(…)`, das mehrzeilig werden kann: ein langer Satz, `fixedSize` in der Höhe, ein Fuß im Formular
# oder ein Wert, der schon dem Namen nach ein Satz ist. Aufruf aus `Scripts/pruefe.sh`.
use strict; use utf8; use open qw(:std :utf8);
my $name = qr/(?:text|note|message|explanation|hint|reason|headline|intro|footnote|caption|summary|sentence|line|goal|subtitle|detail|problem|comparison)/i;
my $round = qr/(\((?:[^()"]++|"(?:[^"\\]|\\[^(]|\\(?-1))*"|(?-1))*\))/;
for my $file (@ARGV) {
    open my $in, '<', $file or die "$file: $!"; local $/; my $all = <$in>;
    while ($all =~ /(?<![.\w])(?:Text|Label)(?=\((?!ganz:))/g) {
        my $start = $-[0]; pos($all) = $+[0];
        next unless $all =~ /\G$round/gc;
        my $inner = $1; my $end = pos $all;
        $inner =~ s/, (?:systemImage|image): .*/)/s;
        my $from = rindex($all, "\n", $start) + 1; my $before = substr $all, $from, $start - $from;
        next if $before =~ m{^\s*//};
        my $lead = substr $all, $start > 80 ? $start - 80 : 0, $start > 80 ? 80 : $start;
        # Rückfragen zeichnet iOS selbst. Text mit eigener Schrift mittendrin kennt nur `Text(…)`, dort stehen nur Name und Wert.
        next if $lead =~ /message: \{[^{}]*$/ or $inner =~ /\\\(Text\(/ or $inner =~ /^\((?:verbatim|timerInterval):/;
        my $rest = ''; pos($all) = $end;
        $rest .= $1 . ($2 // '') while $all =~ /\G(\s*\.\w+)$round?/gc;
        pos($all) = $end;
        next if $rest =~ /\.lineLimit\(1\)|\.fixedSize\(\)/;
        my $plain = $inner; 1 while $plain =~ s/\\\((?:[^()"]++|"[^"]*"|\((?:[^()]++|\([^()]*\))*\))*\)//g;
        my $why = grep({ length > 40 } $plain =~ /"([^"]*)"/g) ? 'langer Satz'
            : $rest =~ /\.fixedSize\(horizontal: false/ ? 'mehrzeilig'
            : $lead =~ /footer: \{(?: if [^{}]*\{)*\s*$/ ? 'Fuß'
            : $inner =~ /^\((?:[\w.?!]+\.)?\w*$name[!?]?\)$/ ? 'Satz' : next;
        my $line = 1 + (substr($all, 0, $start) =~ tr/\n//);
        print "$file:$line: $why: ", substr($inner, 0, 90) =~ s/\s*\n.*//sr, "\n";
    }
}
