#!/usr/bin/env perl
# Meldet jeden Text, der nicht über `Text.ganz(…)` läuft und nicht sicher einzeilig ist. Aufruf aus `Scripts/pruefe.sh`.
# Sicher einzeilig: `lineLimit(1)`, `fixedSize()`, `verbatim:`, Zahl- oder Zeitformat (`format:`, `style:`, `timerInterval:`) oder ein fester
# Text ohne Einsetzung mit höchstens zehn Zeichen, so viele wie `LineBreaks.longest`. Dasselbe gilt für Titel von Knöpfen, Schaltern und Auswahlen.
# Rückfragen, Menüs, Wischknöpfe und Kopfleisten zeichnet iOS selbst.
# Mit `--namen` meldet es stattdessen jedes `Text.ganz(…)`, auf das ein `.accessibilityLabel(` folgt: `ganz` setzt schon einen Namen.
use strict; use warnings; use utf8; use open qw(:std :utf8);
my $namesOnly = @ARGV && $ARGV[0] eq '--namen' && shift @ARGV;
my $longest = do { open my $in, '<', 'Packages/LichtstandKit/Sources/LichtstandKit/Daten/Zeilenumbruch.swift' or die; local $/; <$in> =~ /longest = (\d+)/ or die; $1 };
my $round = qr/(\((?:[^()]++|(?-1))*\))/;
my $curly = qr/(\{(?:[^{}]++|(?-1))*\})/;
my $ownDrawing = qr/(?:\bMenu\b|\.(?:contextMenu|swipeActions|toolbar|rueckfrage|confirmationDialog|alert|accessibilityActions|commands)\b|\b(?:message|actions|ToolbarItem|ToolbarItemGroup)\b)/;

# Gleich langer Text, in dem Zeichenketten samt Einsetzungen und Kommentare leer sind. So zählt keine Klammer darin mit.
sub blank {
    my $all = shift; my $out = ''; my @in;     # je offener Zeichenkette ihr Ende, je offener Einsetzung die Zahl ihrer Klammern
    while ($all =~ /\G("""|"|\\\(|\\.|\/\/[^\n]*|[()]|\n|[^"\\\/()\n]+|.)/gs) {
        my ($t, $from) = ($1, $-[0]); my $top = $in[-1]; my $isText = defined $top && $top =~ /"/; my $show = 0;
        if ($t =~ /^"/) {
            if (!$isText) { $show = !@in; push @in, $t } elsif ($t eq $top) { pop @in; $show = !@in }
            elsif ($top eq '"') { pop @in; pos($all) = $from + 1; $t = '"'; $show = !@in }
        }
        elsif ($isText) { push @in, 1 if $t eq '\\('; if ($t =~ m{^//}) { pos($all) = $from + 2; $t = '//' } }     # „https://“ ist kein Kommentar
        elsif (defined $top) { if ($t =~ /^\\?\($/) { $in[-1]++ } elsif ($t eq ')') { pop @in if !--$in[-1] } }
        else { $show = $t !~ m{^//} }
        $out .= $show ? $t : $t =~ s/[^\n]/ /gr;
    }
    return $out;
}

for my $file (@ARGV) {
    open my $in, '<', $file or die "$file: $!"; local $/; my $all = <$in>;
    my $code = blank($all); length $code == length $all or die "$file: falsch gelesen";
    if ($namesOnly) {
        while ($code =~ /\bText\.ganz(?=\()/g) {
            my ($start, $end) = ($-[0], $+[0]); my $chain = '';
            pos($code) = $end; $code =~ /\G$round/gc;
            $chain .= $1 while $code =~ /\G\s*\.(\w+)(?:\s*$round)?(?:[ \t]*$curly)?/gc && ($chain .= '.');
            print "$file:", 1 + (substr($all, 0, $start) =~ tr/\n//), ": ", substr($all, $start, 80) =~ s/\n.*//sr, "\n" if $chain =~ /\baccessibilityLabel\b/;
            pos($code) = $end;
        }
        next;
    }
    # Zu jeder Stelle die offenen Klammern, mit dem, was davor steht.
    my (@open, @calls);
    push @calls, [$-[0], $+[0], $1] while $code =~ /(?:(?<![.\w])|(?<=SwiftUI\.))(Text(?:\.init)?|SecureField|Label|Button|Toggle|NavigationLink|Picker|Stepper|DatePicker|LabeledContent|Section|DisclosureGroup|ProgressView|Link|ShareLink|Menu|GroupBox|Gauge|ContentUnavailableView)(?=\()/g;
    push @calls, [$-[0], $+[0], 'Text.init'] while $code =~ /(?:(?<![.\w])|(?<=SwiftUI\.))Text\.init(?!\()/g;
    @calls = sort { $a->[0] <=> $b->[0] } @calls;
    my $i = 0;
    for my $call (@calls) {
        my ($start, $end, $kind) = @$call;
        while ($i < $start) {
            my $c = substr $code, $i, 1;
            if ($c eq '{' or $c eq '(') { push @open, [$c, $i] } elsif ($c eq '}' or $c eq ')') { pop @open }
            $i++;
        }
        my $drawn = 0;
        for my $o (@open) {
            my $b = substr $code, ($o->[1] > 400 ? $o->[1] - 400 : 0), ($o->[1] > 400 ? 400 : $o->[1]);
            if ($o->[0] eq '{') { $b =~ s/\s*$round\s*$//; $b =~ s/\s+$//; $drawn = 1 if $b =~ /$ownDrawing:?$/ }
        }
        next if $drawn;
        my ($inner, $outer) = ('', $end);
        if (pos($code) = $end, $code =~ /\G$round/gc) { $outer = pos $code; $inner = substr $all, $end, $outer - $end }
        my $first = substr $code, $end, $outer - $end;
        next if $inner =~ /^\((?:ganz|verbatim|timerInterval|role|action|value|isOn|destination|selection|isExpanded|content|header|footer|leise|systemImage|item|label):|^\(configuration\)/;
        next if $kind !~ /^Text/ and $inner =~ /^(?:\(\))?$/;
        next if $kind =~ /^Text/ and $first =~ /, (?:format|style): /;
        if ($inner =~ /^\("([^"\\]*)"\s*(?=[,)])/) { next if length($1) <= $longest }
        my $rest = ''; pos($code) = $outer;
        $rest .= $1 . ($2 // '') while $code =~ /\G(\s*\.\w+)$round?/gc;
        next if $rest =~ /\.lineLimit\(1\)|\.fixedSize\(\)|\.typesettingLanguage\(Umbruchwache\.language\)/;
        my $line = 1 + (substr($all, 0, $start) =~ tr/\n//);
        print "$file:$line: $kind", substr($inner, 0, 100) =~ s/\s*\n.*//sr, "\n";
    }
}
